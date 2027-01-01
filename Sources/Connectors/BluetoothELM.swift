@preconcurrency import CoreBluetooth
import Foundation
import GolfCore

/// ELM327 over Bluetooth Low Energy. The adapters differ by the service that carries the text, the dialogue is the same.
public actor BluetoothELM: ELMTransport {
    private let id: UUID?
    private var radio: Radio?
    private var busy = false

    public init(address: String) { id = UUID(uuidString: address) }

    public func open() async throws {
        await close()
        guard let id else { throw LinkError.unplugged }
        let radio = Radio(target: id)
        self.radio = radio
        do {
            try await limit(.seconds(15)) { try await radio.connect() } giveUp: { radio.end(LinkError.unplugged) }
        } catch LinkError.timeout {
            await close()
            throw LinkError.unplugged
        }
    }

    public func exchange(_ command: String, timeout: Duration) async throws -> String {
        guard let radio else { throw LinkError.unplugged }
        return try await limit(timeout) { try await radio.exchange(command) } giveUp: { radio.giveUp() }
    }

    public func close() async {
        radio?.end(LinkError.unplugged)
        radio = nil
    }

    /// Adapters around the Mac, the likely ones first. Listening stops with the stream.
    public static func nearby() -> AsyncThrowingStream<[Found], any Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { stream in
            let ear = Ear { result in
                switch result {
                case .success(let list): stream.yield(list)
                case .failure(let error): stream.finish(throwing: error)
                }
            }
            stream.onTermination = { _ in ear.stop() }
        }
    }

    public struct Found: Identifiable, Hashable, Sendable {
        public let id: UUID
        public let name: String
        public let strength: Int
        public let carly: Bool
        /// Known name or known service.
        public let likely: Bool
        public var connector: Connector { Connector(kind: carly ? .carly : .bluetooth, name: name, address: id.uuidString) }
    }

    /// Whether the name or the service announce a diagnostic adapter.
    static func looksRight(_ name: String, _ services: [CBUUID]) -> Bool {
        let name = name.uppercased()
        return ["CARLY", "OBD", "VLINK", "VGATE", "ICAR", "VEEPEAK", "ELM", "KONNWEI", "SCAN", "CARISTA", "LELINK"].contains { name.contains($0) }
            || services.contains { Gatt.known.map(\.service).contains($0) }
    }
}

/// Characteristics that carry the text in each direction.
struct Gatt {
    let service, notify, write: CBUUID
    static let known: [Gatt] = [
        // Carly, HM-10 modules and most copies: one characteristic for both directions.
        .init(service: CBUUID(string: "FFE0"), notify: CBUUID(string: "FFE1"), write: CBUUID(string: "FFE1")),
        .init(service: CBUUID(string: "FFF0"), notify: CBUUID(string: "FFF1"), write: CBUUID(string: "FFF2")),
        .init(service: CBUUID(string: "18F0"), notify: CBUUID(string: "2AF0"), write: CBUUID(string: "2AF1")),
        .init(service: CBUUID(string: "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2"), notify: CBUUID(string: "BEF8D6C9-9C21-4C9E-B632-BD58C1009F9F"),
              write: CBUUID(string: "BEF8D6C9-9C21-4C9E-B632-BD58C1009F9F")),
        // Nordic serial service.
        .init(service: CBUUID(string: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"), notify: CBUUID(string: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"),
              write: CBUUID(string: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E")),
    ]
    /// Some copies swap the two characteristics: what each one can do decides.
    static func direct(_ first: CBCharacteristicProperties, _ second: CBCharacteristicProperties) -> (listenFirst: Bool, possible: Bool) {
        func listens(_ kind: CBCharacteristicProperties) -> Bool { !kind.isDisjoint(with: [.notify, .indicate]) }
        func speaks(_ kind: CBCharacteristicProperties) -> Bool { !kind.isDisjoint(with: [.write, .writeWithoutResponse]) }
        if listens(first), speaks(second) { return (true, true) }
        return (false, listens(second) && speaks(first))
    }
}

private func problem(_ state: CBManagerState) -> LinkError? {
    switch state {
    case .poweredOff: .bluetoothOff
    case .unauthorized: .bluetoothDenied
    case .unsupported: .bluetoothOff
    default: nil
    }
}

/// Everything below happens on one serial queue, also used by the callbacks of the system.
private final class Radio: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "fr.golfiv.bluetooth")
    private let target: UUID
    private var central: CBCentralManager?
    private var device: CBPeripheral?
    private var input: CBCharacteristic?
    private var output: CBCharacteristic?
    private var pending = 0
    private var opening: CheckedContinuation<Void, any Error>?
    private var answer: CheckedContinuation<String, any Error>?
    private var buffer = PromptBuffer()
    private var closed: (any Error)?

    init(target: UUID) { self.target = target }

