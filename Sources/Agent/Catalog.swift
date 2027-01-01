import Foundation

extension Command {
    public static let urgencies = ["watch", "soon", "stop"], kinds = ["damage", "trouble", "upgrade"], stages = ["to-order", "ordered", "received", "fitted"]
    public static let controls = ["lock", "hazard", "beam", "wipers", "doors", "brakes", "dome", "parade"]
    public static let cameras = ["hero", "rear", "profile", "nose", "wheel", "above", "driver", "gauges", "dashboard", "console"]
    public static let services = ["engine", "brakes", "tyres", "electric", "inspection", "body", "other"]
    public static let pages = [
        "home", "diagnostic", "scan", "checkup", "controls", "units", "reports", "repairs", "state", "health", "worklist", "declare", "parts", "analyses", "program", "comfort", "cluster",
        "backups", "tuning", "drive", "live", "trips", "garage", "paint", "wheels", "body", "cabin", "lights", "explode", "looks", "photo", "service", "due", "log", "dossier", "settings",
        "vehicle", "cars", "connector", "data", "agents", "repair", "order", "report", "trip",
    ]

    private static let id = Parameter.word("id", .text, "Identifiant, ou son début s’il est unique.")
    private static let unit = Parameter.word("unit", .text, "Adresse ou nom : 01, engine, 17, cluster, 46, comfort… Voir « unit list ».")
    private static let limit = Parameter.option("limit", .whole, "Nombre de lignes, 20 sinon.")
    /// Same fields to write a repair and to correct it.
    private static func repair(_ new: Bool) -> [Parameter] {
        [.option("title", .text, "Ce qui ne va pas, ou l’idée.", required: new),
         .option("kind", .choice(kinds), "Pièce cassée, symptôme ou amélioration. damage sinon."),
         .option("zone", .text, "Endroit, voir « zone search ». Déduit du titre si c’est possible."),
         .option("urgency", .choice(urgencies), "À surveiller, à réparer, ne pas rouler. soon sinon."),
         .option("notes", .text, "Conditions, bruits, observations."),
         .option("planned", .day, "Jour prévu.")]
    }
    private static let order: [Parameter] = [
        .option("supplier", .text, "Boutique."), .option("number", .text, "Numéro de commande."), .option("date", .day, "Jour de la commande, aujourd’hui sinon."),
        .option("expected", .day, "Arrivée annoncée."), .option("shipping", .money, "Frais de port en euros."), .option("tracking", .text, "Numéro ou lien de suivi du colis."),
    ]
    private static func part(_ new: Bool) -> [Parameter] {
        [.option("name", .text, "Nom de la pièce.", required: new), .option("reference", .text, "Référence constructeur."), .option("link", .text, "Page web de l’article."),
         .option("price", .money, "Prix d’une unité en euros."), .option("quantity", .whole, "1 sinon."), .option("repair", .text, "Réparation servie, par son identifiant."),
         .option("stage", .choice(["to-order", "ordered", "received"]), "Où elle en est. ordered demande --order, ou les champs d’une nouvelle commande."),
         .option("order", .text, "Commande existante qui la contient.")] + order.map { .option($0.name, $0.kind, $0.summary + " Pour une nouvelle commande.") }
    }

