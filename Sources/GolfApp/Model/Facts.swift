import GolfCore

/// What the owner wants to know before opening a page.
extension Place {
    @MainActor func facts(_ w: Workshop) -> [Tips.Fact] {
        // Results of the demonstration car never pass for those of the owner's car.
        let last = w.reports.first { ($0.mode == .simulation) == w.demo }
        let copies = w.backups.filter { $0.demo == w.demo }, trips = w.drive.headers.filter { ($0.simulation != nil) == w.demo }
        let source: [Tips.Fact] = w.demo ? [.init("Source", "Démo")] : []
        switch self {
        case .diagnostic:
            return [.init("Dernière lecture", last?.date.day ?? "Aucune"), .init("Défauts trouvés", last.map { "\($0.faults.count)" } ?? "À lire")] + (w.demo ? source : [.init("Rapports", "\(w.reports.count)")])
        case .repairs, .state:
            let state = w.state
            return [.init("À régler", "\(state.items.count)"), .init("Au plus grave", state.worst?.title ?? "Rien"), .init("Dernière lecture", last?.date.day ?? "Aucune")]
        case .health: return [.init("Mesures gardées", "\(w.captures.filter { $0.demo == w.demo }.count)"), .init("Contrôles", "\(w.checks.count)")]
        case .dossier: return [.init("Fiches", "\(w.service.log.history.count)"), .init("Rapports", "\(w.reports.count)")]
        case .worklist: return [.init("Ouvertes", "\(w.repairs.filter { w.book.stage($0).open }.count)"), .init("Terminées", "\(w.repairs.filter { w.book.stage($0) == .closed }.count)")]
        case .articles: return [.init("À commander", "\(w.articles(.toOrder).count)"), .init("En route", "\(w.articles(.ordered).count)")]
        case .scan: return [.init("Durée", w.demo ? "10 secondes" : "1 à 2 minutes"), .init("Dernier scan", last?.date.day ?? "Aucun")]
        case .units: return [.init("Calculateurs connus", "\(Module.usb.count)"), .init("Débloqués en écriture", "\(w.vehicle.verified.count)")]
        case .reports: return [.init("Rapports", "\(w.reports.count)")] + (last.map { [.init("Dernier", $0.summary)] } ?? [])
        case .analyses: return [.init("Moteur", w.vehicle.motor?.code ?? "À préciser"), .init("Contrôles prêts", "\(w.analyses.count)")]
        case .program: return [.init("Copies", "\(copies.count)"), .init("Dernière copie", copies.first?.date.day ?? "Aucune")] + source
        case .tuning: return [.init("Projets", "\(w.maps.projects.count)")]
        case .comfort: return [.init("Écriture", "Copie créée avant")]
        case .backups: return [.init("Copies", "\(copies.count)"), .init("Dernière", copies.first?.date.moment ?? "Aucune")]
        case .drive, .trips: return [.init("Trajets", "\(trips.count)"), .init("Dernier", trips.first?.start.day ?? "Aucun")] + source
        case .live: return [.init("Source", w.connector?.kind.title ?? (w.demo ? "Démo" : "À choisir")), .init("Rythme", "1 mesure par seconde")]
        case .garage, .paint: return [.init("Teinte", w.garage.current.finish.name), .init("Code", w.garage.current.finish.id)] + (self == .garage ? [.init("Jantes", w.garage.current.rims.name)] : [])
        case .wheels:
            let build = w.garage.current
            return [.init("Jantes", build.rims.name), .init("Pneus", build.rims.tyre(alternate: build.fitment.alternate).label)]
        case .body: return [.init("Portes", w.garage.current.five ? "5" : "3"), .init("Boucliers", w.garage.current.sport ? "Sport" : "Origine")]
        case .looks: return [.init("Enregistrées", "\(w.garage.projects.count)")]
        case .service, .due:
            guard let next = w.service.nextReminder else { return [.init("Prochaine échéance", "Aucune")] }
            return [.init(next.title, next.summary)]
        case .log: return [.init("Fiches", "\(w.service.log.entries.count)")]
        case .vehicle: return [.init("Moteur", w.vehicle.motor.map { $0.title + ", " + $0.code } ?? "À préciser"), .init("Année", "\(w.garage.current.year)")]
        case .checkup: return [.init("Durée", "10 à 30 secondes"), .init("Connecteur", "Tous")]
        case .cars: return [.init("Voitures", "\(w.fleet.cars.count)")]
        case .link: return [.init("En service", w.connector?.kind.title ?? (w.demo ? "Démo" : "Aucun"))]
        default: return []
        }
    }

