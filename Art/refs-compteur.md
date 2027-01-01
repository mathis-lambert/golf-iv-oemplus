# Combiné d’instruments de la Golf IV

Le combiné est construit à l’ouverture par `ClusterUnit.swift`, en millimètres, et remplace les mailles `Cabin_Cluster_*` de `Golf.usdz`. Les faces sont tracées par `ClusterPrint.swift`, les pictogrammes par `ClusterSymbols.swift`. Tous sont redessinés à la main, aucune image des sources n’est reprise dans l’app.

## Sources

| Repère | Source | Ce qu’elle montre |
|---|---|---|
| A | [Manuel d’atelier, symboles des témoins, figure N90-10015](https://workshop-manuals.com/volkswagen/golf-mk4/vehicle_electrics/electrical_system/instruments_gci/dash_panel_insert/warning_lamp_symbols_in_dash_panel_insert/) | 22 témoins numérotés, demi-écran |
| B | [Manuel d’utilisation, témoins de contrôle](https://www.vwmanual.ru/en/golf/4/main/manual/kontrolnye-lampy) | Première génération, 18 témoins, sans écran |
| C | [Schéma des témoins, 22 positions](https://diagnostic-world.com/pages/vw_golf_mk4_car_warning_lights_217167.cfm) | Même disposition que A, avec préchauffage |
| D | [Manuel d’atelier, description générale, figure N90-0173](https://workshop-manuals.com/volkswagen/golf-mk4/vehicle_electrics/electrical_system/instruments_gci/dash_panel_insert/general_description/) | Grand écran, versions Lowline, Midline, Highline |

La photo du combiné diesel du propriétaire donne les cadrans, les afficheurs, la grille des chiffres et la fenêtre centrale. Elle reste privée.

## Emplacements retenus

| Zone | Témoins, dans le sens des aiguilles d’une montre depuis le bas à gauche | Sources |
|---|---|---|
| Compte-tours | airbag, clignotants de remorque, régulateur, antibrouillard arrière, préchauffage, antidémarrage | A, C |
| Compteur de vitesse | gestion moteur, antidérapage, ABS, frein, charge, ceinture | A, C |
| Fenêtre, haut | température, plaquettes, carburant | A, C |
| Fenêtre, bas | pression d’huile, ouvrant, lave-glace | A, C |
| Plaque | clignotants de part et d’autre des petites jauges, feux de route au centre | A, B, C, photo |

## Trois versions

- `plain` : six témoins dans la fenêtre, moitié basse noire (B, photo).
- `small` : les mêmes témoins au-dessus d’un demi-écran (A).
- `large` : l’écran occupe la fenêtre et les six témoins deviennent des messages (D). La figure D montre l’écran sans témoin autour. Le texte et la mise en page des messages sont une interprétation.

## Incertitudes

- Antidémarrage : à droite du compte-tours sur A et B, en haut du compteur de vitesse sur C. La position de A est retenue.
- Ouvrant : hayon seul sur A, porte ou hayon sur C. Le pictogramme de C est retenu, car l’app ouvre les portes.
- EPC (essence) et pied sur le frein (boîte automatique) existent sur A et C. Ils sont omis sur ce diesel à boîte manuelle.
- Feux de position et frein à main séparés n’apparaissent que sur B. Ils sont omis.
- Couleurs : A, B et C sont en noir ou en une teinte. Rouge, jaune, vert et bleu suivent l’usage ISO 2575 et restent à confirmer sur la voiture.
- Nombre de tours : gradué jusqu’à 6 000 tr/min par défaut. Celui de la photo s’arrête vers 5 500. Voir `ClusterPrint.topRevs`.
- Kilométrage et température extérieure sont des valeurs d’exemple.
