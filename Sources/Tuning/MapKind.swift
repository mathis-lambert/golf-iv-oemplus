import Foundation

public enum MapCategory: String, CaseIterable, Sendable {
    case demand, limiters, turbo, injection, other
    public var title: String {
        switch self {
        case .demand: "Demande"
        case .limiters: "Limiteurs"
        case .turbo: "Turbo"
        case .injection: "Injection"
        case .other: "Autres"
        }
    }
}

public enum MapKind: String, Codable, CaseIterable, Sendable {
    case driverWish, torqueLimiter, smokeLimiter, fuelByAir, fuelByPressure
    case boostTarget, boostLimit, boostDuty, boostByTemperature, boostCutoff
    case injectionStart, injectionStartLimit, injectionDuration, durationSelector
    case startFuel, idleSpeed, fuelByTemperature, fuelCorrection, glow, recirculation
    case airSensor, pressureSensor, smokeSource, unknown

    public var title: String { card.title }
    /// What the map does, for someone who never opened one.
    public var purpose: String { card.purpose }
    public var category: MapCategory { card.category }
    public var value: MapScale { card.value }
    public var axes: (MapScale, MapScale) { (card.first, card.second) }
    /// Why the map is always read-only, nil when it can be edited.
    public var lock: String? { card.lock }

    /// Values that make physical sense. Anything else is refused.
    public var plausible: ClosedRange<Double> { card.plausible }

    struct Card {
        let title, purpose: String
        let category: MapCategory
        let value, first, second: MapScale
        let plausible: ClosedRange<Double>
        var lock: String?
    }

    private static let protection = "Cette carte protège le moteur. Elle reste comme à l’origine."
    private static let sensor = "Cette carte traduit le signal d’un capteur. La changer fausserait toutes les autres."

