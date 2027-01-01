# Golf IV 1J · Portières, vitrages et habillages

La variante de travail est une conduite à gauche, avec rétroviseurs électriques et inserts façon ronce. Les proportions viennent de la photo d’habitacle fournie et de pièces de plusieurs variantes. Aucune photo tierce n’est utilisée comme texture.

## Trois et cinq portes

- La cinq portes a quatre panneaux mobiles et une platine conducteur à quatre basculeurs. La trois portes reçoit des portes allongées, deux basculeurs et un habillage fixe sous chaque custode. Ce dernier conserve son accoudoir et son haut-parleur, sans serrure ni commande de vitre.
- Dans `doorcards.py` et `door_hardware.py`, les accoudoirs et garnitures suivent le bord du tableau de bord, les passages de roue et la pente des bas de caisse. Les grilles sont ajourées. Les poignées intérieures tournent autour de Z local et les basculeurs de vitre autour de X local. Les pions `LockPin` se déplacent selon Z indépendamment des embases `LockCollar`.
- `exterior_handles.py` construit les pieds, la poignée, le cache et le barillet conducteur. `grip_well.py` ajuste une surface quadratique à la tôle environnante et y raccorde la cuvette par des anneaux de profil et une triangulation contrainte. Les six cuvettes font partie de la tôle des ouvrants.
- La coupe de la porte arrière et le retour de vitre sont traités dans `rear_doors.py` et `window_returns.py`. Le rail de toit avant de la cinq portes reste solidaire de la coque. La lèvre, le fond de feuillure et le verre suivent la porte. La custode de la trois portes reste sur la caisse. Voir [contrôle des vitrages](refs-carrosserie.md).
- `door_jambs.py` ajoute les retours des ouvrants, les joints, les seuils, le pied central, les gâches et les charnières. Les objets `*_Jamb*` sont fixes. Les objets `*_Door*` suivent les axes de `articulation.py` et `DoorRig.swift`. Chaque charnière a deux oreilles fixes, un axe et une bague mobile. L’axe de rotation vertical passe par X = ±790 mm et Y = −675 mm à l’avant ou +405 mm à l’arrière. La gauche est en X positif. Les centres des charnières se trouvent à Z = 509 et 747 mm. Ces valeurs décrivent la maquette.

## Contrôles sur une scène assemblée

Après la reconstruction de la scène, depuis la racine du dépôt, sur un fichier contenant les deux carrosseries et les groupes articulés au repos, exécuter la commande suivante.

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -t 3 -P Art/validate_doors.py -- Art/Atelier.blend
```

Le contrôle lit les maillages du fichier et applique des matrices en mémoire sans enregistrer la scène. Il vérifie les attaches au pivot, la concentricité des bagues et axes, les bords des cuvettes et le nombre de basculeurs. La détection d’intersections compare les garnitures mobiles aux encadrements, à la planche, aux sièges et au plancher. Elle compare aussi la tôle mobile aux ferrures, aux habillages des montants et au panneau voisin fermé. Les deux côtés des deux carrosseries totalisent 82 positions, soit 14 par porte avant de 0 à 63° et 13 par porte arrière de 0 à 58°.

Les mesures échantillonnées ne garantissent pas la course mécanique continue. Le retour inférieur de tôle avant croise localement le bas de caisse d’origine vers Z = 278–281 mm. Les plis du pavillon de la trois portes se recouvrent près de la fermeture. Les gâches et les soufflets se chevauchent sur les derniers degrés. Les soufflets ne se déforment pas et les pênes ne simulent pas la fermeture. Les clips, tringles, câbles et mécanismes de lève-vitre cachés ne sont pas reproduits. Ces références ne prouvent ni la finition de la voiture ni la compatibilité des pièces. Un relevé physique reste nécessaire pour vérifier les cotes, les teintes et les jeux.

## Références de pièces

| Pièce | Repère et lecture |
| --- | --- |
| Garniture avant | [Panneau avant gauche 4/5 portes](https://www.ebay.de/itm/266453793270) et [commande de rétroviseurs 1J1 959 565 B 01C](https://www.volkswagen-classic-parts.com/catalog/en_uk/part/1J1959565B%2001C). Forme des poignées, placage et sélecteur conducteur. |
| Garniture arrière | [1J6 867 210](https://shop.euroimpex.lt/en/p/1j6867210-volkswagen-golf-1999-door-panel-rear-right-P8117748) et [1J4 868 116 / 1J6 867 212 AD](https://recoautos.com/piezas-vehiculos/497388-guarnecido_puerta_trasera_derecha_1j4868116_1j6867212ad_5_puertas_volkswagen_golf_iv_berlina_1j1_1_6.html). Rétrécissement au passage de roue, insert textile, accoudoir raccourci et découpe de haut-parleur. |
| Lève-vitres | Platines [1J4 959 857 D](https://www.shopdap.com/products/1j4-959-857-d) et [1J3 959 857 B](https://www.vwpartsgiant.com/genuine/volkswagen~window-switch~1j3959857b). Le marquage de chaque basculeur lui est lié. |
| Poignées extérieures | [Vue de la poignée et de la tôle LA7W](https://allegro.pl/oferta/klamka-zewnetrzna-prawa-lewa-vw-golf-iv-kolor-la7w-12705644013), [3B0 837 207 G GRU](https://www.europaparts.com/door-handle-3b0837207ggru.html) et [3B0 837 207 F 3FZ](https://www.partshaus.co.uk/products/vw-golf-mk4-audi-seat-exterior-door-handle-front-l-r-3b0837207f-3fz). Proportions de la cuvette, forme de la poignée et des appuis. |
| Ferrures | [Photos de démontage](https://vwts.ru/forum/topic/115192/) et [charnière 3B0 837 033 K](https://www.ebay.co.uk/itm/226579059919). Implantation relative des axes et ferrures. |
| Coulisses et joints | [Coulisse 1J6 839 431 C B41](https://www.mecatechnic.com/de-DE/1j6-839-431-c-b41%3A-channel-fensterfuhrung_C275221.htm) et [photos de lèche-vitre](https://www.golfiv.fr/problemes-exterieur-f83/redresser-leche-vitre-t62796.html). Section de la lèvre et position des guides. |