    func connect() async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            queue.async { [self] in
                if let closed { done.resume(throwing: closed); return }
                opening = done
                central = CBCentralManager(delegate: self, queue: queue, options: [CBCentralManagerOptionShowPowerAlertKey: false])
            }
        }
    }

    func exchange(_ command: String) async throws -> String {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<String, any Error>) in
            queue.async { [self] in
                guard closed == nil, let device, let output, device.state == .connected else { done.resume(throwing: closed ?? LinkError.unplugged); return }
                guard answer == nil else { done.resume(throwing: LinkError.sequence); return }
                buffer.clear()
                answer = done
                let kind: CBCharacteristicWriteType = output.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
                let bytes = Data((command + "\r").utf8)
                // Twenty bytes always fit, whatever the adapter negotiated.
                for start in stride(from: 0, to: bytes.count, by: 20) {
                    device.writeValue(bytes[start..<min(bytes.count, start + 20)], for: output, type: kind)
                }
            }
        }
    }

    /// The command took too long. What still arrives is dropped by the next one.
    func giveUp() {
        queue.async { [self] in
            answer?.resume(throwing: LinkError.timeout)
            answer = nil
        }
    }

    func end(_ error: any Error) { queue.async { [self] in finish(error) } }

    private func finish(_ error: any Error) {
        guard closed == nil else { return }
        closed = error
        opening?.resume(throwing: error)
        opening = nil
        answer?.resume(throwing: error)
        answer = nil
        if let device { central?.cancelPeripheralConnection(device) }
        central?.stopScan()
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if let error = problem(central.state) { finish(error); return }
        guard central.state == .poweredOn, device == nil else { return }
        if let known = central.retrievePeripherals(withIdentifiers: [target]).first { join(known) } else { central.scanForPeripherals(withServices: nil) }
    }
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        if peripheral.identifier == target, device == nil { central.stopScan(); join(peripheral) }
    }
    private func join(_ peripheral: CBPeripheral) {
        device = peripheral
        peripheral.delegate = self
        central?.connect(peripheral)
    }
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) { peripheral.discoverServices(nil) }
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) { finish(LinkError.unplugged) }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) { finish(LinkError.unplugged) }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        let services = peripheral.services ?? []
        guard !services.isEmpty else { finish(LinkError.notELM); return }
        pending = services.count
        for service in services { peripheral.discoverCharacteristics(nil, for: service) }
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        pending -= 1
        guard pending == 0 else { return }
        let services = peripheral.services ?? []
        func find(_ service: CBService, _ id: CBUUID) -> CBCharacteristic? { service.characteristics?.first { $0.uuid == id } }
        for gatt in Gatt.known where output == nil {
            if let service = services.first(where: { $0.uuid == gatt.service }), let listen = find(service, gatt.notify), let speak = find(service, gatt.write) {
                let way = Gatt.direct(listen.properties, speak.properties)
                guard way.possible else { continue }
                input = way.listenFirst ? listen : speak
                output = way.listenFirst ? speak : listen
            }
        }
        guard let input, output != nil else { finish(LinkError.notELM); return }
        peripheral.setNotifyValue(true, for: input)
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?) {
        if error != nil { finish(LinkError.notELM); return }
        opening?.resume()
        opening = nil
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard characteristic.uuid == input?.uuid, let data = characteristic.value, answer != nil else { return }
        buffer.add(data)
        if let text = buffer.take() {
            answer?.resume(returning: text)
            answer = nil
        }
    }
}

private final class Ear: NSObject, CBCentralManagerDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "fr.golfiv.bluetooth.scan")
    private let tell: @Sendable (Result<[BluetoothELM.Found], any Error>) -> Void
    private var central: CBCentralManager?
    private var found = [UUID: BluetoothELM.Found]()

    init(_ tell: @escaping @Sendable (Result<[BluetoothELM.Found], any Error>) -> Void) {
        self.tell = tell
        super.init()
        queue.async { [self] in central = CBCentralManager(delegate: self, queue: queue, options: [CBCentralManagerOptionShowPowerAlertKey: false]) }
    }
    func stop() {
        queue.async { [self] in
            if central?.state == .poweredOn { central?.stopScan() }
            central = nil
        }
    }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if let error = problem(central.state) { tell(.failure(error)) } else if central.state == .poweredOn { central.scanForPeripherals(withServices: nil) }
    }
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        guard let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name, !name.isEmpty else { return }
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let item = BluetoothELM.Found(
            id: peripheral.identifier, name: name, strength: rssi.intValue, carly: name.uppercased().hasPrefix("CARLY"),
            likely: BluetoothELM.looksRight(name, services))
        guard found[item.id] == nil || (item.likely && found[item.id]?.likely == false) else { return }
        found[item.id] = item
        tell(.success(found.values.sorted { ($0.likely ? 0 : 1, -$0.strength, $0.name) < ($1.likely ? 0 : 1, -$1.strength, $1.name) }))
    }
}
