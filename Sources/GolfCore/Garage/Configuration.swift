import Foundation

public struct Configuration: Codable, Equatable, Sendable {
    public enum Rims: String, CaseIterable, Codable, Sendable {
        case star = "Étoile"
        case six = "6 branches"
        case mesh = "Nid d’abeille"
        case aristo = "Aristo"
    }
    /// The three clusters sold with the car.
    public enum Instruments: String, CaseIterable, Codable, Sendable { case plain, small, large }
    public var instruments: Instruments?
    public var five = true
    public var wheel: Int?
    public var decor: Int?
    public var paintedTrim: Bool?
    public var rimTone: Int?
    public var sport = false
    public var rims = Rims.star
    public var wing = false
    public var rack = false
    public var aerial = true
    public var shortMast: Bool?
    public var wiper = true
    public var trim = true
    public var blackCaps = false
    var mounting: Fitment?
    var shades: Glazing?
    public var color = "LB5N"
    public var year = 2001
    public var edition = "À identifier"
    public var textile = "À identifier"
    public var options: Set<String> = []
    public init() {}
    public var finish: Finish { Finish.range.first { $0.id == color } ?? Finish.range[0] }
    public var visible: Set<String> {
        var groups: Set<String> = [five ? "Five" : "Three", sport ? "Sport" : "Street"]
        groups.insert(rims.tag)
        if aerial { groups.insert(shortMast == true ? "AerialShort" : "AerialLong") }
        for (tag, enabled) in [
            ("Wing", wing), ("Rack", rack), ("Aerial", aerial), ("Wiper", wiper), ("Strip", trim),
        ] where enabled { groups.insert(tag) }
        return groups
    }
    public static let groups: Set<String> = [
        "Three", "Five", "Street", "Sport", "Six", "Star", "Mesh", "Aristo", "Wing", "Rack", "Aerial", "AerialShort", "AerialLong", "Wiper", "Strip",
    ]
    public var warnings: [String] {
        var notes: [String] = []
        if edition == "UK · V6 4MOTION" && ["LA1W", "LC6W", "LC3X"].contains(color) {
            notes.append("Cette teinte était exclue sur V6 4MOTION au catalogue UK 2003.")
        }
        if edition.hasPrefix("UK ·") {
            if year != 2003 { notes.append("Le catalogue britannique consulté concerne le millésime 2003.") }
            if !finish.inUKBrochure {
                notes.append("Teinte absente du nuancier britannique consulté.")
            }
            if textile != "À identifier" && !textiles.contains(textile) {
                notes.append("Sellerie hors sélection pour cette finition dans la brochure UK.")
            }
        }
        if !five && options.contains("Vitres arrière électriques") {
            notes.append("Vérifier le vitrage arrière de la trois portes.")
        }
        if edition == "DE · R32" && year < 2002 {
            notes.append("La Golf IV R32 a été lancée en 2002.")
        }
        for group in Self.exclusiveOptions where options.intersection(group).count > 1 {
            notes.append("Choix contradictoires dans l’inventaire. Vérifier les équipements montés.")
            break
        }
        return notes
    }
    public static let trims = [
        ("France", ["Confort", "Sport", "Basis", "Carat", "Confort +", "Sport +", "Match", "GTI"]),
        (
            "Allemagne",
            [
                "Basis", "Trendline", "Comfortline", "Highline", "GTI", "Generation", "Edition",
                "Sport Edition", "eGeneration", "GTI 25 Jahre", "Spezial", "Champ", "Ocean", "Pacific",
                "GT Sport", "R32",
            ]
        ),
        ("Royaume-Uni", ["E", "S", "SE", "GTI", "GTI 150 bhp", "V5", "V6 4MOTION"]),
    ]
    public static let markets = ["FR", "DE", "UK"]
    static let exclusiveOptions: [Set<String>] = [
        ["Climatisation manuelle", "Climatronic"],
        ["Radio Beta", "Radio Gamma", "Sony XAV-AX3005DB"],
    ]
    public mutating func setOption(_ name: String, enabled: Bool) {
        if enabled {
            for group in Self.exclusiveOptions where group.contains(name) {
                options.subtract(group)
            }
            options.insert(name)
        } else {
            options.remove(name)
        }
    }

    public static let equipment = [
        (
            "Confort",
            [
                "Climatisation manuelle", "Climatronic", "Sièges chauffants", "Accoudoir central",
                "Toit ouvrant", "Régulateur de vitesse",
            ]
        ),
        (
            "Accès",
            [
                "Verrouillage centralisé", "Télécommande", "Alarme", "Vitres avant électriques",
                "Vitres arrière électriques", "Rétroviseurs chauffants",
            ]
        ),
        (
            "Visibilité",
            ["Antibrouillards", "Xénon", "Lave-phares", "Détecteur de pluie", "Rétroviseur électrochrome"]
        ),
        (
            "Habitacle",
            [
                "Ordinateur de bord", "Volant cuir", "Sièges sport", "Radio Beta", "Radio Gamma", "Chargeur CD",
                "Navigation", "Sony XAV-AX3005DB",
            ]
        ),
    ]
    public static let airport = [
        "AH · Tissu Airport noir", "AJ · Tissu Airport gris", "AM · Tissu Airport beige",
    ]
    public static let motion = [
        "CM · Velours Motion noir", "CZ · Velours Motion beige", "CR · Velours Motion gris",
        "VA · Cuir partiel noir", "VE · Cuir partiel gris", "VH · Cuir partiel beige",
    ]
    public static let sports = [
        "RD · Sport noir et anthracite", "RE · Sport noir et rouge", "RF · Sport gris", "RG · Sport beige",
        "RJ · Sport noir et bleu", "VV · Cuir partiel noir", "VR · Cuir partiel gris",
        "VW · Cuir partiel beige",
    ]
    public var textiles: [String] {
        switch edition {
        case "UK · E", "UK · S": Self.airport
        case "UK · SE": Self.motion
        case "UK · GTI 150 bhp": Self.sports.filter { !$0.hasPrefix("RF") && !$0.hasPrefix("RG") }
        case "UK · GTI", "UK · V5", "UK · V6 4MOTION": Self.sports
        default: Self.airport + Self.motion + Self.sports
        }
    }
}
public struct BuildProfile: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var build: Configuration
    public init(_ title: String, _ build: Configuration) {
        id = UUID()
        self.title = title
        self.build = build
    }
}
extension Configuration {
    public var isValid: Bool {
        let trims = Self.trims.enumerated().flatMap { index, group in
            group.1.map { Self.markets[index] + " · " + $0 }
        }
        guard [wheel, decor, rimTone].allSatisfy({ (0...2).contains($0 ?? 0) }) else { return false }
        return fitment.isValid && glazing.isValid && (1997...2003).contains(year) && finish.id == color
            && options.isSubset(of: Self.equipment.flatMap { $0.1 })
            && (edition == "À identifier" || trims.contains(edition))
            && (textile == "À identifier" || (Self.airport + Self.motion + Self.sports).contains(textile))
    }
}
