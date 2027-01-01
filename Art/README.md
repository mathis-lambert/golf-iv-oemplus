# Golf IV · atelier de modélisation

Trois scènes autonomes s’ouvrent dans Blender 5.2.2. Les textures et les environnements sont intégrés aux fichiers. Les photographies de la voiture et les références commerciales restent à part.

| Scène | Utilisation |
| --- | --- |
| [Habitacle](Habitacle.blend) | Caméra Conduite et huit vues de détail. Les dossiers avant sont masqués pour la caméra. Dans la collection Golf IV · 1J, les ensembles Radio, Manual et SwitchBlank sont visibles. Pour l’autre variante, les masquer et afficher Gamma, Climatronic et SeatHeat, à la fois dans la vue et au rendu. Choisir une caméra ne change pas la configuration. |
| [Atelier](Atelier.blend) | Étude cinq portes en éclairage d’atelier. Les éléments interchangeables masqués restent dans les collections. |
| [Contrôle trois portes](Controle-3p.blend) | Maillage de la carrosserie. Les modificateurs Fil de fer suivent les arêtes évaluées, après subdivision des panneaux. Certains composants très denses restent en matière pleine. Les vues Hum3D reçues servent de repères visuels. |

## Du modèle à l’application

`Art/Golf.usdz` est l’export de Blender. L’application n’embarque pas ce fichier mais `Golf.scn`, préparé par un script qui triangule les faces, calcule les normales manquantes et regroupe les données pour un chargement rapide.

```sh
swift -O Art/bake.swift Art/Golf.usdz Sources/GolfApp/Resources/Golf.scn
```

Les noms des maillages comptent : l’application s’en sert pour les charnières, les circuits d’éclairage, la vue éclatée et les clics. Après un export, relancer `swift test`, `Scripts/check.sh look` et `Scripts/check.sh journey hands`.

Le modèle temps réel reprend ces géométries avec des matériaux propres à SceneKit. Reflets, grain et éclairage diffèrent des rendus Cycles. Dans l’app, **Garage → Vue éclatée** écarte les pièces, **Garage → Feux et portes** actionne les ouvrants et l’éclairage. Ces vues ne donnent aucune procédure de dépose.

Le décor se refait entièrement avec un script, en une trentaine de minutes sur un M1 Pro :

```sh
Art/garage.sh                      # tout
Art/garage.sh model bake compose   # après un changement de mobilier
Art/garage.sh bake 32 compose      # essai rapide de lumière, 32 échantillons
```

| Fichier | Rôle |
| --- | --- |
| `garage_lines.py`, `garage_prints.swift` | Tracés de la voiture tirés de `Golf.usdz`, puis planche des imprimés : plan, affiches, plaques, étiquettes |
| `garage_mesh.py`, `garage_set.py` | Formes de base, puis pièce et mobilier. Les roues et le siège sont ceux de la voiture |
| `garage.py` | Matières, lumière de jour et de nuit, cuisson dans Cycles, reflets vus par la peinture |
| `garage_scene.swift` | Géométrie du décor, `Garage.scn` |
| `garage_textures.swift` | Images compressées en BC7 pour la puce graphique, avec leurs réductions |

Le mobilier a une image fine pour ses couleurs, 2,5 mm par point, et de plus petites pour sa lumière et son lustre. Les murs et le sol n’ont que leur lumière : la brique, la chaux, le béton et les planches sont dessinés par l’application et restent nets de près. Quand un côté de la pièce s’efface devant la caméra, `GarageKeptDay` et `GarageKeptNight` disent au sol quelle ombre retirer. La scène de travail, `.build/garage/garage.blend`, s’ouvre dans Blender après l’étape `model`.

Les volants viennent de `Art/steering_wheels.py`, les grains de cuir, plastique et tissu de `Art/material_maps.py`. Le combiné est dessiné par l’application ([sources](refs-compteur.md)).

`Art/bake.swift` convertit `Golf.usdz` pour l’application. Il régularise aussi les reflets de la tôle peinte, davantage sur le hayon et le bouclier arrière, et ajoute les pare-boue arrière : ces deux retouches ne sont pas dans les scènes Blender.

## Construction