    /// When to come here.
    var why: String {
        switch self {
        case .scan: "Le bon départ. Un voyant allumé, un bruit, un achat : lis tout avant de démonter."
        case .state: "Les défauts lus et ce que tu as déclaré, au même endroit. La liste évolue à chaque scan."
        case .health: "Une valeur qui dérive se voit avant la panne. Chaque point est une vraie lecture."
        case .dossier: "Choisis ce qu’il montre. Le numéro de série et les coûts restent masqués si tu veux."
        case .layout: "Mets en premier ce dont tu te sers."
        case .agents: "Un agent peut chercher une pièce, noter la commande et suivre le colis pendant que tu es sous la voiture."
        case .shortcuts: "Pour garder une main sur la clé de dix."
        case .declare: "Montre la pièce sur la voiture, dis ce qui ne va pas. L’app suit la suite avec toi."
        case .worklist: "Pièces, étapes, date, coût. Une réparation se termine quand un scan confirme que le défaut n’est plus là."
        case .articles: "Regroupe plusieurs pièces dans une commande et suis son arrivée."
        case .controls: "Teste une fonction sans démonter : si le calculateur la commande et que rien ne bouge, cherche côté câblage ou pièce."
        case .units: "Pour aller droit au moteur, à l’ABS ou au confort : défauts, mesures, actionneurs, codage."
        case .reports: "Compare avant et après une réparation. Un défaut effacé y reste écrit."
        case .tuning: "Tu pars du fichier lu dans ta voiture. L’original ne change jamais, chaque export est contrôlé octet par octet."
        case .comfort(.comfort): "Fermeture en roulant, clignotants à la fermeture, bips. La voiture 3D te montre l’effet."
        case .comfort: "Réglages du combiné, vus sur les vrais cadrans."
        case .backups: "Chaque écriture commence par une copie. Rends au calculateur ses valeurs d’avant."
        case .live: "Régime, vitesse, turbo et températures pendant que tu roules, avec un passager au clavier."
        case .trips: "Retrouve l’instant où ça a coupé, puis partage les mesures."
        case .paint: "Survole une teinte pour l’essayer, clique pour la garder."
        case .wheels: "Vois ce que donnent une taille, un ET ou des cales avant d’acheter."
        case .body: "Trois ou cinq portes, boucliers, becquet, vitres teintées."
        case .cabin: "Assieds-toi au volant et change les matières."
        case .lights: "Ouvre, allume, balaie. Tout ce qui bouge sur la voiture."
        case .parts: "Comprends ce qui se cache derrière un panneau avant de le démonter."
        case .looks: "Garde plusieurs versions de ta Golf et passe de l’une à l’autre."
        case .photo: "Une image en 3 840 points, prête pour un fond d’écran ou une annonce."
        case .due: "Distribution, vidange, contrôle technique : ce qui arrive en premier."
        case .log: "Qui a fait quoi, à quel kilométrage, pour combien. Joins les factures."
        case .meter: "Les échéances en kilomètres se calculent à partir de ce relevé."
        case .vehicle: "Le moteur choisit les analyses et les valeurs attendues."
        case .checkup: "Ce que lit un garage ou le contrôle technique sur la prise OBD. Marche avec tous les connecteurs."
        case .cars: "Une Golf de tous les jours, une en projet. Rien ne se mélange."
        case .link: "Le connecteur que tu as, et ce qu’il sait faire sur une Golf IV."
        case .data: "Tout reste sur ce Mac. Pense à copier l’ensemble de temps en temps."
        case .display: "Allège la 3D si le Mac chauffe."
        default: ""
        }
    }
}
