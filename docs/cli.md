# golfiv, la ligne de commande

`golfiv` donne à un terminal, à Claude Code ou à un autre agent l’accès aux fonctions de l’app. Elle est livrée dans l’app et parle à celle qui est ouverte. Si l’app est fermée, elle l’ouvre en arrière-plan.

## Installer

Rien à faire : à chaque lancement, l’app place un lien `~/.local/bin/golfiv` vers la commande qu’elle contient. Le lien suit l’app quand elle change de place. Un fichier qui ne vient pas de Golf IV n’est jamais remplacé. Si le terminal ne trouve pas la commande, ajoute ce dossier au chemin de ton shell :

```sh
export PATH="$HOME/.local/bin:$PATH"
```

**Réglages → Agents et terminal** montre l’état de l’installation, donne une consigne à copier pour ton agent, liste les dernières commandes reçues et permet de tout interdire.

## Pour un agent

Une phrase suffit : « Pilote mon app Golf IV avec la commande golfiv. Lis d’abord `golfiv guide`, puis `golfiv status` ». Le guide contient les règles de lecture, les codes de sortie, les limites et des parcours tout faits. `golfiv commands` donne le catalogue en JSON, avec le type de chaque paramètre.

- Réponse en JSON, sur une ligne hors d’un terminal, indentée dedans. Les champs vides sont absents.
- Erreurs sur la sortie d’erreur, avec un code, un message et la marche à suivre. Le code de sortie dit la famille.
- Identifiants de huit caractères, dates AAAA-MM-JJ, montants exacts.
- Paramètres en options ou en JSON : `echo '{"title":"L’aiguille vibre"}' | golfiv repair add --json -`.

## Ce qui protège la voiture

- L’app fait le travail avec ses propres règles : copie avant effacement, calculateur reconnu par le propriétaire, une seule lecture à la fois. La commande n’écrit aucun fichier de données elle-même.
- Effacer des défauts ou faire marcher une sortie sur la vraie voiture affiche une question dans l’app. Sans réponse en deux minutes, c’est non. Si l’agent s’en va, la question disparaît.
- Codage, adaptation, réglages de base, codes d’accès et cartographie ne sont pas proposés. Les airbags ne sont jamais contactés.
- Une sortie laissée en marche s’arrête au bout d’une minute, dans l’app comme par la commande.
- La liaison est un fichier `golfiv.sock` du dossier de données, réservé à l’utilisateur du Mac. Aucun port réseau n’est ouvert.
- Un agent ne change pas de page pendant que tu remplis un formulaire.

## Commandes

Types : `read` lit, `view` change l’écran, `record` écrit dans les dossiers, `listen` interroge la voiture, `act` agit dessus après accord.

### App

| Commande | Type | Rôle |
|---|---|---|
| `status` | read | Vue d’ensemble : voiture, connecteur, page, défauts, réparations et pièces en cours. À lancer en premier. |
| `open <page> [<id>]` | view | Ouvre une page dans l’app. |
| `log` | read | Dernières commandes reçues par l’app, avec leur résultat. |

### Voiture 3D

| Commande | Type | Rôle |
|---|---|---|
| `view [--camera hero\|rear\|profile\|nose\|wheel\|above\|driver\|gauges\|dashboard\|console] [--night on\|off] [--ignition on\|off]` | view | Règle la caméra et la lumière de la 3D. |
| `control <name> <state>` | view | Actionne la voiture 3D, jamais la vraie. |
| `photo <file> [--force]` | view | Enregistre une image PNG de la voiture 3D. |

### Voitures

| Commande | Type | Rôle |
|---|---|---|
| `car show` | read | Fiche de la voiture ouverte : moteur, année, teinte, kilométrage. |
| `car list` | read | Voitures connues de l’app. |
| `car select <id>` | view | Ouvre une autre voiture. |
| `car set [--name texte] [--engine texte] [--paint texte]` | record | Corrige la fiche de la voiture ouverte. |

### Connecteur

| Commande | Type | Rôle |
|---|---|---|
| `connector list` | read | Connecteurs déjà utilisés, et celui en service. |
| `connector use <id>` | listen | Choisit un connecteur déjà connu, la voiture de démo ou aucun. |
| `connector test` | listen | Demande son nom au connecteur, sans réveiller la voiture. |

### Diagnostic

| Commande | Type | Rôle |
|---|---|---|
| `scan [--all]` | listen | Lit l’identité et les défauts des calculateurs à la suite. Câble KKL. 1 à 2 minutes. |
| `checkup` | listen | Contrôle générique du moteur : défauts, valeurs figées, tests antipollution. Tous les connecteurs. |
| `checkup clear` | act | Efface les défauts moteur génériques. Un rapport est gardé avant. |
| `report list [--limit entier]` | read | Lectures passées, la plus récente d’abord. |
| `report show <id>` | read | Contenu d’une lecture. |
| `code <code>` | read | Explique un code défaut : sens, causes, contrôles. |
| `state` | read | Ce qui ne va pas aujourd’hui : défauts lus et problèmes déclarés, du plus grave au moins grave. |
| `health` | read | Évolution des valeurs lues : batterie, alternateur, turbo, air. |
| `unit list` | read | Calculateurs, leur adresse et ce que l’app sait d’eux. |
| `unit show <unit>` | listen | Ouvre un calculateur : identité, codage, fonctions. |
| `unit faults <unit>` | listen | Lit la mémoire de défauts d’un calculateur. |
| `unit clear <unit>` | act | Efface les défauts d’un calculateur. Un rapport est gardé avant. |
| `unit measure <unit> <group>… [--samples entier]` | listen | Lit un ou plusieurs groupes de mesures. |
| `output list <unit>` | read | Sorties déjà vues sur un calculateur, dans son ordre. |
| `output run <unit> [<code>]` | act | Fait marcher une sortie : verrouillage, relais, aiguille. Passe par celles qui la précèdent. |
| `output stop` | listen | Arrête le test en cours. |