Le châssis utilise le mètre, +X côté conducteur, −Y vers l’avant et +Z vers le haut. Les sections locales de la planche sont en millimètres. Les quatre variantes de roues partagent les mêmes axes. L’empattement de construction vaut 2 511 mm, les voies avant et arrière 1 513 et 1 494 mm. Voir la [fiche Volkswagen de 1999](https://www.volkswagen.se/idhub/content/dam/onehub_pkw/importers/se/hjalp-och-support/broschyrer/golf/tidigare-golf/2000-2010/000.golf_fakta_1999.download.pdf#page=5).

Le projet adapte une partie de la coque R32 de Nick Broad et utilise le relevé de son ouverture de phare. La glace du projecteur est reconstruite comme un volume fermé. Des recouvrements persistent sur des faces internes de la caisse et aux points de fermeture. Les tests de mouvement portent sur des positions discrètes. La correspondance avec le véhicule réel, les fixations, les tolérances, la couleur et les textures n’ont pas été validées par relevé physique.

- [Portes, joints, vitrages et carrosserie](refs-carrosserie.md) · [Optiques et circuits](refs-optiques.md)
- [Planche, combiné et boîte à gants](refs-planche.md) · [Aérateurs](refs-aerateurs.md) · [Interrupteurs](refs-commandes.md) · [Volants](refs-volant.md)
- [Radio Gamma et climatisation](refs-gamma.md) · [Tunnel](refs-tunnel.md) · [Rétroviseur intérieur](refs-retro.md)
- [Rétroviseurs extérieurs](refs-retroviseurs.md) · [Antenne](refs-antenne.md) · [Roues et suspension](refs-roues.md)
- [Sièges](refs-sieges.md) · [Panneaux de porte](refs-portes.md)
- [Pare-chocs avant](refs-bouclier.md) · [Pare-chocs arrière](refs-jupe.md) · [Baguette avant, référence VW Classic Parts](https://www.volkswagen-classic-parts.com/catalog/en_de/part/1J4853515J%20B41)
- [Nuancier et finitions](../docs/nuancier.md) · [Attributions](CREDITS.md)

## Reproduction et contrôle

Exécuter les commandes depuis la racine du projet. Les options save, export, cameras et final remplacent les sorties correspondantes. Garder les retouches manuelles dans une autre scène. Pour une simple vérification, utiliser les commandes à partir de `validate_lights.py`.

```sh
blender=/Applications/Blender.app/Contents/MacOS/Blender
atelier() {
    "$blender" --background --factory-startup --disable-autoexec --python-exit-code 1 -t 6 -P "$@"
}
atelier Art/showroom.py -- integrate fit raw
atelier Art/showroom.py -- integrate final save export hero side rear wheel bumper exterior lamps mechanics
atelier Art/showroom.py -- integrate final cameras cabin detail
atelier Art/showroom.py -- integrate final driver cabin detail inspect
atelier Art/showroom.py -- integrate final wire save
# Carrosserie : lissage, jeux réguliers, allégement. À lancer une seule fois, sur les scènes d’origine
atelier Art/refine_body.py -- light usdz save
# Pour reprendre certains gros plans depuis le fichier déjà enregistré
atelier Art/render_camera.py -- Passager Aerateurs Commandes Selecteur
atelier Art/validate_lights.py
atelier Art/validate_scene.py -- preview
atelier Art/validate_doors.py -- Art/Atelier.blend
atelier Art/validate_wheels.py -- Art/Atelier.blend
atelier Art/validate_mirrors.py -- Art/Atelier.blend
atelier Art/validate_aerial.py -- Art/Atelier.blend
```

`refine_body.py save` est déjà passé sur l’Atelier et l’Habitacle, ne pas le relancer dessus. `copy` reporte leurs panneaux finis dans la scène trois portes, `tidy` retire les facettes parasites. `validate_doors.py` interdit tout contact de la tôle ; le joint noir, souple et caché derrière elle, peut frotter jusqu’à 6° d’ouverture à l’avant et 18° à l’arrière. L’allégement et le retrait des anciens volants ne sont que dans `Golf.usdz`.

Le contrôle Blender rouvre les trois fichiers sans exécuter de script intégré. Les contrôles dans l’application sont décrits dans [Vérifications](../docs/verification.md). La commande `fit raw` produit des rendus de travail sans débruitage dans le répertoire temporaire. Les vues finales utilisent le débruitage natif Cycles, sauf les deux vues filaires de carrosserie.
