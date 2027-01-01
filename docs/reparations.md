# État, réparations, commandes et santé

## État de la voiture

**Réparations → État de la voiture** réunit deux sources : ce que tu déclares et ce que les calculateurs ont en mémoire. Chaque ligne est posée sur la voiture 3D et classée en trois gravités : ne pas rouler, à réparer, à surveiller.

- Un défaut lu devient une ligne. **Suivre** en fait une réparation, avec ses contrôles comme étapes.
- La liste change à chaque lecture. Un défaut absent d’une lecture complète du même calculateur quitte la liste.
- Un contrôle OBD générique ne connaît que les codes antipollution. Il ne fait pas disparaître les autres.
- Les lectures de la voiture de démo ne se mélangent jamais à celles de la vraie.

## Une réparation

| Stade | Ce qui l’amène |
|---|---|
| À planifier | Pièce cassée, symptôme, défaut lu ou amélioration |
| Pièces à commander, en route, prête à faire | Déduit des articles liés |
| Planifiée | Une date est posée |
| Faite, à vérifier | Marquée faite, mais aucune lecture n’a encore confirmé que le défaut est parti. Un ancien défaut reste en mémoire tant qu’il n’est pas effacé |
| Terminée | Faite, et le défaut n’apparaît plus dans une lecture postérieure |
| Revenu | Le défaut réapparaît dans une mémoire effacée ou lue vide depuis la réparation |

**Marquer comme faite** demande la date, le kilométrage, les pièces montées et la main-d’œuvre. La ligne correspondante est écrite dans le carnet d’entretien. Rouvrir la réparation retire cette ligne.

**Avant et après** met côte à côte la dernière lecture qui précède la réparation et la première qui la suit : nombre de défauts, tensions, écart de turbo, masse d’air.

## Pièces et commandes

Tout se passe sur une seule page, **Réparations → Pièces et commandes** : à commander, en route, en réserve, reçu. La même fiche s’ouvre depuis cette page, une réparation ou une commande.

- Une pièce porte un nom, une référence, le lien de l’article, un prix et une quantité. Son état se choisit dans la fiche : à commander, commandée ou reçue. Pour une pièce déjà commandée, la fiche demande aussitôt la commande, existante ou nouvelle.
- Une commande réunit plusieurs pièces, avec fournisseur, numéro, date prévue, port et suivi. Un lien de suivi s’ouvre dans le navigateur, comme les numéros UPS et Colissimo reconnus. Les autres se copient.
- Annuler une commande rend ses pièces à la liste, sauf celles déjà reçues. Une commande vidée de ses pièces disparaît.

## Santé

**Réparations → Santé** ne trace que des valeurs réellement lues, avec leur date et leur source :

| Suivi | Source | Plage |
|---|---|---|
| Batterie, contact mis | Contrôle du moteur | Aucune : le contact et le préchauffage faussent la valeur de repos |
| Charge de l’alternateur | Contrôle du moteur, moteur tournant | 13,3 à 14,8 V |
| Liquide de refroidissement | Trajets de plus de dix minutes, au-dessus de 30 km/h | 80 à 105 °C |
| Écart de turbo, masse d’air, équilibre des cylindres, retrait d’avance, ratés, mélange | Mesures gardées dans Analyse | Celle du manuel de l’unité, sinon aucune |

Il n’y a pas de note globale : elle inventerait une précision que ces mesures n’ont pas. Sous trois relevés, aucune tendance n’est annoncée. Les traits verticaux marquent les réparations.

## Dossier PDF

**Entretien → Dossier de la voiture** (⌘P) compose un PDF A4 sur ce Mac. Coûts, notes et numéro de série restent masqués tant qu’ils ne sont pas demandés. Un dossier tiré de la voiture de démo le dit en rouge sur chaque page.