### Réparations

| Commande | Type | Rôle |
|---|---|---|
| `zone search [<text>…]` | read | Endroits de la voiture, retrouvés par le nom d’une pièce. |
| `repair list [--all]` | read | Réparations ouvertes. |
| `repair show <id>` | read | Une réparation, avec ses pièces, étapes et lectures. |
| `repair add --title texte [--kind damage\|trouble\|upgrade] [--zone texte] [--urgency watch\|soon\|stop] [--notes texte] [--planned AAAA-MM-JJ]` | record | Déclare un problème ou une idée. |
| `repair follow <unit> <code>` | record | Suit un défaut lu comme une réparation, avec ses contrôles comme étapes. |
| `repair edit <id> [--title texte] [--kind damage\|trouble\|upgrade] [--zone texte] [--urgency watch\|soon\|stop] [--notes texte] [--planned AAAA-MM-JJ]` | record | Corrige une réparation. Une valeur vide efface. |
| `repair step <id> <text> [--done on\|off]` | record | Ajoute une étape, ou change l’état d’une étape existante. |
| `repair finish <id> [--date AAAA-MM-JJ] [--km entier] [--workshop texte] [--labour 12.50] [--note texte] [--fitted texte…]` | record | Marque comme faite et l’inscrit au carnet. |
| `repair reopen <id>` | record | Annule « faite », ou reprend une réparation dont le défaut est revenu. |
| `repair remove <id>` | record | Supprime une réparation. Ses pièces achetées vont en réserve. |

### Pièces et commandes

| Commande | Type | Rôle |
|---|---|---|
| `part list [--stage to-order\|ordered\|received\|fitted] [--repair texte]` | read | Pièces. |
| `part add --name texte [--reference texte] [--link texte] [--price 12.50] [--quantity entier] [--repair texte] [--stage to-order\|ordered\|received] [--order texte] [--supplier texte] [--number texte] [--date AAAA-MM-JJ] [--expected AAAA-MM-JJ] [--shipping 12.50] [--tracking texte]` | record | Ajoute une pièce, déjà commandée ou non. |
| `part edit <id> [--name texte] [--reference texte] [--link texte] [--price 12.50] [--quantity entier] [--repair texte] [--stage to-order\|ordered\|received] [--order texte] [--supplier texte] [--number texte] [--date AAAA-MM-JJ] [--expected AAAA-MM-JJ] [--shipping 12.50] [--tracking texte]` | record | Corrige une pièce ou change son état. Une valeur vide efface. |
| `part remove <id>` | record | Supprime une pièce. |
| `order list [--all]` | read | Commandes, leurs pièces et leur suivi. |
| `order add --part texte… [--supplier texte] [--number texte] [--date AAAA-MM-JJ] [--expected AAAA-MM-JJ] [--shipping 12.50] [--tracking texte]` | record | Réunit des pièces à commander dans une commande. |
| `order edit <id> [--supplier texte] [--number texte] [--date AAAA-MM-JJ] [--expected AAAA-MM-JJ] [--shipping 12.50] [--tracking texte]` | record | Corrige une commande. Une valeur vide efface. |
| `order receive <id>` | record | Tout est arrivé. |
| `order cancel <id>` | record | Supprime la commande, ses pièces redeviennent à commander. |

### Entretien et papiers

| Commande | Type | Rôle |
|---|---|---|
| `service list [--limit entier]` | read | Carnet d’entretien, le plus récent d’abord. |
| `service due` | read | Échéances à venir. |
| `service add --title texte [--kind engine\|brakes\|tyres\|electric\|inspection\|body\|other] [--date AAAA-MM-JJ] [--km entier] [--cost 12.50] [--workshop texte] [--notes texte] [--next-date AAAA-MM-JJ] [--next-km entier]` | record | Inscrit une intervention au carnet. |
| `service meter <km> [--date AAAA-MM-JJ]` | record | Relève le compteur. |
| `trip list [--limit entier]` | read | Trajets enregistrés. |
| `trip show <id>` | read | Résumé d’un trajet : durée, extrêmes, repères. |
| `dossier <file> [--costs] [--notes] [--serial] [--force]` | view | Compose le PDF de la voiture. |


Ce tableau vient de `golfiv commands --markdown`. Le catalogue vit dans `Sources/Agent/Catalog.swift` : l’aide, les vérifications et cette page en découlent. `Scripts/check.sh agent` essaie chaque commande contre la vraie fenêtre, sur la voiture de démo.
