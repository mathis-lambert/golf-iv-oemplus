import Foundation
import GolfCore

/// Every page of the app. The path keeps the way back.
enum Place: Hashable {
    case diagnostic, controls, scan, checkup, units, unit(Module), faults(Module), fault(Module, Fault), blocks(Module), basics(Module), basic(Module, Int), access(Module), outputs(Module), info(Module), reports, report(UUID)
    case repairs, state, health, worklist, declare(UUID?), repair(UUID), finish(UUID), articles, order(UUID?)
    case analyses, analysis(String)
    case tuning, tune(UUID), tuneMap(UUID, Int), tuneReview(UUID), tuneVersions(UUID), tuneExport(UUID)
    case program, comfort(Module), channels(Module), coding(Module), backups, backup(UUID)
    case drive, live, trips, trip(UUID)
    case garage, paint, wheels, body, cabin, lights, parts, looks, photo
    case service, due, log, dossier, record(UUID?, ServiceSchedule?), meter
    case settings, vehicle, cars, link, connect(ConnectorKind), data, layout, display, agents, shortcuts

    @MainActor func title(_ w: Workshop) -> String {
        switch self {
        case .diagnostic: "Diagnostic"
        case .controls: "Commandes"
        case .scan: "Scan complet"
        case .checkup: "Contrôle du moteur"
        case .units: "Calculateurs"
        case .unit(let m): m.title
        case .faults: "Défauts"
        case .fault(_, let f): f.label
        case .blocks: "Mesures"
        case .basics: "Réglages de base"
        case .basic(let m, let group): w.labels(for: m)?.settings.first { $0.group == group }?.title ?? String(format: "Groupe %03d", group)
        case .access: "Code d’accès"
        case .outputs: "Actionneurs"
        case .info: "Fiche"
        case .reports: "Rapports"
        case .report(let id): w.reports.first { $0.id == id }?.date.moment ?? "Rapport"
        case .repairs: "Réparations"
        case .state: "État de la voiture"
        case .health: "Santé"
        case .worklist: "Suivi"
        case .declare(let id): id == nil ? "Déclarer" : "Modifier"
        case .repair(let id): w.book.repairs.first { $0.id == id }?.kind.title ?? "Réparation"
        case .finish: "Réparation faite"
        case .articles: "Pièces et commandes"
        case .order(let id): id == nil ? "Nouvelle commande" : "Commande"
        case .analyses: "Analyse"
        case .analysis(let id): w.analysis(id)?.title ?? "Analyse"
        case .program: "Programmation"
        case .tuning: "Cartographie"
        case .tune(let id): w.maps.projects.first { $0.id == id }?.name ?? "Projet"
        case .tuneMap(_, let address): w.maps.bench?.original.map(at: address)?.title ?? "Carte"
        case .tuneReview: "Contrôle"
        case .tuneVersions: "Versions"
        case .tuneExport: "Export"
        case .comfort(let m): m == .comfort ? "Confort" : "Combiné"
        case .channels: "Adaptation"
        case .coding: "Codage"
        case .backups: "Sauvegardes"
        case .backup(let id): w.backups.first { $0.id == id }?.date.moment ?? "Sauvegarde"
        case .drive: "Rouler"
        case .live: "Instruments"
        case .trips: "Trajets"
        case .trip: "Trajet"
        case .garage: "Garage"
        case .paint: "Peinture"
        case .wheels: "Roues"
        case .body: "Carrosserie"
        case .cabin: "Habitacle"
        case .lights: "Feux et portes"
        case .parts: "Vue éclatée"
        case .looks: "Configurations"
        case .photo: "Photo"
        case .service: "Entretien"
        case .due: "À prévoir"
        case .log: "Carnet"
        case .record(let id, _): id == nil ? "Nouvelle fiche" : "Fiche"
        case .meter: "Compteur"
        case .settings: "Réglages"
        case .vehicle: "Ma Golf"
        case .cars: "Mes voitures"
        case .link: "Connecteur"
        case .connect(let kind): kind.title
        case .data: "Mes données"
        case .display: "Affichage"
        case .layout: "Accueil"
        case .agents: "Agents et terminal"
        case .shortcuts: "Raccourcis"
        case .dossier: "Dossier de la voiture"
        }
    }

