# Golf IV 1J · Contrôle des ouvrants

[Profil gauche](../docs/visuels/Profil.jpg) · [Profil droit](../docs/visuels/ProfilDroit.jpg) · [Vue en perspective](../docs/visuels/Vitres.jpg) · [Lunette et hayon](../docs/visuels/Hayon.jpg)

Les deux profils sont des projections orthographiques de la géométrie assemblée. Le dessin coté de la [fiche Golf 1999, page 5](https://www.volkswagen.se/idhub/content/dam/onehub_pkw/importers/se/hjalp-och-support/broschyrer/golf/tidigare-golf/2000-2010/000.golf_fakta_1999.download.pdf#page=5) guide le rapport des longueurs et les pentes. Les photos du dossier du véhicule montrent notamment le retour du hayon, le pied d’antenne et les essuie-glaces. Les valeurs d’atelier décrivent cette maquette. La vérification dimensionnelle du véhicule nécessiterait un relevé physique.

## Contrôle du cinq portes

- Dans `side_glass.py`, les bas de glace suivent la droite `sill`. Les deux guides verticaux, la coupe centrale et la séparation de la custode utilisent la même pente dans le plan de profil entre les arrondis. La surface reste galbée dans l’axe transversal. Les deux glaces de chaque porte arrière sont des maillages distincts.
- Dans `rear_doors.py`, le contour de fermeture traverse le panneau subdivisé. Le bord est replié vers l’intérieur de chaque côté de la coupe. Les deux peaux de porte détachées portent les noms `Five_DoorRear_L` et `Five_DoorRear_R`. La serrure, l’habillage et les vitrages gardent leurs propres objets. La séparation dans la vue éclatée est illustrative. Les vitres ne descendent pas encore dans les portes.
- Le contrôle `validate_scene.py` rouvre le modèle sauvegardé, vérifie que chaque peau tient en une pièce et calcule les deux limites de la porte à chaque millimètre de hauteur. Il compare ces limites aux sommets des vitres, de la coulisse et du joint, y compris les retours invisibles. Il vérifie aussi le parallélisme sur les portions rectilignes. Ce contrôle en projection ne mesure ni les jeux en profondeur ni l’étanchéité.
- La carrosserie trois portes conserve une custode fixe et reçoit des [garnitures spécifiques](refs-portes.md), avec deux basculeurs de vitre côté conducteur. Les découpes, les renforts intérieurs et les ferrures ne constituent pas un modèle de fabrication.

## Références de pièces

| Pièce | Repère et interprétation |
| --- | --- |
| Encadrement | [Joint de vitre avant droite 1J4 837 432 A](https://www.deutsche-parts.co.uk/front-right-door-window-seal-vw-golf-mk4-bora-1j4837432a-new-genuine-vw-part.html) et [joint de porte 1J0 837 671 A](https://www.volkswagen-classic-parts.com/catalog/en_uk/part/1J0837671A?c=61957&ct=2&epis=203%2C266%2C405&f=golf&g=golf-mk4&sc=61978). Le profil de la lèvre, le feutre et la profondeur sont estimés. |
| Rétroviseurs | L’étude retient la [variante droite courte](https://www.kiauto.fr/retroviseur-volkswagen-golf-iv-1997-2004-mecanique-petit-droit-54025550590904) demandée pour cette voiture. [VW Classic Parts](https://www.volkswagen-classic-parts.com/catalog/en_de/part/1J1857522K) référence aussi un grand miroir droit. |
| Hayon | [Lunette chauffante 1J6 845 051 H](https://www.oemvwshop.com/1j6845051h-heated-rear-window-p582248/?cid=65231). Le verre, la sérigraphie, le joint, les pistes de dégivrage et le troisième feu sont distincts. Les dimensions d’emballage du fournisseur ne donnent pas un gabarit de découpe. |
| Emblèmes | Les lettres et les anneaux sont modélisés en relief sur le hayon, la calandre, les trois variantes de volant et les seize centres de roue. |

### Pied de montant

[Jonction des portes](../docs/visuels/Montant.jpg). Sur les deux faces de la cinq portes, `window_returns.fair_shoulder` reconstruit le galbe sous le joint à partir des sections relevées sur la tôle adjacente. Le raccord des normales suit les tangentes de cette même surface. La correction conserve les limites en élévation et les replis internes. Le contrôle orthographique est complété par cette vue rasante, où les reflets mettaient auparavant en évidence un pincement.
