import Foundation

public enum EngineFamily: String, Codable, CaseIterable, Sendable {
    case dieselUnit, dieselPump, petrol
    public var title: String {
        switch self {
        case .dieselUnit: "TDI injecteurs-pompes"
        case .dieselPump: "TDI et SDI pompe rotative"
        case .petrol: "Essence"
        }
    }
    public var diesel: Bool { self != .petrol }
}

/// Engine letters printed in the service book and on the boot label.
public struct Engine: Identifiable, Hashable, Sendable {
    public let code: String
    public let title: String
    public let power: Int
    public let family: EngineFamily
    public var id: String { code }

    public static let range: [Engine] = [
        .init(code: "AJM", title: "1.9 TDI", power: 115, family: .dieselUnit),
        .init(code: "ATD", title: "1.9 TDI", power: 100, family: .dieselUnit),
        .init(code: "AXR", title: "1.9 TDI", power: 100, family: .dieselUnit),
        .init(code: "ASZ", title: "1.9 TDI", power: 130, family: .dieselUnit),
        .init(code: "ARL", title: "1.9 TDI", power: 150, family: .dieselUnit),
        .init(code: "AGR", title: "1.9 TDI", power: 90, family: .dieselPump),
        .init(code: "ALH", title: "1.9 TDI", power: 90, family: .dieselPump),
        .init(code: "AHF", title: "1.9 TDI", power: 110, family: .dieselPump),
        .init(code: "ASV", title: "1.9 TDI", power: 110, family: .dieselPump),
        .init(code: "AGP", title: "1.9 SDI", power: 68, family: .dieselPump),
        .init(code: "AQM", title: "1.9 SDI", power: 68, family: .dieselPump),
        .init(code: "AHW", title: "1.4 16V", power: 75, family: .petrol),
        .init(code: "AXP", title: "1.4 16V", power: 75, family: .petrol),
        .init(code: "BCA", title: "1.4 16V", power: 75, family: .petrol),
        .init(code: "AKL", title: "1.6", power: 100, family: .petrol),
        .init(code: "AVU", title: "1.6", power: 102, family: .petrol),
        .init(code: "AZD", title: "1.6 16V", power: 105, family: .petrol),
        .init(code: "BCB", title: "1.6 16V", power: 105, family: .petrol),
        .init(code: "AGN", title: "1.8 20V", power: 125, family: .petrol),
        .init(code: "AGU", title: "1.8 T", power: 150, family: .petrol),
        .init(code: "AUM", title: "1.8 T", power: 150, family: .petrol),
        .init(code: "AUQ", title: "1.8 T", power: 180, family: .petrol),
        .init(code: "AQY", title: "2.0", power: 115, family: .petrol),
        .init(code: "AZJ", title: "2.0", power: 115, family: .petrol),
        .init(code: "AGZ", title: "2.3 V5", power: 150, family: .petrol),
        .init(code: "AQN", title: "2.3 V5", power: 170, family: .petrol),
        .init(code: "AUE", title: "2.8 V6 4MOTION", power: 204, family: .petrol),
        .init(code: "BFH", title: "3.2 R32", power: 241, family: .petrol),
    ]
}

