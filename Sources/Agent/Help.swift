import Foundation

/// Texts of the command line. Written once, read by people and by agents.
public enum Help {
    public static let overview: String = {
        var text = """
            golfiv, la ligne de commande de Golf IV.

            Usage : golfiv <commande> [options]
            L’app doit être ouverte. Si elle ne l’est pas, golfiv l’ouvre et attend.

            """
        for family in Command.families {
            text += "\n\(family.title)\n"
            for item in Command.family(family.names) { text += "  " + item.name.padding(toLength: 18, withPad: " ", startingAt: 0) + (item.effect == .act ? "[accord] " : "") + item.summary + "\n" }
        }
        return text + """

            Aide
              guide             Mode d’emploi pour un agent. À lire une fois.
              help <commande>   Paramètres et exemple.
              commands          Toutes les commandes en JSON.
              version

            Options communes
              --json '{…}'      Paramètres en JSON, ou --json - pour l’entrée standard.
              --pretty          Réponse indentée. Par défaut dans un terminal.
              --compact         Réponse sur une ligne. Par défaut ailleurs.
              --no-launch       N’ouvre pas l’app.
            """
    }()

    public static func page(_ command: Command) -> String {
        var text = "\(command.name) : \(command.summary)\n\(command.effect.meaning)\n\nUsage : \(command.usage)\n"
        if !command.parameters.isEmpty {
            text += "\n"
            let width = command.parameters.map(\.name.count).max()! + 4
            for item in command.parameters {
                let name = item.positional ? item.name : "--" + item.name
                text += "  " + name.padding(toLength: width, withPad: " ", startingAt: 0) + item.summary + (item.required ? " Nécessaire." : "") + (item.repeats ? " Répétable." : "") + "\n"
                text += "  " + String(repeating: " ", count: width) + "(" + item.kind.hint + ")\n"
            }
        }
        return text + "\nExemple : \(command.example)\n"
    }

    public static let guide: String = """
        # golfiv : mode d’emploi pour un agent

        golfiv pilote l’app Golf IV ouverte sur ce Mac : diagnostic, réparations, pièces, commandes, entretien et voiture 3D d’une Golf 4. Rien de ce que tu fais ne passe par Internet. L’app fait tout le travail et garde toutes ses protections : tu n’écris jamais dans ses fichiers toi-même.

        ## Commencer

        1. `golfiv status` donne l’état général.
        2. `golfiv commands` donne tout le catalogue en JSON. `golfiv help <commande>` détaille une commande.
        3. Agis, puis relis avec la commande `show` ou `list` correspondante si la suite en dépend.

        ## Règles de lecture

        - La réponse est du JSON sur la sortie standard. Un champ sans valeur est absent.
        - Une erreur va sur la sortie d’erreur : `{"error":{"code","message","hint"}}`. Suis `hint` avant de réessayer.
        - Les identifiants sont courts. Un début unique suffit.
        - Les dates sont au format AAAA-MM-JJ, les montants en euros, les distances en kilomètres.
        - Dans une commande `edit`, un champ absent ne change pas et une valeur vide efface.
        - Pour un texte avec apostrophes ou retours à la ligne, passe par `--json -` : `echo '{"title":"…"}' | golfiv repair add --json -`.

        ## Codes de sortie

        - 0 : fait.
        \(Refusal.Kind.allCases.map { "- \($0.exit) `\($0.rawValue)` : \($0.meaning)" }.joined(separator: "\n"))

        ## Ce que fait chaque type de commande

        \(Command.Effect.allCases.map { "- `\($0.rawValue)` : \($0.meaning)" }.joined(separator: "\n"))

        Une commande `act` affiche une question dans l’app et attend jusqu’à deux minutes. Préviens ton utilisateur avant de la lancer. Un refus est une réponse : ne redemande pas. Sur la voiture de démo, aucun accord n’est nécessaire.

        ## Ce que golfiv ne fait pas

        Codage, adaptation, réglages de base, codes d’accès et cartographie restent dans l’app, entre les mains du propriétaire. Les airbags ne sont jamais interrogés. `control` n’agit que sur la voiture 3D. Pour la vraie, c’est `output run`.

        ## Parcours utiles

        Pièce déjà commandée, en une fois :
        ```
        golfiv repair add --title "Colonne de direction" --urgency soon
        golfiv part add --name "Colonne de direction" --repair <id> --price 89.90 --link "https://…" --stage ordered --supplier Ovoko --number 1234 --shipping 21.08 --tracking 6A12345678901
        ```
        Colis arrivé, puis réparation faite :
        ```
        golfiv order receive <id>
        golfiv repair finish <id> --km 214500
        ```
        Un voyant est allumé :
        ```
        golfiv scan
        golfiv code 17965
        golfiv repair follow engine 17965
        ```
        Essayer sans voiture :
        ```
        golfiv connector use demo
        ```
        Reviens ensuite avec `golfiv connector use none` : les lectures de la démo ne se mélangent jamais à celles de la vraie voiture.

        ## Bon usage

        - Une lecture de la voiture à la fois. `busy` veut dire que le propriétaire ou une autre commande s’en sert : attends.
        - L’app refuse de changer de page pendant que le propriétaire remplit un formulaire.
        - N’invente ni référence, ni prix, ni kilométrage. Laisse le champ vide.
        - Un code défaut donne une piste, pas une pièce à changer. Lis `checks` avant de conseiller un achat.
        """

    /// The same catalogue as a page of the documentation.
    public static var markdown: String {
        Command.families.map { family in
            "## \(family.title)\n\n| Commande | Type | Rôle |\n|---|---|---|\n" + Command.family(family.names).map { "| `\($0.usage.dropFirst(7).description.replacingOccurrences(of: "|", with: "\\|"))` | \($0.effect.rawValue) | \($0.summary) |" }.joined(separator: "\n")
        }.joined(separator: "\n\n") + "\n"
    }
}
