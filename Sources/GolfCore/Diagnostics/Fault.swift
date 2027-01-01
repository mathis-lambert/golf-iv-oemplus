import Foundation

/// Where the app points on the car.
public enum Zone: String, Codable, Sendable, CaseIterable {
    case engine, turbo, injection, exhaust, battery, frontLeft, frontRight, rearLeft, rearRight
    case doorFrontLeft, doorFrontRight, doorRearLeft, doorRearRight, tailgate
    case cluster, console, pedals, comfort, gearbox, tank, lights, cabin
    case cooling, windscreen, roof, bumperFront, bumperRear, underbody
    case steering, seats, climate

    public var title: String {
        switch self {
        case .engine: "Moteur"
        case .turbo: "Turbo et admission"
        case .injection: "Injection"
        case .exhaust: "Échappement"
        case .battery: "Batterie et charge"
        case .frontLeft: "Roue avant gauche"
        case .frontRight: "Roue avant droite"
        case .rearLeft: "Roue arrière gauche"
        case .rearRight: "Roue arrière droite"
        case .doorFrontLeft: "Porte avant gauche"
        case .doorFrontRight: "Porte avant droite"
        case .doorRearLeft: "Côté arrière gauche"
        case .doorRearRight: "Côté arrière droit"
        case .tailgate: "Hayon"
        case .cluster: "Combiné"
        case .console: "Console centrale"
        case .pedals: "Pédales"
        case .comfort: "Confort et verrouillage"
        case .gearbox: "Boîte et embrayage"
        case .tank: "Réservoir"
        case .lights: "Phares"
        case .cabin: "Habitacle"
        case .cooling: "Refroidissement"
        case .windscreen: "Pare-brise et essuie-glaces"
        case .roof: "Toit"
        case .bumperFront: "Face avant"
        case .bumperRear: "Bouclier arrière"
        case .underbody: "Dessous et trains"
        case .steering: "Volant et direction"
        case .seats: "Sièges et ceintures"
        case .climate: "Chauffage et clim"
        }
    }
}

/// One entry of a fault memory, a five digit Volkswagen code and its status byte.
public struct Fault: Codable, Hashable, Identifiable, Sendable {
    public let code: Int
    public let status: UInt8
    public var id: String { text }

    public init(high: UInt8, low: UInt8, status: UInt8) { self.init(Int(high) << 8 | Int(low), status) }
    public init(_ code: Int, _ status: UInt8) {
        self.code = code
        self.status = status
    }
    /// Text stored in reports, for example "00896 · statut 23".
    public init?(text: String) {
        let parts = text.components(separatedBy: " · statut ")
        guard parts.count == 2, let code = Int(parts[0]), let status = UInt8(parts[1], radix: 16) else { return nil }
        self.init(code, status)
    }
    public var text: String { String(format: "%05d · statut %02X", code, status) }
    /// Codes of the generic diagnosis that have no Volkswagen number keep their letter.
    public var label: String {
        guard code > 0xFFFF else { return String(format: "%05d", code) }
        return ["P", "C", "B", "U"][code >> 14 & 3] + String(format: "%X%03X", code >> 12 & 3, code & 0xFFF)
    }
    /// Seen earlier, absent at the time of reading.
    public var sporadic: Bool { status & 0x80 != 0 }

    /// Standard code, when the Volkswagen one carries it.
    public var standard: String? {
        switch code {
        case 16_384..<17_384: String(format: "P0%03d", code - 16_384)
        case 17_408..<18_408: String(format: "P1%03d", code - 17_408)
        default: nil
        }
    }

    /// What the control unit says of the circuit. The table belongs to KW1281, KWP2000 readings are translated to it.
    public var symptom: String? { FaultEntry.book.status[status & 0x7F] }

    public var entry: FaultEntry? { FaultEntry.catalog[code] }
    public var title: String { entry?.title ?? standard.map { "Code moteur " + $0 } ?? "Code " + label }
}

/// Plain explanation of a code, and what to look at first.
public struct FaultEntry: Decodable, Sendable {
    public let title: String
    public let meaning: String
    /// Usual causes, the likeliest first.
    public let causes: [String]?
    public let checks: [String]
    /// What the driver notices.
    public let signs: [String]?
    public let zone: Zone
    public let urgency: Urgency
    /// Meaning given by one source only, or on which sources differ.
    public let single: Bool?

    struct Book: Decodable, Sendable {
        let codes: [Int: FaultEntry]
        let status: [UInt8: String]
        private enum Key: String, CodingKey { case codes, status }
        init(from decoder: any Decoder) throws {
            let box = try decoder.container(keyedBy: Key.self)
            codes = try box.decode([Int: FaultEntry].self, forKey: .codes)
            let words = try box.decode([Int: String].self, forKey: .status)
            status = Dictionary(uniqueKeysWithValues: words.map { (UInt8($0.key), $0.value) })
        }
    }
    static let book: Book = Reference.load("Faults")
    public static var catalog: [Int: FaultEntry] { book.codes }
}

/// Data shipped with the app. A missing or broken file is a build error, seen by the first test.
enum Reference {
    static func load<T: Decodable>(_ name: String) -> T {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json") else { fatalError("\(name).json manque") }
        do { return try JSONDecoder().decode(T.self, from: Data(contentsOf: url)) } catch { fatalError("\(name).json : \(error)") }
    }
}

extension Module {
    /// Part of the car where its faults show when the code says nothing more.
    public var zone: Zone {
        switch self {
        case .engine: .engine
        case .gearbox, .traction: .gearbox
        case .abs: .frontLeft
        case .hvac, .radio, .navigation, .airbags: .console
        case .cluster, .immobilizer, .gateway: .cluster
        case .locking, .comfort: .doorFrontLeft
        case .xenon: .lights
        }
    }
}
