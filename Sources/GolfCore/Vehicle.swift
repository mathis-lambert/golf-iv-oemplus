import Foundation

public enum Module: UInt8, CaseIterable, Identifiable, Codable, Sendable {
    case engine = 1
    case gearbox = 2
    case abs = 3
    case hvac = 8
    case airbags = 0x15
    case cluster = 0x17
    case gateway = 0x19
    case traction = 0x22
    case immobilizer = 0x25
    case locking = 0x35
    case navigation = 0x37
    case comfort = 0x46
    case xenon = 0x55
    case radio = 0x56
    public var id: String { String(format: "%02X", rawValue) }
    public var title: String {
        switch self {
        case .engine: "Moteur"
        case .gearbox: "Boîte automatique"
        case .abs: "Freins ABS"
        case .hvac: "Climatisation"
        case .airbags: "Airbags"
        case .cluster: "Combiné"
        case .gateway: "Passerelle CAN"
        case .traction: "Transmission 4MOTION"
        case .immobilizer: "Antidémarrage"
        case .locking: "Verrouillage"
        case .navigation: "Navigation"
        case .comfort: "Confort"
        case .xenon: "Phares xénon"
        case .radio: "Autoradio"
        }
    }
    /// Fitted to almost every Golf IV. The others depend on equipment.
    public static let common: [Module] = [.engine, .abs, .cluster, .gateway, .comfort]
    /// Airbags stay out, some control units do not survive a query.
    public static let usb: [Module] = common + allCases.filter { $0 != .airbags && !common.contains($0) }
    /// Speeds to try, the usual one first.
    public var rates: [Int] { self == .comfort ? [9_600, 10_400, 4_800] : KLine.rates }
}

public struct Reading: Codable, Sendable, Identifiable {
    public let address: String
    public let name: String
    public let transport: String
    public let identity: String
    /// Text form, kept by the reports of earlier versions.
    public let faults: [String]?
    public let trace: [String]
    public let coding: Int?
    public let workshop: Int?
    public var id: String { address }
    public var module: Module? { Module.allCases.first { $0.id == address } }
    /// Nil when the control unit refused to show its memory.
    public var codes: [Fault]? { faults?.compactMap(Fault.init(text:)) }

    public init(_ module: Module, _ transport: String, _ unit: any ControlUnit, faults: [Fault]?) {
        address = module.id
        name = module.title
        self.transport = transport
        identity = unit.identity
        self.faults = faults?.map(\.text)
        trace = unit.trace
        coding = unit.coding
        workshop = unit.workshop
    }

    /// The engine alone, seen by generic diagnosis.
    public init(_ check: OBDReport, transport: String) {
        address = Module.engine.id
        name = Module.engine.title
        self.transport = transport
        identity = check.vin.map { "Châssis " + $0 } ?? "Diagnostic générique"
        faults = check.stored == nil && check.pending == nil ? nil : check.faults.map(\.text)
        trace = []
        coding = nil
        workshop = nil
    }
}

public enum LinkError: String, LocalizedError, Sendable {
    case timeout = "Réponse interrompue. Vérifier le branchement et le contact."
    case silent = "Le calculateur ne répond pas au réveil. Vérifier que le contact est mis et que ce module est monté."
    case power = "Aucun écho sur la ligne K. Le câble n’est pas alimenté par la prise diagnostic, ou il est mal enfoncé."
    case speed = "Le calculateur répond, mais à aucune vitesse connue."
    case refused = "Lecture refusée par le calculateur."
    case unplugged = "Interface déconnectée ou indisponible."
    case malformed = "Trame invalide ou incomplète."
    case sequence = "Numéro de bloc ou acquittement incorrect."
    case unsupported = "Session ou calculateur non pris en charge."
    case closed = "La session est fermée. Reconnecte le calculateur."
    case denied = "Le calculateur a raccroché après le code. Il est sans doute faux. Ne le renvoie pas plusieurs fois : certains calculateurs se bloquent un moment."
    case bus = "Le boîtier répond, mais pas la voiture. Vérifier que le contact est mis et que le boîtier est bien enfoncé."
    case proprietary = "Le Carly répond « Health360 » : il attend son application. Ferme Carly sur le téléphone, débranche le boîtier dix secondes, rebranche-le et réessaie."
    case notELM = "Cet appareil ne se présente pas comme un ELM327."
    case limited = "Ce connecteur lit seulement le diagnostic générique du moteur. Cette page demande un câble KKL."
    case bluetoothOff = "Le Bluetooth du Mac est éteint."
    case bluetoothDenied = "Golf IV n’a pas accès au Bluetooth. Autorise-la dans Réglages Système, Confidentialité et sécurité."
    case echo = "Écho K-Line incorrect. Session interrompue."
    public var errorDescription: String? { rawValue }
}

extension Array where Element == UInt8 {
    public var hex: String { map { String(format: "%02X", $0) }.joined(separator: " ") }
}
