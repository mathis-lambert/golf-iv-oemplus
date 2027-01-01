# Golf IV

L’atelier de la Golf IV sur Mac : diagnostic par câble KKL, Carly ou ELM327, suivi des réparations et de la santé, réglages des calculateurs, cartographie sur fichier, instruments de bord, configurateur 3D et carnet d’entretien. Application native pour macOS 14 ou ultérieur, avec [Sparkle](https://sparkle-project.org) pour seule dépendance. Elle ne va sur Internet que pour chercher ses mises à jour, si tu l’acceptes, et n’envoie rien sur toi ni sur la voiture. L’autre accès réseau est celui d’un boîtier Wi-Fi, à l’adresse saisie.

> Les fonctions liées à la voiture ont été vérifiées avec la voiture de démonstration et des trames enregistrées. Rien n’a encore été essayé avec un connecteur branché sur une vraie Golf, ni avec un vrai fichier de calculateur. Voir [ce qui est vérifié](docs/verification.md).

| | |
|---|---|
| ![Accueil](docs/visuels/App-Accueil.jpg) | ![Défaut placé sur la voiture](docs/visuels/App-Defaut.jpg) |
| ![Instruments](docs/visuels/App-Rouler.jpg) | ![Habitacle](docs/visuels/App-Habitacle.jpg) |

## Installer

Télécharger le `.dmg` depuis la [page des versions](https://github.com/mathis-lambert/golf-iv-oemplus/releases), l’ouvrir et glisser Golf IV dans Applications. L’app est signée et validée par Apple. Les versions suivantes arrivent par le menu **Golf IV → Rechercher les mises à jour**, jamais pendant un échange avec la voiture.

Au premier lancement, cinq questions règlent l’app sur la voiture. Sans câble, choisir la voiture de démo : elle répond comme une vraie, avec trois défauts à trouver.

## Se repérer

| Section | Pour |
|---|---|
| **Diagnostic** | Scanner tous les calculateurs, comprendre et effacer les défauts, lire les groupes de mesure, essayer les actionneurs, [verrouiller et tester les commandes](docs/codage.md#commandes), lancer les réglages de base, entrer un code d’accès, comparer les rapports |
| **Réparations** | État de la voiture, pannes et casses déclarées, suivi, pièces et commandes, [santé et avant/après](docs/reparations.md) |
| **Analyse** | Contrôler turbo, air, injection et températures, poser des repères, garder une mesure et la comparer à la suivante |
| **Programmation** | Régler le confort et le combiné, adapter et coder un calculateur, revenir à une sauvegarde, travailler une [cartographie](docs/cartographie.md) |
| **Rouler** | Instruments plein écran, repères, chronos, relecture des trajets |
| **Garage** | Peinture, roues, carrosserie, habitacle, feux et portes, vue éclatée, photo en 4K |
| **Entretien** | Échéances, carnet, factures, compteur, dossier PDF |

Le chemin reste affiché en haut à gauche. Échap revient en arrière, ⌘0 à ⌘7 changent de section, ⌘R ouvre le scan. Réglages → Raccourcis les donne tous, Réglages → Accueil change l’ordre des sections et la page de démarrage. ⌘K cherche une page, un réglage, une peinture ou un code défaut comme P1557. Les flèches parcourent les menus, Entrée ouvre. Glisser tourne autour de la voiture, défiler approche, cliquer une pièce l’actionne.

## Avec un agent

L’app installe `golfiv`, une ligne de commande pensée pour Claude Code et les autres agents : réparations, pièces, commandes, lectures, voiture 3D. `golfiv guide` leur explique tout. Agir sur la vraie voiture demande ton accord dans l’app. Détails : [docs/cli.md](docs/cli.md).

## Écrire dans la voiture

1. L’app lit l’identité du calculateur. Tu confirmes une fois que c’est bien le tien, ce qui débloque l’écriture pour lui seul.
2. Les valeurs actuelles sont copiées sur le disque avant chaque écriture.
3. La valeur écrite est relue et comparée.

Les airbags ne sont jamais contactés. L’ABS et l’antidémarrage n’acceptent ni codage ni adaptation. L’app n’écrit jamais la cartographie par le câble. Détails : [réglages et codage](docs/codage.md), [protocoles et câble](docs/protocoles.md).

## Développer

Il faut Xcode 27 et [Git LFS](https://git-lfs.com). Les scènes Blender ne sont pas téléchargées d’office : `git lfs pull --include Art --exclude ""`.

```sh
Scripts/package.sh && open "Golf IV.app"
swift test
Scripts/check.sh journey            # parcourt toutes les pages dans une vraie fenêtre, images dans .build/journey
Scripts/check.sh journey hands      # clics, clavier et écriture sur la voiture de démo
Scripts/check.sh look shot=rear night beam=low   # une image de la scène 3D, options en tête du script
Scripts/check.sh agent              # chaque commande de golfiv contre la vraie fenêtre
Scripts/check.sh live               # instruments de conduite
Scripts/check.sh pace               # fluidité : survol, caméra, coût d’une image
Scripts/check.sh viewport           # configurations et rotation
```

Ces contrôles travaillent sur un dossier jetable et n’ouvrent jamais les données de l’utilisateur. Chaque pull request relance les tests et ouvre l’app sur Apple Silicon et sur Intel. Versions et publication : [docs/publier.md](docs/publier.md).

| Cible | Rôle |
|---|---|
| `GolfCore` | Protocoles KW1281, KWP2000 et ISO 9141-2, ELM327, défauts, mesures nommées, réglages, réparations, santé, voiture de démo, carnet |
| `Connectors` | Câble FTDI, ELM327 série, Bluetooth et Wi-Fi, cadences |
| `Tuning` | Fichiers EDC15P : reconnaissance, édition, sécurité, sommes de contrôle, export |
| `Agent` | Catalogue des commandes, aide et liaison locale de `golfiv` |
| `CommandLine` | La commande `golfiv` |
| `GolfApp` | Interface SwiftUI et scène SceneKit |

Le modèle se retouche dans Blender ([Art](Art/README.md)). Après un export vers `Art/Golf.usdz`, `swift -O Art/bake.swift Art/Golf.usdz Sources/GolfApp/Resources/Golf.scn` prépare la version embarquée. Modèles, scènes et environnements passent par Git LFS.

Direction visuelle : [DESIGN.md](DESIGN.md). Données et sauvegardes : [docs/sauvegardes.md](docs/sauvegardes.md). Attributions : [Art/CREDITS.md](Art/CREDITS.md).

## Licence et contributions

Le code est sous [licence MIT](LICENSE). La voiture 3D, le garage et leurs images, dans `Art`, `docs/visuels` et `Sources/GolfApp/Resources`, sont sous [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) et dérivent en partie du travail cité dans les [attributions](Art/CREDITS.md). Pour participer : [CONTRIBUTING.md](CONTRIBUTING.md).

Une erreur dans un calculateur peut immobiliser la voiture. Tu utilises l’app sous ta responsabilité, sans garantie.

Projet indépendant, sans lien avec Volkswagen AG. Volkswagen, VW et Golf sont des marques de Volkswagen AG, citées pour désigner la voiture concernée.
