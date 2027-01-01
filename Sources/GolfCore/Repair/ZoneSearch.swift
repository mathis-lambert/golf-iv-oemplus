import Foundation

extension Zone {
    /// Parts of the car in the order in which one walks around it.
    public enum Area: String, CaseIterable, Sendable {
        case bay = "Sous le capot", cabin = "Habitacle", body = "Carrosserie", ground = "Roues et dessous"
        public var zones: [Zone] {
            switch self {
            case .bay: [.engine, .turbo, .injection, .cooling, .battery, .gearbox]
            case .cabin: [.steering, .cluster, .console, .pedals, .climate, .seats, .cabin]
            case .body: [.lights, .bumperFront, .windscreen, .doorFrontLeft, .doorFrontRight, .doorRearLeft, .doorRearRight, .roof, .tailgate, .bumperRear, .tank]
            case .ground: [.frontLeft, .frontRight, .rearLeft, .rearRight, .underbody, .exhaust]
            }
        }
    }
    /// What the owner can choose. Comfort sits at the same place as the cabin.
    public static let choices = Area.allCases.flatMap(\.zones)

    /// Names of the parts found there, as they are said in a garage.
    private var words: String {
        switch self {
        case .engine: "culasse distribution courroie accessoire bloc huile carter joint piston soupape bougie préchauffage support moteur vilebrequin poulie alternateur"
        case .turbo: "wastegate durite échangeur intercooler admission collecteur débitmètre filtre air géométrie n75 egr papillon map"
        case .injection: "injecteur pompe gazole essence gicleur rail tandem filtre gasoil carburant"
        case .exhaust: "silencieux pot ligne catalyseur flexible sonde lambda downpipe"
        case .battery: "alternateur démarreur charge cosse fusible masse relais électrique faisceau"
        case .frontLeft, .frontRight: "roue pneu jante frein disque plaquette étrier amortisseur ressort rotule cardan roulement moyeu capteur abs biellette triangle"
        case .rearLeft, .rearRight: "roue pneu jante frein disque plaquette tambour étrier amortisseur ressort roulement moyeu capteur abs"
        case .doorFrontLeft: "conducteur rétroviseur miroir vitre lève-vitre serrure poignée garniture joint charnière platine"
        case .doorFrontRight: "passager rétroviseur miroir vitre lève-vitre serrure poignée garniture joint charnière platine"
        case .doorRearLeft, .doorRearRight: "vitre lève-vitre serrure poignée garniture custode aile"
        case .tailgate: "coffre malle vérin lunette feu arrière essuie-glace arrière serrure logo becquet plage"
        case .cluster: "compteur compte-tours aiguille instrument tableau de bord témoin voyant écran jauge antidémarrage"
        case .console: "autoradio radio levier vitesse frein à main cendrier accoudoir pommeau soufflet prise obd tunnel"
        case .pedals: "pédale embrayage frein accélérateur repose-pied contacteur maître-cylindre"
        case .comfort: "verrouillage alarme"
        case .gearbox: "boîte vitesses embrayage volant moteur butée différentiel cardan synchro tringlerie"
        case .tank: "réservoir trappe bouchon carburant jauge pompe"
        case .lights: "phare optique ampoule clignotant antibrouillard xénon lentille feu avant"
        case .cabin: "tableau de bord planche ciel de toit moquette plafonnier boîte à gants tapis garniture airbag plastique insert"
        case .cooling: "radiateur ventilateur eau liquide calorstat thermostat durite vase expansion pompe à eau condenseur"
        case .windscreen: "pare-brise essuie-glace balai lave-glace gicleur baie capteur pluie rétroviseur intérieur"
        case .roof: "toit ouvrant antenne pavillon barres"
        case .bumperFront: "pare-chocs bouclier calandre capot aile lame plaque capteur température extérieure sonde radar"
        case .bumperRear: "pare-chocs bouclier plaque attelage crochet radar recul"
        case .underbody: "berceau triangle barre stabilisatrice train essieu silentbloc protection sous moteur corrosion plancher bas de caisse rotule amortisseur ressort"
        case .steering: "colonne de direction volant commodo comodo contacteur à clé neiman antivol crémaillère direction assistée pompe rotule spirale airbag conducteur"
        case .seats: "siège banquette ceinture dossier appuie-tête glissière chauffant mousse tissu cuir"
        case .climate: "climatisation compresseur chauffage radiateur de chauffage pulseur soufflerie volet aérateur filtre habitacle pollen gaz ventilation"
        }
    }

    /// Zones that answer to a few words, the best first. Everything when nothing is typed.
    public static func search(_ text: String) -> [Zone] {
        let parts = plain(text).split(separator: " ").map(String.init)
        guard !parts.isEmpty else { return choices }
        return ranked(parts, strict: true).map(\.zone)
    }
    /// Zone hinted by the name of a part, when only one stands out.
    public static func guess(_ text: String) -> Zone? {
        // Sides are said apart: "miroir droit" is a door, not a wheel.
        let small: Set = ["de", "du", "des", "la", "le", "les", "un", "une", "au", "aux", "et", "en", "sur", "casse", "cassee", "use", "usee", "hs", "neuf", "bruit"]
        let parts = plain(text).split(separator: " ").map(String.init).filter { $0.count > 2 && !small.contains($0) }
        let list = ranked(parts, strict: false)
        guard let first = list.first, first.score >= 4, list.count == 1 || first.score > list[1].score else { return nil }
        return first.zone
    }

    private static let index: [(zone: Zone, title: [String], words: [String])] = choices.map { zone in
        (zone, plain(zone.title).split(separator: " ").map(String.init), plain(zone.words).split(separator: " ").map(String.init))
    }
    private static func ranked(_ parts: [String], strict: Bool) -> [(zone: Zone, score: Int)] {
        var found = [(zone: Zone, score: Int)]()
        for (zone, title, words) in index {
            var score = 0
            for part in parts {
                // "pneus" finds "pneu", "dir" finds "direction".
                let short = part.count > 4 && part.hasSuffix("s") ? String(part.dropLast()) : part
                func hit(_ word: String) -> Bool { word == short || word == part || (strict || short.count > 4) && word.hasPrefix(short) }
                if title.contains(where: hit) { score += 5 } else if words.contains(where: hit) { score += 4 } else if strict { score = -1; break }
            }
            if score > 0 { found.append((zone, score)) }
        }
        return found.enumerated().sorted { ($1.element.score, $0.offset) < ($0.element.score, $1.offset) }.map(\.element)
    }
    static func plain(_ text: String) -> String {
        String(text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")).map { $0.isLetter || $0.isNumber ? $0 : " " })
    }
}
