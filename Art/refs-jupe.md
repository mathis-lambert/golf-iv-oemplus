# Bouclier arrière de Golf IV à hayon

## Repères visuels

- Les deux vues filaires Hum3D « Volkswagen #025 » fournies par le propriétaire servent de repère pour les proportions, le retour devant le passage de roue et la continuité des lignes de surface.
- La [photo de la pièce argentée 1J6 807 421 déposée chez BT Cars](https://bt-cars.pl/233223-large_default/vw-golf-4-iv-zderzak-tylny-1j6807421-tyl-kolor-srebrny-1j6-807-421-1j-1997-2003.jpg) montre les coins de la niche de plaque et la lèvre peinte sous cette niche.
- La [vue arrière de la Golf rouge LY3D](https://i.ebayimg.com/images/g/w1EAAeSwhf5peq26/s-l1200.jpg) permet de comparer la hauteur de la jupe noire avec la partie peinte et de vérifier l'alignement sous le hayon.
- La [pièce rouge 1J6 807 417 chez Eteile](https://www.eteile.pl/%21data/shop/b_shop_3663.jpg) montre le galbe inférieur et le raccord entre la jupe noire et le bouclier.

## Construction et limites

`rear.py` conserve le bouclier complet du modèle donneur pour la variante Sport. La version standard reprend sa partie haute coupée et ajustée sous la baguette. Les sections du donneur ont été relevées par lancer de rayons pour caler les extrémités. Les deux peaux inférieures et leurs quatre retours sont reconstruits en quadrilatères, avec des sections interpolées et un décroché continu autour de la plaque.

Les coordonnées sont en millimètres dans le repère local avant la transformation de carrosserie de `components.py`. La hauteur de la jupe est estimée à 80 mm dans ce repère. Le recouvrement sous la baguette évite un jour entre surfaces indépendantes. Les six panneaux reconstruits restent ouverts côté intérieur.

Les photographies servent uniquement de références. Les sections sont estimées, sans relevé de pièce ni plan coté Volkswagen. Les clips, renforts intérieurs, éclairages de plaque et encoches propres à certaines variantes restent à relever. La forme extérieure ne permet pas de confirmer une référence de pièce ou une compatibilité de montage.

## Contrôle dans la scène

Les panneaux reconstruits comptent 8 930 quadrilatères, dont 5 824 pour la peau peinte et 2 730 pour la jupe. Leurs normales sont orientées vers l'extérieur sur les faces visibles et vers le pneu dans les retours. Les rendus Cycles de contrôle couvrent l'arrière, les deux trois-quarts et le profil.

Au repos, le bord avant échantillonné tous les millimètres de hauteur conserve environ 12 mm au minimum avec le cercle de rayon 317,25 mm du pneu 195/65 R15 modélisé. Cette mesure dans la scène ne tient compte ni du débattement de suspension ni de la déformation réelle du pneumatique.
