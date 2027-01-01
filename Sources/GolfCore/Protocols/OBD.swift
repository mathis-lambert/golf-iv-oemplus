import Foundation

/// Generic diagnosis, SAE J1979. The same bytes over every connector.
public enum OBD {
    /// Measurements announced by service 01, numbers base + 1 to base + 32.
    public static func supported(_ answers: [[UInt8]], base: UInt8 = 0) throws -> Set<UInt8> {
        var found = Set<UInt8>()
        for answer in answers where answer.count >= 6 && answer[0] == 0x41 && answer[1] == base {
            for bit in 0..<32 where answer[2 + bit / 8] & (0x80 >> (bit % 8)) != 0 { found.insert(base + UInt8(bit) + 1) }
        }
        guard !found.isEmpty else { throw LinkError.unsupported }
        return found
    }

    /// Operands of the first answer to `head`, the service and its number.
    public static func data(_ answers: [[UInt8]], of head: [UInt8], count: Int) throws -> [UInt8] {
        let expected = [head[0] | 0x40] + head.dropFirst()
        guard let answer = answers.first(where: { $0.starts(with: expected) }) else {
            throw answers.isEmpty ? LinkError.timeout : LinkError.unsupported
        }
        guard answer.count >= expected.count + count else { throw LinkError.malformed }
        return Array(answer.dropFirst(expected.count).prefix(count))
    }

    /// Up to three codes per message, padded with zeros.
    public static func faults(_ answers: [[UInt8]], service: UInt8) throws -> [Fault] {
        let mine = answers.filter { $0.first == service | 0x40 }
        guard !mine.isEmpty else { throw LinkError.timeout }
        var found = [Fault]()
        for answer in mine {
            var bytes = Array(answer.dropFirst())
            // Over K-line every message carries six bytes. An odd count is a leading number of codes.
            if !bytes.count.isMultiple(of: 2) { bytes.removeFirst() }
            for i in stride(from: 0, to: bytes.count - 1, by: 2) where bytes[i] != 0 || bytes[i + 1] != 0 {
                let fault = fault(bytes[i], bytes[i + 1], pending: service == 7)
                if !found.contains(fault) { found.append(fault) }
            }
        }
        return found
    }

    /// "P1557" and 17965 are the same fault. Volkswagen numbers are kept, so that one catalogue explains both.
    static func fault(_ high: UInt8, _ low: UInt8, pending: Bool) -> Fault {
        let digits = Int(high >> 4 & 3) * 1000 + Int(high & 15) * 100 + Int(low >> 4) * 10 + Int(low & 15)
        let status: UInt8 = pending ? 0x80 | 35 : 35
        let decimal = high & 15 < 10 && low >> 4 < 10 && low & 15 < 10
        if high >> 6 == 0, decimal, digits < 1000 { return Fault(16_384 + digits, status) }
        if high >> 6 == 0, decimal, digits < 2000 { return Fault(17_408 + digits - 1000, status) }
        // Outside the engine numbers: kept apart from every Volkswagen code.
        return Fault(0x10000 | Int(high) << 8 | Int(low), status)
    }

    /// "P0403" typed by the owner, or read by another tool.
    public static func number(_ text: String) -> Int? {
        let text = text.trimmingCharacters(in: .whitespaces).uppercased()
        guard text.count == 5, text.first == "P", let digits = Int(text.dropFirst()), digits < 2000 else { return nil }
        return digits < 1000 ? 16_384 + digits : 17_408 + digits - 1000
    }

    /// Five messages of four characters over K-line, one long message elsewhere.
    static func vin(_ answers: [[UInt8]]) -> String? {
        let mine = answers.filter { $0.starts(with: [0x49, 2]) && $0.count > 3 }.sorted { $0[2] < $1[2] }
        let text = String(decoding: mine.flatMap { $0.dropFirst(3) }.filter { (48...90).contains($0) }, as: UTF8.self)
        return text.count >= 17 ? String(text.suffix(17)) : nil
    }
}

/// Lamp, number of codes and self-tests since the last erasing.
public struct OBDStatus: Equatable, Sendable, Codable {
    public struct Test: Equatable, Sendable, Codable, Identifiable {
        public let title: String
        public let done: Bool
        public var id: String { title }
    }
    public let lamp: Bool
    public let count: Int
    public let tests: [Test]

    public init(_ bytes: [UInt8]) {
        lamp = bytes[0] & 0x80 != 0
        count = Int(bytes[0] & 0x7F)
        var list = [Test]()
        for (bit, title) in [(0, "Ratés de combustion"), (1, "Alimentation en carburant"), (2, "Composants")] where bytes[1] & (1 << bit) != 0 {
            list.append(Test(title: title, done: bytes[1] & (0x10 << bit) == 0))
        }
        let diesel = bytes[1] & 8 != 0
        let names = diesel
            ? ["Catalyseur NMHC", "Traitement des NOx", nil, "Pression de turbo", nil, "Capteur d’échappement", "Filtre à particules", "Recyclage des gaz"]
            : ["Catalyseur", "Catalyseur chauffé", "Vapeurs de carburant", "Air secondaire", "Climatisation", "Sonde lambda", "Chauffage de sonde lambda", "Recyclage des gaz"]
        for (bit, name) in names.enumerated() {
            if let name, bytes[2] & (1 << bit) != 0 { list.append(Test(title: name, done: bytes[3] & (1 << bit) == 0)) }
        }
        tests = list
    }
}