    var shot: Shot {
        switch self {
        case .diagnostic, .scan, .units: .above
        case .unit(let m), .faults(let m), .blocks(let m), .basics(let m), .basic(let m, _), .access(let m), .outputs(let m), .info(let m), .channels(let m), .coding(let m):
            m.zone.shot
        case .comfort(let m): m == .cluster ? .gauges : Shot([0, 0.66, 0], yaw: 0.95, pitch: 0.12, distance: 7.2)
        case .fault(let m, let f): (f.entry?.zone ?? m.zone).shot
        case .repairs, .state, .health, .worklist, .declare, .dossier: .hero
        case .articles, .order: Shot([0, 0.62, 0], yaw: -0.62, pitch: 0.12, distance: 7.6)
        case .analyses, .analysis, .checkup, .tuning, .tune, .tuneMap, .tuneReview, .tuneVersions, .tuneExport: Zone.engine.shot
        case .drive, .live: .gauges
        case .garage, .looks, .photo: .hero
        case .paint: Shot([0, 0.62, 0], yaw: 0.98, pitch: 0.1, distance: 7)
        case .wheels: .wheel
        case .body: .rear
        case .cabin: .dashboard
        case .lights: .nose
        case .parts: .above
        case .service, .due, .log, .record: Shot([0, 0.62, 0], yaw: -0.62, pitch: 0.12, distance: 7.6)
        case .meter, .trip: .gauges
        case .program, .backups, .backup: .dashboard
        default: .hero
        }
    }
    /// What the connector must know how to do for this page.
    var needs: Feature? {
        switch self {
        case .units, .unit, .faults, .blocks, .basics, .basic, .access, .outputs, .info, .comfort, .channels, .coding, .analysis: .units
        case .checkup: .checkup
        case .live: .drive
        default: nil
        }
    }
    /// Forms and charts need more room than menus.
    var width: Double {
        switch self {
        case .tuneMap: 900
        case .record, .trip, .analysis, .report, .order, .repair, .health, .tune, .tuneReview: 600
        default: 448
        }
    }
}

struct MenuItem: Identifiable {
    let place: Place
    let detail: String
    let symbol: String
    var id: Place { place }
}

extension Place {
    static let main: [MenuItem] = [
        .init(place: .diagnostic, detail: "Scanner la voiture, comprendre et effacer les défauts", symbol: "stethoscope"),
        .init(place: .repairs, detail: "État de la voiture, pannes, pièces et commandes", symbol: "wrench.adjustable"),
        .init(place: .analyses, detail: "Contrôler turbo, air et injection en direct", symbol: "waveform.path.ecg"),
        .init(place: .program, detail: "Régler le confort, adapter et coder les calculateurs", symbol: "slider.horizontal.3"),
        .init(place: .drive, detail: "Instruments plein écran et enregistrement du trajet", symbol: "steeringwheel"),
        .init(place: .garage, detail: "Configurer et explorer ta Golf en 3D", symbol: "car.side"),
        .init(place: .service, detail: "Échéances, carnet et factures", symbol: "wrench.and.screwdriver"),
    ]

