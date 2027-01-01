import Foundation

/// A documented setting of a control unit, stored in a channel or inside its coding.
public struct Adjustment: Identifiable, Sendable, Hashable {
    public enum Store: Hashable, Sendable {
        case channel(Int)
        /// Amount added to the coding. An inverted flag is on when the amount is absent.
        case coding(amount: Int, inverted: Bool)
    }
    public enum Kind: Hashable, Sendable {
        case toggle
        case number(ClosedRange<Int>, unit: String)
        case choice([Int: String])
        /// Writes one value, then returns to normal by itself.
        case reset(Int)
    }
    /// What the car in the garage can show.
    public enum Effect: String, Sendable {
        case autoLock, autoUnlock, driverDoor, flashLock, flashUnlock, hornLock, hornUnlock
        case pads, belt, washer, display
    }

    public let id: String
    public let module: Module
    public let title: String
    public let detail: String
    public let store: Store
    public let kind: Kind
    public let effect: Effect?

    init(
        _ id: String, _ module: Module, _ title: String, _ detail: String, _ store: Store,
        _ kind: Kind = .toggle, effect: Effect? = nil
    ) {
        self.id = id
        self.module = module
        self.title = title
        self.detail = detail
        self.store = store
        self.kind = kind
        self.effect = effect
    }

    public static let catalog: [Adjustment] = [
        .init("autoLock", .comfort, "Verrouillage en roulant", "Les portes se verrouillent à 15 km/h.",
              .channel(3), effect: .autoLock),
        .init("autoUnlock", .comfort, "Déverrouillage au retrait de la clé",
              "Les portes se déverrouillent quand la clé quitte le contacteur.", .channel(4), effect: .autoUnlock),
        .init("driverDoor", .comfort, "Porte conducteur d’abord",
              "Un appui ouvre la porte conducteur, un second ouvre les autres.",
              .coding(amount: 1, inverted: true), effect: .driverDoor),
        .init("flashUnlock", .comfort, "Clignotants à l’ouverture", "Les clignotants confirment le déverrouillage.",
              .channel(8), effect: .flashUnlock),
        .init("flashLock", .comfort, "Clignotants à la fermeture", "Les clignotants confirment le verrouillage.",
              .channel(9), effect: .flashLock),
        .init("hornUnlock", .comfort, "Bip à l’ouverture", "Demande un avertisseur d’alarme d’origine.",
              .channel(6), effect: .hornUnlock),
        .init("hornLock", .comfort, "Bip à la fermeture", "Demande un avertisseur d’alarme d’origine.",
              .channel(7), effect: .hornLock),
        .init("interior", .comfort, "Surveillance de l’habitacle", "Demande les capteurs volumétriques de l’alarme d’origine.", .channel(5)),
        .init("alarm", .comfort, "Sonnerie de l’alarme", "Selon la réglementation du pays.", .channel(10),
              .choice([1: "Reste de l’Europe", 2: "Allemagne", 3: "Grande-Bretagne"])),
        .init("pads", .cluster, "Témoin d’usure des plaquettes", "Demande des plaquettes avec fil témoin.",
              .coding(amount: 1_000, inverted: false), effect: .pads),
        .init("belt", .cluster, "Rappel de ceinture", "Allume le témoin de ceinture au combiné.",
              .coding(amount: 2_000, inverted: false), effect: .belt),
        .init("washer", .cluster, "Niveau de lave-glace", "Demande la sonde dans le réservoir.",
              .coding(amount: 4_000, inverted: false), effect: .washer),
        .init("display", .cluster, "Radio au combiné", "Affiche la station entre les cadrans. Demande l’écran multifonction.",
              .coding(amount: 16_000, inverted: false), effect: .display),
        .init("service", .cluster, "Remettre l’entretien à zéro",
              "Efface le rappel de vidange. Les combinés LongLife utilisent d’autres canaux.", .channel(2), .reset(0)),
        .init("consumption", .cluster, "Correction de consommation",
              "Ajuste la moyenne affichée à tes pleins réels.", .channel(3), .number(85...115, unit: "%")),
        .init("fuel", .cluster, "Jauge à carburant", "Décale l’aiguille de quelques degrés. 128 est la valeur neutre.",
              .channel(30), .number(120...136, unit: "")),
        .init("oil", .cluster, "Qualité d’huile", "Combinés à partir de 2001. Accorde-la à l’huile vraiment versée, sinon les vidanges s’espacent trop.",
              .channel(45), .choice([1: "Huile ordinaire", 2: "LongLife essence", 4: "LongLife diesel"])),
        .init("distance", .cluster, "Distance entre deux entretiens", "Combinés à partir de 2001, en milliers de kilomètres. 15 pour un entretien fixe.",
              .channel(43), .number(15...50, unit: "× 1 000 km")),
        .init("delay", .cluster, "Durée entre deux entretiens", "Combinés à partir de 2001. 365 jours pour un entretien fixe.",
              .channel(44), .number(360...730, unit: "jours")),
        .init("language", .cluster, "Langue de l’écran", "Pour l’écran multifonction.", .channel(4),
              .choice([1: "Allemand", 2: "Anglais", 3: "Français", 4: "Italien", 5: "Espagnol", 6: "Portugais"])),
    ]

    public static func of(_ module: Module) -> [Adjustment] { catalog.filter { $0.module == module } }

    /// Value stored now, from what the control unit returned.
    public func current(coding: Int?, channels: [Int: Int]) -> Int? {
        switch store {
        case .channel(let number): channels[number]
        case .coding(let amount, let inverted):
            coding.map { ($0 / amount % 2 != 0) != inverted ? 1 : 0 }
        }
    }

    /// Whether the stored value makes sense for this setting. If not, the control unit differs from the documentation.
    public func accepts(_ value: Int) -> Bool {
        switch kind {
        case .toggle: (0...1).contains(value)
        case .number(let range, _): range.contains(value)
        case .choice(let list): list[value] != nil
        case .reset: true
        }
    }

    /// Coding is a sum. It is only touched when the whole number has the documented shape.
    public func trusts(coding: Int?) -> Bool {
        guard case .coding = store else { return true }
        guard let coding else { return false }
        return switch module {
        // Options worth 1, 2, 4 and 16 thousand, then country, cylinders and distance pulses.
        case .cluster: coding / 1_000 & ~23 == 0 && [3, 4, 5, 6].contains(coding / 10 % 10)
        case .comfort: [64...67, 258...259, 4_096...4_097].contains { $0.contains(coding) }
        default: false
        }
    }

    public func change(to value: Int, coding: Int?) -> Change? {
        switch store {
        case .channel(let number): return .adaptation(channel: number, value: value)
        case .coding(let amount, let inverted):
            guard let coding else { return nil }
            let set = coding / amount % 2 != 0
            let wanted = (value != 0) != inverted
            return .coding(set == wanted ? coding : coding + (wanted ? amount : -amount))
        }
    }
}