    var card: Card {
        switch self {
        case .driverWish:
            Card(title: "Demande du conducteur",
                 purpose: "La quantité de gazole demandée selon la pédale et le régime. Elle règle la réponse à l’accélérateur, avant tous les limiteurs.",
                 category: .demand, value: .fuel, first: .speed, second: .pedal, plausible: 0...90)
        case .torqueLimiter:
            Card(title: "Limiteur de couple",
                 purpose: "Le maximum de gazole autorisé à chaque régime, moins en altitude. C’est lui qui fixe le couple du moteur à pleine charge.",
                 category: .limiters, value: .fuel, first: .atmosphere, second: .speed, plausible: 0...90)
        case .smokeLimiter:
            Card(title: "Limiteur de fumée",
                 purpose: "Le maximum de gazole autorisé selon l’air mesuré par le débitmètre. Il évite la fumée noire et la surchauffe quand l’air manque.",
                 category: .limiters, value: .fuel, first: .speed, second: .air, plausible: 0...90)
        case .fuelByAir:
            Card(title: "Quantité selon l’air",
                 purpose: "Une limite de gazole calculée depuis la masse d’air. Elle complète le limiteur de fumée.",
                 category: .limiters, value: .fuel, first: .speed, second: .air, plausible: 0...90)
        case .fuelByPressure:
            Card(title: "Quantité selon la pression",
                 purpose: "Une limite de gazole calculée depuis la pression de turbo. Elle retient l’injection tant que le turbo n’a pas soufflé.",
                 category: .limiters, value: .fuel, first: .speed,
                 second: .init("Pression de turbo", "mbar", 1), plausible: 0...90)
        case .boostTarget:
            Card(title: "Consigne de turbo",
                 purpose: "La pression que le calculateur demande au turbo selon le régime et la quantité injectée.",
                 category: .turbo, value: .pressure, first: .speed, second: .fuel, plausible: 700...2_650)
        case .boostLimit:
            Card(title: "Limite de turbo",
                 purpose: "La pression à ne jamais dépasser, selon l’altitude et le régime. Elle évite de faire tourner le turbo trop vite.",
                 category: .turbo, value: .pressure, first: .atmosphere, second: .speed, plausible: 700...2_650)
        case .boostDuty:
            Card(title: "Commande de géométrie (N75)",
                 purpose: "La position de départ des ailettes du turbo, avant correction par le capteur de pression.",
                 category: .turbo, value: .duty, first: .speed, second: .fuel, plausible: 0...100)
        case .boostByTemperature:
            Card(title: "Turbo selon la température",
                 purpose: "Réduit la pression de turbo quand l’air est trop chaud.",
                 category: .turbo, value: .raw, first: .raw, second: .temperature, plausible: -32_768...32_767,
                 lock: Self.protection)
        case .boostCutoff:
            Card(title: "Coupure de surpression (SVBL)",
                 purpose: "Au-delà de cette pression, le calculateur se met en sécurité. Une seule valeur pour tout le bloc.",
                 category: .turbo, value: .pressure, first: .raw, second: .raw, plausible: 700...3_200,
                 lock: Self.protection)
        case .injectionStart:
            Card(title: "Début d’injection",
                 purpose: "Le moment où l’injection commence, en degrés avant le point mort haut. Il existe une carte par température d’eau.",
                 category: .injection, value: .advance, first: .speed, second: .fuel, plausible: -15...40)
        case .injectionStartLimit:
            Card(title: "Limite de début d’injection",
                 purpose: "L’avance maximale selon la température.",
                 category: .injection, value: .advance, first: .speed, second: .temperature, plausible: -20...60,
                 lock: Self.protection)
        case .injectionDuration:
            Card(title: "Durée d’injection",
                 purpose: "Combien de temps l’injecteur reste ouvert pour livrer la quantité voulue. Trop long, le gazole brûle tard et chauffe l’échappement.",
                 category: .injection, value: .duration, first: .fuel, second: .speed, plausible: 0...60)
        case .durationSelector:
            Card(title: "Choix de la carte de durée",
                 purpose: "Indique quelle carte de durée utiliser selon le début d’injection.",
                 category: .injection, value: .init("Numéro de carte", "", 1.0 / 256, digits: 1), first: .advance,
                 second: .raw, plausible: 0...10,
                 lock: "Cette table relie les cartes entre elles. La changer rendrait les durées fausses.")
        case .startFuel:
            Card(title: "Quantité au démarrage",
                 purpose: "Le gazole injecté pendant le lancement, selon le régime et la température.",
                 category: .other, value: .fuel, first: .speed, second: .temperature, plausible: 0...120,
                 lock: "Une erreur ici peut empêcher le moteur de démarrer.")
        case .idleSpeed:
            Card(title: "Ralenti", purpose: "Le régime de ralenti selon la température d’eau.",
                 category: .other, value: .speed, first: .temperature, second: .raw, plausible: 500...1_500,
                 lock: "Le ralenti se règle au diagnostic, sans toucher au programme.")
        case .fuelByTemperature:
            Card(title: "Quantité selon la température d’air",
                 purpose: "Réduit le gazole quand l’air admis est trop chaud.",
                 category: .limiters, value: .init("Part autorisée", "%", 0.01), first: .temperature, second: .speed,
                 plausible: 0...200, lock: Self.protection)
        case .fuelCorrection:
            Card(title: "Correction de quantité",
                 purpose: "Une correction interne de la quantité injectée.",
                 category: .injection, value: .init("Correction", "", 0.002441, digits: 2), first: .speed, second: .fuel,
                 plausible: -100...100, lock: "Son effet exact n’est pas documenté.")
        case .glow:
            Card(title: "Préchauffage", purpose: "La durée de préchauffage selon la température.",
                 category: .other, value: .init("Durée", "s", 0.01, digits: 1), first: .raw, second: .temperature,
                 plausible: 0...330, lock: "Une erreur ici peut empêcher le moteur de démarrer.")
        case .recirculation:
            Card(title: "Recyclage des gaz (RGE)",
                 purpose: "La masse d’air visée quand le moteur recycle une partie de ses gaz d’échappement.",
                 category: .other, value: .air, first: .speed, second: .fuel, plausible: 0...3_276,
                 lock: "Le recyclage des gaz fait partie de l’antipollution. L’atelier l’affiche, il ne le modifie pas.")
        case .airSensor:
            Card(title: "Courbe du débitmètre", purpose: "Traduit le signal du débitmètre en masse d’air.",
                 category: .other, value: .raw, first: .raw, second: .raw, plausible: -32_768...32_767, lock: Self.sensor)
        case .pressureSensor:
            Card(title: "Courbe du capteur de pression", purpose: "Traduit le signal du capteur en pression.",
                 category: .other, value: .raw, first: .raw, second: .raw, plausible: -32_768...32_767, lock: Self.sensor)
        case .smokeSource:
            Card(title: "Source du limiteur de fumée",
                 purpose: "Indique si la fumée est limitée par le débitmètre ou par la pression.",
                 category: .limiters, value: .raw, first: .raw, second: .raw, plausible: 0...257, lock: Self.protection)
        case .unknown:
            Card(title: "Carte inconnue", purpose: "Sa forme ressemble à une carte, mais rien ne dit à quoi elle sert.",
                 category: .other, value: .raw, first: .raw, second: .raw, plausible: -32_768...32_767,
                 lock: "On ne modifie pas une carte dont le rôle est inconnu.")
        }
    }
}