    var menu: [MenuItem] {
        switch self {
        case .diagnostic:
            [
                .init(place: .scan, detail: "Interroge tous les calculateurs à la suite", symbol: "dot.radiowaves.left.and.right"),
                .init(place: .checkup, detail: "Voyant moteur, défauts et tests antipollution", symbol: "engine.combustion"),
                .init(place: .units, detail: "Ouvre un calculateur précis", symbol: "cpu"),
                .init(place: .controls, detail: "Verrouillage, feux, essuie-glaces : en 3D ou sur ta Golf", symbol: "switch.2"),
                .init(place: .reports, detail: "Retrouve et compare les lectures passées", symbol: "doc.text"),
            ]
        case .repairs:
            [
                .init(place: .state, detail: "Ce qui ne va pas aujourd’hui, sur la voiture", symbol: "car.side.front.open"),
                .init(place: .health, detail: "Batterie, turbo, air : l’évolution au fil des lectures", symbol: "heart.text.square"),
                .init(place: .declare(nil), detail: "Une pièce cassée, un bruit, une idée d’amélioration", symbol: "plus.circle"),
                .init(place: .worklist, detail: "Chaque réparation, de la panne au contrôle", symbol: "list.bullet.clipboard"),
                .init(place: .articles, detail: "À commander, en route, en réserve", symbol: "shippingbox"),
            ]
        case .program:
            [
                .init(place: .comfort(.comfort), detail: "Verrouillage, clignotants, bips. Aperçu sur la voiture", symbol: "lock"),
                .init(place: .comfort(.cluster), detail: "Témoins, langue, rappel d’entretien", symbol: "gauge.with.dots.needle.50percent"),
                .init(place: .units, detail: "Adaptation et codage libres, calculateur par calculateur", symbol: "number"),
                .init(place: .tuning, detail: "Turbo, injection, limiteurs : travaille sur ton fichier d’origine", symbol: "square.grid.3x3.topleft.filled"),
                .init(place: .backups, detail: "Reviens aux valeurs d’avant une écriture", symbol: "clock.arrow.circlepath"),
            ]
        case .drive:
            [
                .init(place: .live, detail: "Démarre les cadrans, l’enregistrement suit", symbol: "gauge.with.dots.needle.67percent"),
                .init(place: .trips, detail: "Relis un trajet point par point", symbol: "point.topleft.down.to.point.bottomright.curvepath"),
            ]
        case .garage:
            [
                .init(place: .paint, detail: "Nuancier d’époque avec les codes peinture", symbol: "paintpalette"),
                .init(place: .wheels, detail: "Jantes, pneus, déport et cales", symbol: "circle.circle"),
                .init(place: .body, detail: "3 ou 5 portes, face avant, accessoires, vitres", symbol: "car.side"),
                .init(place: .cabin, detail: "Volant, inserts, sellerie, équipement", symbol: "carseat.left"),
                .init(place: .lights, detail: "Manipule phares, portes et essuie-glaces", symbol: "headlight.low.beam"),
                .init(place: .parts, detail: "Démonte la voiture pièce par pièce", symbol: "square.3.layers.3d.down.right"),
                .init(place: .looks, detail: "Enregistre et compare tes idées", symbol: "square.on.square"),
                .init(place: .photo, detail: "Cadre ta Golf et garde l’image", symbol: "camera"),
            ]
        case .service:
            [
                .init(place: .due, detail: "Ce qui arrive, par date et kilométrage", symbol: "calendar"),
                .init(place: .log, detail: "Interventions, coûts et factures", symbol: "book.closed"),
                .init(place: .meter, detail: "Relève le compteur pour dater les échéances", symbol: "gauge.with.needle"),
                .init(place: .dossier, detail: "Tout l’historique en PDF, pour toi, le garage ou la vente", symbol: "doc.richtext"),
            ]
        case .settings:
            [
                .init(place: .vehicle, detail: "Moteur, année et équipement", symbol: "car"),
                .init(place: .cars, detail: "Plusieurs voitures, chacune son dossier", symbol: "car.2"),
                .init(place: .link, detail: "Câble KKL, Carly, ELM327 ou voiture de démo", symbol: "cable.connector"),
                .init(place: .data, detail: "Sauvegarder et restaurer", symbol: "externaldrive"),
                .init(place: .layout, detail: "Ordre des sections, page de démarrage, scan automatique", symbol: "rectangle.grid.1x2"),
                .init(place: .display, detail: "Qualité de la 3D", symbol: "display"),
                .init(place: .agents, detail: "Laisse Claude Code et d’autres remplir tes dossiers", symbol: "terminal"),
                .init(place: .shortcuts, detail: "Tout ce qui se fait au clavier", symbol: "keyboard"),
            ]
        default: []
        }
    }
}