/// A guided look at one part of the engine, from a measuring block.
public struct Analysis: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let question: String
    public let group: UInt8
    public let fields: [UnitLabels.Field]
    /// Fields compared on the same scale, asked then obtained.
    public let pair: [Int]
    public let steps: [String]
    public let reading: String
    public let zone: Zone
    /// Needs a drive with a passenger.
    public let moving: Bool

    private static let road = ["Moteur chaud, route dégagée, un passager surveille l’écran."]

    /// Checks that make sense for this engine. Without documented groups only the overview is left.
    public static func range(for labels: UnitLabels?, diesel: Bool) -> [Analysis] {
        guard let labels else { return [] }
        /// Groups are found by what they hold: their numbers change from one family to the other.
        func make(
            _ id: String, _ title: String, _ question: String, _ names: [String], pair: (UnitLabels.Group) -> [Int],
            _ steps: [String], _ reading: String, _ zone: Zone, moving: Bool = false
        ) -> Analysis? {
            guard let group = names.lazy.compactMap({ name in labels.groups.first { $0.title.hasPrefix(name) } }).first, let number = UInt8(exactly: group.number) else { return nil }
            let shown = pair(group).filter(group.fields.indices.contains)
            return Analysis(id: id, title: title, question: question, group: number, fields: group.fields, pair: shown.isEmpty ? [0] : shown, steps: steps, reading: reading, zone: zone, moving: moving)
        }
        func only(_ words: String...) -> (UnitLabels.Group) -> [Int] {
            { group in group.fields.indices.filter { index in words.contains { group.fields[index].title.localizedCaseInsensitiveContains($0) } } }
        }
        if diesel {
            return [
                make("boost", "Turbo", "La pression suit-elle la demande ?", ["Régulation de la suralimentation"], pair: { _ in [1, 2] },
                     road + ["En troisième, accélère à fond de 1 500 à 3 500 tr/min.", "Relâche et arrête l’enregistrement."],
                     "La pression mesurée doit rejoindre la demande sans rester nettement dessous ni dessus. Un écart qui dure oriente vers une fuite, la dépression ou la géométrie variable.", .turbo, moving: true),
                make("air", "Débit d’air", "Le débitmètre mesure-t-il assez d’air ?", ["Recyclage des gaz"], pair: { _ in labels.id == "edc15v-sdi" ? [3] : [1, 2] },
                     road + ["En troisième, accélère à fond jusqu’à 3 000 tr/min.", "Lis l’air mesuré à 3 000 tr/min."],
                     "Ross-Tech donne au moins 850 à 900 mg par coup à 3 000 tr/min pour un TDI de 90 ch d’origine. Bien en dessous, contrôle le filtre, les durites et l’EGR avant de changer le débitmètre.", .engine, moving: true),
                make("limits", "Puissance disponible", "Qu’est-ce qui limite l’injection ?", ["Limites de quantité"], pair: { _ in [1, 2, 3] },
                     road + ["En troisième, pédale à fond, passe 3 000 tr/min.", "Compare les trois quantités à ce régime."],
                     "Le moteur injecte la plus basse des trois. Si la limite de fumée passe sous les deux autres, il manque de l’air : débitmètre, fuite ou turbo. Si la demande reste basse, regarde le capteur de pédale.", .injection, moving: true),
                make("idle", "Équilibre des cylindres", "Un injecteur compense-t-il les autres ?", ["Équilibrage des cylindres"], pair: { _ in [0, 1, 2, 3] },
                     ["Moteur chaud, au ralenti, sans consommateur électrique.", "Laisse tourner une minute sans toucher à l’accélérateur."],
                     "Chaque valeur est la correction appliquée à un cylindre. Des valeurs proches de zéro sont bonnes. Un cylindre isolé qui s’écarte mérite un contrôle de compression ou d’injecteur.", .injection),
                make("temperatures", "Températures", "Le moteur atteint-il sa température ?", ["Températures"], pair: { _ in [0, 2, 3] },
                     ["Commence moteur froid. Les trois températures doivent être proches de l’air ambiant.", "Roule une dizaine de minutes et observe la montée."],
                     "Le liquide doit se stabiliser vers 85 à 95 °C. S’il plafonne nettement plus bas, le thermostat reste sans doute ouvert.", .cooling),
            ].compactMap(\.self)
        }
        return [
            make("mixture", "Mélange appris", "Le moteur corrige-t-il un mélange pauvre ou riche ?", ["Adaptations du mélange"], pair: only("Ralenti", "Charge partielle"),
                 ["Moteur au-dessus de 80 °C, climatisation et consommateurs coupés.", "Laisse tourner une minute au ralenti."],
                 "Une valeur positive compense un mélange pauvre. Haute au ralenti seulement : prise d’air. Haute en charge partielle : pression d’essence, injecteurs ou débitmètre. Très négative : injecteur qui fuit ou pression trop haute. Ces valeurs repartent de zéro après une coupure de batterie, roule avant de conclure.", .injection),
            make("lambda", "Sonde lambda", "La régulation travaille-t-elle ?", ["Régulation lambda", "Lambda et canister"], pair: only("Correction"),
                 ["Moteur chaud, au ralenti.", "Laisse tourner deux minutes, puis tiens 2 500 tr/min quelques secondes."],
                 "La correction doit osciller autour de zéro. Une sonde classique alterne entre 0,1 et 0,9 V, une sonde large bande reste vers 1,5 V. Une tension figée vers 0,45 V sur une sonde classique dit que le circuit est coupé.", .exhaust),
            make("load", "Air et charge", "Le moteur mesure-t-il l’air qu’il avale ?", ["Charge et injection", "Charge et mode", "Charge et papillon"], pair: only("Masse d’air", "Charge d’air", "Pression d’admission", "Charge"),
                 ["Moteur chaud, au ralenti, tout éteint."],
                 "Trop peu d’air au ralenti annonce de l’air non mesuré, entré après le débitmètre. Trop d’air, un papillon encrassé ou une charge parasite.", .engine),
            make("boost", "Turbo", "La pression suit-elle la demande ?", ["Pression de suralimentation", "Suralimentation"], pair: only("demandée", "mesurée", "réelle"),
                 road + ["En troisième, accélère à fond de 2 000 à 5 000 tr/min.", "Relâche et arrête l’enregistrement."],
                 "La mesure doit rejoindre la demande après la montée. Trop basse avec une N75 très commandée : fuite, décharge ou turbo. Trop haute : N75, durite de commande ou wastegate.", .turbo, moving: true),
            make("knock", "Cliquetis", "L’allumage est-il retiré sur un cylindre ?", ["Cliquetis, cylindres 1 à 4", "Cliquetis, cylindres 1 et 2"], pair: only("Retrait"),
                 road + ["Relève zéro au ralenti.", "En troisième, accélère franchement et relève les retraits."],
                 "Quelques degrés passagers sont normaux. Un seul cylindre élevé : bougie, injecteur ou bruit mécanique. Tous élevés : carburant, air trop chaud ou capteur mal serré.", .engine, moving: true),
            make("misfire", "Ratés de combustion", "Un cylindre s’éteint-il par moments ?", ["Ratés de combustion", "Ratés, cylindres 1 à 3"], pair: only("Total", "Ratés cylindre"),
                 ["Moteur chaud, au ralenti.", "Laisse tourner trois minutes, puis fais un essai sur route."],
                 "Le total doit rester à zéro ou presque. Un seul cylindre : échange sa bobine ou sa bougie avec le voisin et recommence. Des ratés continus chauffent le catalyseur, ne roule pas ainsi.", .engine),
        ].compactMap(\.self)
    }

    /// Any measuring block, with the same curves and history as the guided checks.
    public static func trace(_ number: Int, labels: UnitLabels?) -> Analysis? {
        guard let group = UInt8(exactly: number) else { return nil }
        let known = labels?.group(number)
        let fields = known?.fields ?? (1...4).map { UnitLabels.Field(title: "Champ \($0)", unit: nil, low: nil, high: nil, when: nil, bits: nil, note: nil) }
        // Fields sharing the unit of the second one sit on the same scale.
        let unit = fields.count > 1 ? fields[1].unit : fields.first?.unit
        let pair = fields.indices.filter { fields[$0].unit == unit && unit != nil }
        return Analysis(
            id: String(format: "groupe-%03d", number), title: String(format: "Groupe %03d", number), question: known?.title ?? "Quatre champs en courbe", group: group,
            fields: fields, pair: pair.isEmpty ? [0] : Array(pair.prefix(4)), steps: ["Place le moteur dans les conditions à observer, puis démarre la mesure."],
            reading: known == nil ? "Ce groupe n’est pas décrit pour ton moteur. L’unité indique ce que chaque champ mesure." : "Compare chaque champ à la plage attendue. Garde la mesure pour la relire après une réparation.",
            zone: .engine, moving: false)
    }
}