    public static let all: [Command] = [
        // The app
        .init("status", .read, "Vue d’ensemble : voiture, connecteur, page, défauts, réparations et pièces en cours. À lancer en premier."),
        .init("open", .view, "Ouvre une page dans l’app.", [.word("page", .choice(pages), "Page."), .word("id", .text, "Pour repair, order, report et trip.", required: false)], example: "repair 3f2a91c0"),
        .init("log", .read, "Dernières commandes reçues par l’app, avec leur résultat."),
        // The 3D car
        .init("view", .view, "Règle la caméra et la lumière de la 3D.", [.option("camera", .choice(cameras), "Point de vue."), .option("night", .toggle, "Nuit ou jour."), .option("ignition", .toggle, "Contact de la voiture 3D.")], example: "--camera rear --night on"),
        .init("control", .view, "Actionne la voiture 3D, jamais la vraie.", [.word("name", .choice(controls), "Commande."), .word("state", .toggle, "Marche ou arrêt.")], example: "lock on"),
        .init("photo", .view, "Enregistre une image PNG de la voiture 3D.", [.word("file", .text, "Chemin du fichier."), .option("force", .flag, "Remplace un fichier existant.")], example: "~/Desktop/golf.png"),
        // Cars
        .init("car show", .read, "Fiche de la voiture ouverte : moteur, année, teinte, kilométrage."),
        .init("car list", .read, "Voitures connues de l’app."),
        .init("car select", .view, "Ouvre une autre voiture.", [id]),
        .init("car set", .record, "Corrige la fiche de la voiture ouverte.", [.option("name", .text, "Nom."), .option("engine", .text, "Code moteur, comme AJM, ASZ ou ALH."), .option("paint", .text, "Code peinture, comme LC9Z ou LA5G.")], example: "--engine AJM"),
        // Connector
        .init("connector list", .read, "Connecteurs déjà utilisés, et celui en service."),
        .init("connector use", .listen, "Choisit un connecteur déjà connu, la voiture de démo ou aucun.", [.word("id", .text, "Identifiant donné par « connector list », demo ou none.")], example: "demo"),
        .init("connector test", .listen, "Demande son nom au connecteur, sans réveiller la voiture."),
        // Diagnosis
        .init("scan", .listen, "Lit l’identité et les défauts des calculateurs à la suite. Câble KKL. 1 à 2 minutes.", [.option("all", .flag, "Tous les calculateurs, pas seulement les courants.")]),
        .init("checkup", .listen, "Contrôle générique du moteur : défauts, valeurs figées, tests antipollution. Tous les connecteurs."),
        .init("checkup clear", .act, "Efface les défauts moteur génériques. Un rapport est gardé avant."),
        .init("report list", .read, "Lectures passées, la plus récente d’abord.", [limit]),
        .init("report show", .read, "Contenu d’une lecture.", [id]),
        .init("code", .read, "Explique un code défaut : sens, causes, contrôles.", [.word("code", .text, "17965, 00928 ou P0101.")], example: "17965"),
        .init("state", .read, "Ce qui ne va pas aujourd’hui : défauts lus et problèmes déclarés, du plus grave au moins grave."),
        .init("health", .read, "Évolution des valeurs lues : batterie, alternateur, turbo, air."),
        .init("unit list", .read, "Calculateurs, leur adresse et ce que l’app sait d’eux."),
        .init("unit show", .listen, "Ouvre un calculateur : identité, codage, fonctions.", [unit], example: "engine"),
        .init("unit faults", .listen, "Lit la mémoire de défauts d’un calculateur.", [unit], example: "comfort"),
        .init("unit clear", .act, "Efface les défauts d’un calculateur. Un rapport est gardé avant.", [unit]),
        .init("unit measure", .listen, "Lit un ou plusieurs groupes de mesures.", [unit, .word("group", .whole, "Numéros de groupe, 1 à 255.", repeats: true), .option("samples", .whole, "Nombre de passages, 1 à 60. 1 sinon.")], example: "engine 3 11 --samples 5"),
        .init("output list", .read, "Sorties déjà vues sur un calculateur, dans son ordre.", [unit], example: "comfort"),
        .init("output run", .act, "Fait marcher une sortie : verrouillage, relais, aiguille. Passe par celles qui la précèdent.", [unit, .word("code", .whole, "Numéro donné par « output list ». Sans numéro, la sortie suivante.", required: false)], example: "comfort 1458"),
        .init("output stop", .listen, "Arrête le test en cours."),
        // Repairs
        .init("zone search", .read, "Endroits de la voiture, retrouvés par le nom d’une pièce.", [.word("text", .text, "Mots cherchés.", required: false, repeats: true)], example: "colonne de direction"),
        .init("repair list", .read, "Réparations ouvertes.", [.option("all", .flag, "Terminées comprises.")]),
        .init("repair show", .read, "Une réparation, avec ses pièces, étapes et lectures.", [id]),
        .init("repair add", .record, "Déclare un problème ou une idée.", repair(true), example: "--title \"Colonne de direction\" --urgency soon"),
        .init("repair follow", .record, "Suit un défaut lu comme une réparation, avec ses contrôles comme étapes.", [unit, .word("code", .text, "Code défaut.")], example: "engine 17965"),
        .init("repair edit", .record, "Corrige une réparation. Une valeur vide efface.", [id] + repair(false), example: "3f2a91c0 --planned 2027-01-09"),
        .init("repair step", .record, "Ajoute une étape, ou change l’état d’une étape existante.", [id, .word("text", .text, "Texte, ou numéro d’une étape avec --done."), .option("done", .toggle, "Faite ou non.")], example: "3f2a91c0 2 --done on"),
        .init("repair finish", .record, "Marque comme faite et l’inscrit au carnet.", [id, .option("date", .day, "Aujourd’hui sinon."), .option("km", .whole, "Kilométrage."), .option("workshop", .text, "Qui l’a faite."), .option("labour", .money, "Main-d’œuvre."), .option("note", .text, "Ce qui a été fait."), .option("fitted", .text, "Pièce montée, à répéter. Toutes les pièces reçues sinon.", repeats: true)], example: "3f2a91c0 --km 214500 --labour 0"),
        .init("repair reopen", .record, "Annule « faite », ou reprend une réparation dont le défaut est revenu.", [id]),
        .init("repair remove", .record, "Supprime une réparation. Ses pièces achetées vont en réserve.", [id]),
        // Parts and orders
        .init("part list", .read, "Pièces.", [.option("stage", .choice(stages), "Seulement celles-là."), .option("repair", .text, "Seulement pour cette réparation.")]),
        .init("part add", .record, "Ajoute une pièce, déjà commandée ou non.", part(true), example: "--name \"Colonne de direction\" --price 89.90 --stage ordered --supplier Ovoko --shipping 21.08 --tracking 6A12345678901"),
        .init("part edit", .record, "Corrige une pièce ou change son état. Une valeur vide efface.", [id] + part(false), example: "a81c02de --stage received"),
        .init("part remove", .record, "Supprime une pièce.", [id]),
        .init("order list", .read, "Commandes, leurs pièces et leur suivi.", [.option("all", .flag, "Déjà reçues comprises.")]),
        .init("order add", .record, "Réunit des pièces à commander dans une commande.", [.option("part", .text, "Pièce, à répéter.", required: true, repeats: true)] + order, example: "--part a81c02de --part 77b0c1aa --supplier Oscaro"),
        .init("order edit", .record, "Corrige une commande. Une valeur vide efface.", [id] + order, example: "5d10ab33 --tracking 6A12345678901"),
        .init("order receive", .record, "Tout est arrivé.", [id]),
        .init("order cancel", .record, "Supprime la commande, ses pièces redeviennent à commander.", [id]),
        // Service book
        .init("service list", .read, "Carnet d’entretien, le plus récent d’abord.", [limit]),
        .init("service due", .read, "Échéances à venir."),
        .init("service add", .record, "Inscrit une intervention au carnet.", [.option("title", .text, "Intitulé.", required: true), .option("kind", .choice(services), "Famille. other sinon."), .option("date", .day, "Aujourd’hui sinon."), .option("km", .whole, "Kilométrage."), .option("cost", .money, "Coût."), .option("workshop", .text, "Garage."), .option("notes", .text, "Détails."), .option("next-date", .day, "Prochaine échéance."), .option("next-km", .whole, "Prochaine échéance en kilomètres.")], example: "--title Vidange --kind engine --km 214500 --cost 62.40 --next-km 229500"),
        .init("service meter", .record, "Relève le compteur.", [.word("km", .whole, "Kilométrage."), .option("date", .day, "Aujourd’hui sinon.")], example: "214500"),
        // Trips and papers
        .init("trip list", .read, "Trajets enregistrés.", [limit]),
        .init("trip show", .read, "Résumé d’un trajet : durée, extrêmes, repères.", [id]),
        .init("dossier", .view, "Compose le PDF de la voiture.", [.word("file", .text, "Chemin du fichier."), .option("costs", .flag, "Montre les coûts."), .option("notes", .flag, "Montre les notes."), .option("serial", .flag, "Montre le numéro de série."), .option("force", .flag, "Remplace un fichier existant.")], example: "~/Desktop/golf.pdf"),
    ]

    /// Families, in the order of the help.
    public static let families: [(title: String, names: [String])] = [
        ("App", ["status", "open", "log"]), ("Voiture 3D", ["view", "control", "photo"]), ("Voitures", ["car"]), ("Connecteur", ["connector"]),
        ("Diagnostic", ["scan", "checkup", "report", "code", "state", "health", "unit", "output"]), ("Réparations", ["zone", "repair"]), ("Pièces et commandes", ["part", "order"]),
        ("Entretien et papiers", ["service", "trip", "dossier"]),
    ]
    public static func family(_ names: [String]) -> [Command] { all.filter { names.contains($0.name.split(separator: " ")[0].description) } }
}