/// Measurements an engine of this generation may offer.
public enum OBDParameter: UInt8, CaseIterable, Sendable, Codable {
    case load = 0x04, coolant, shortTrim, longTrim, shortTrim2, longTrim2, fuelPressure, pressure, rpm, speed, timing, intake, flow, throttle
    case lambda1 = 0x14, lambda2 = 0x15, lambda3 = 0x16, lambda4 = 0x17, lambda5 = 0x18, lambda6 = 0x19
    case runtime = 0x1F, lampDistance = 0x21, level = 0x2F, clearedDistance = 0x31, barometer = 0x33, moduleVoltage = 0x42, ambient = 0x46

    public var title: String {
        switch self {
        case .load: "Charge calculée"
        case .coolant: "Liquide de refroidissement"
        case .shortTrim: "Correction rapide, rangée 1"
        case .longTrim: "Correction lente, rangée 1"
        case .shortTrim2: "Correction rapide, rangée 2"
        case .longTrim2: "Correction lente, rangée 2"
        case .fuelPressure: "Pression de carburant"
        case .pressure: "Pression d’admission"
        case .rpm: "Régime"
        case .speed: "Vitesse"
        case .timing: "Avance à l’allumage"
        case .intake: "Température d’air"
        case .flow: "Débit d’air"
        case .throttle: "Position du papillon"
        case .lambda1: "Sonde lambda avant, rangée 1"
        case .lambda2: "Sonde lambda après, rangée 1"
        case .lambda3: "Sonde lambda 3, rangée 1"
        case .lambda4: "Sonde lambda 4, rangée 1"
        case .lambda5: "Sonde lambda avant, rangée 2"
        case .lambda6: "Sonde lambda après, rangée 2"
        case .runtime: "Durée depuis le démarrage"
        case .lampDistance: "Distance voyant allumé"
        case .level: "Niveau de carburant"
        case .clearedDistance: "Distance depuis l’effacement"
        case .barometer: "Pression atmosphérique"
        case .moduleVoltage: "Tension du calculateur"
        case .ambient: "Température extérieure"
        }
    }
    public var unit: String {
        switch self {
        case .load, .throttle, .level, .shortTrim, .longTrim, .shortTrim2, .longTrim2: "%"
        case .coolant, .intake, .ambient: "°C"
        case .pressure, .barometer, .fuelPressure: "kPa"
        case .rpm: "tr/min"
        case .speed: "km/h"
        case .timing: "°"
        case .flow: "g/s"
        case .lambda1, .lambda2, .lambda3, .lambda4, .lambda5, .lambda6, .moduleVoltage: "V"
        case .runtime: "s"
        case .lampDistance, .clearedDistance: "km"
        }
    }
    public var places: Int {
        switch unit {
        case "V": 2
        case "g/s": 1
        default: [.shortTrim, .longTrim, .shortTrim2, .longTrim2, .timing].contains(self) ? 1 : 0
        }
    }
    var length: Int {
        switch self {
        case .rpm, .flow, .runtime, .lampDistance, .clearedDistance, .moduleVoltage, .lambda1, .lambda2, .lambda3, .lambda4, .lambda5, .lambda6: 2
        default: 1
        }
    }
    public func decode(_ bytes: [UInt8]) -> Double? {
        guard bytes.count >= length else { return nil }
        let a = Double(bytes[0]), word = length == 2 ? a * 256 + Double(bytes[1]) : a
        switch self {
        case .load, .throttle, .level: return a * 100 / 255
        case .coolant, .intake, .ambient: return a - 40
        case .shortTrim, .longTrim, .shortTrim2, .longTrim2: return (a - 128) * 100 / 128
        case .fuelPressure: return a * 3
        case .pressure, .barometer, .speed: return a
        case .rpm: return word / 4
        case .timing: return a / 2 - 64
        case .flow: return word / 100
        case .lambda1, .lambda2, .lambda3, .lambda4, .lambda5, .lambda6: return a / 200
        case .moduleVoltage: return word / 1000
        case .runtime, .lampDistance, .clearedDistance: return word
        }
    }
}

public struct OBDReport: Sendable, Equatable, Codable {
    public var status: OBDStatus?
    /// Nil when the engine does not answer to the service.
    public var stored: [Fault]?
    public var pending: [Fault]?
    public var values = [OBDParameter: Double]()
    public var frozenBy: Fault?
    public var frozen = [OBDParameter: Double]()
    public var vin: String?
    public var voltage: Double?
    public init() {}
    public var faults: [Fault] {
        let sure = stored ?? []
        return sure + (pending ?? []).filter { late in !sure.contains { $0.code == late.code } }
    }
}
