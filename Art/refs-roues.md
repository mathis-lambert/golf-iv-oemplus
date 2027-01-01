# Roues et trains roulants

Les profils, perçages, sculptures et inscriptions sont de la géométrie Blender. Les catalogues fournissent les dimensions principales. Les photos servent à reconstruire les contours à l’œil. Aucun modèle ou visuel marchand n’est incorporé au fichier.

| Variante | Jante | Pneu de départ | Variante visuelle | Repères |
|---|---|---|---|---|
| Avus II · `Star` | 6 J × 15 ET38 | 195/65 R15 | 205/60 R15 | [1J0 601 025 Q](https://www.original-felgen.com/1j0601025qz31.html) · [branches fendues](https://everyalloywheel.com/media/catalog/product/cache/95c6a93f714c88c97cd17783245cf6bf/6/6/6636_003.jpg) |
| Montréal II · `Six` | 6,5 J × 16 ET42 | 205/55 R16 | 215/55 R16 | [1J0 601 025 AN](https://www.deutsche-parts.co.uk/single-golf-mk4-16-montreal-ii-alloy-wheel-1j0601025an-2zq-new-genuine-vw-alloy.html) · [cinq paires de branches](https://i.ebayimg.com/images/g/fMsAAOSwqedhHWMK/s-l1200.jpg) |
| VZ · `Mesh` | 7,5 J × 17 ET38 | 225/45 R17 | 215/45 R17 | [cotes BBS VZ023](https://cdn.bbs.com/gutachten/vz/vz023_vw.pdf#page=1) · [forme de la famille VZ](https://sharetribe.imgix.net/659bc558-7516-4220-afac-d735d1b0f1e7/659c04c8-3b5a-4033-b90b-be718706993d?auto=format&crop=edges&fit=crop&h=630&s=ba23fcb9057799cf357b42b2c8bce53e&w=1200) |
| Aristo · `Aristo` | 7,5 J × 18 ET38 | 225/40 R18 | 215/40 R18 | [VW Classic Parts 1J0 601 025 BA](https://www.volkswagen-classic-parts.com/catalog/de_de/part/1J0601025BA88Z) · [quinze branches](https://i.ebayimg.com/images/g/MTIAAOSwVJVjDSdC/s-l1200.jpg) |

La face VZ conserve un médaillon VW de personnalisation. Le nom interne `Six` reste compatible avec les anciens profils. Les flancs et les talons sont spécifiques à chaque combinaison. Le dessin été est une interprétation de [quatre canaux et trois nervures](https://cdn.fdrive.kz/content/media/photos/tyremodels/2205/qqmccw_michelin_primacy_4.png), avec une déformation statique vers le sol et un axe à 311 mm. Les inscriptions expriment la taille sélectionnée.

## Freinage et suspension

Le catalogue [Brembo pour Golf 1J1 TDI 85 kW](https://www.bremboparts.com/europe/en/catalogue/vw-golf-iv-1j1-1-9-tdi/000013100-1) recense plusieurs assemblages. La simulation retient le disque ventilé de 280 × 22 mm à l’avant (hauteur 37 mm) et le disque plein de 230 × 9 mm à l’arrière (hauteur 40 mm). La forme des étriers reprend le [pont FS III](https://i.ebayimg.com/images/g/FogAAOSwJOFnA-yM/s-l1200.jpg), ses [deux griffes](https://i.ebayimg.com/images/g/cIEAAOSwFjZnA-yF/s-l1200.jpg) et le [corps Lucas arrière](https://media.jpgroup.dk/pictures/webfull/1162004870.jpg). Les pistons illustrent les diamètres 54 et 38 mm.

Le [programme VW 200, p. 43 et suivantes](https://www.vaglinks.com/Docs/SSP/VWUSA.COM_SSP_200_GolfIV.pdf#page=43) illustre la jambe MacPherson avant et la dissociation ressort-amortisseur arrière de la traction. Le modèle s’arrête aux bras vers la caisse. Les silentblocs de caisse, la traverse complète, les durites, le câble de frein à main et la cinématique sous charge restent hors modèle.

Ces choix ne certifient aucune compatibilité, aucun dégagement en braquage ou en compression, ni une homologation. Les codes PR de la voiture et les références réellement montées restent à relever. La course des vis et les rayons de raccord des jantes sont illustratifs.

## Contrat Blender et SceneKit

Les positions suivent les [voies VW de référence](https://www.volkswagen.se/idhub/content/dam/onehub_pkw/importers/se/hjalp-och-support/broschyrer/golf/tidigare-golf/2000-2010/000.golf_fakta_1999.download.pdf#page=5), 1 513 et 1 494 mm, avec empattement de 2 511 mm. Les pièces utilisent les suffixes de coin FL, FR, RL, RR. Le X local pointe vers l’extérieur des deux côtés.

- Le disque, l’étrier et les pièces de suspension restent centrés sur le train. La cale de référence de 10 mm commence au plan d’appui du disque. Elle reste masquée sans cale.
- Le déport nominal est déjà intégré. Le décalage additionnel de la roue vaut `ET nominal − ET demandé + cale` en mm. Les pivots `Mount` et `Shank` sont à 58 mm du plan médian de roue. Les étirements axiaux valent respectivement `(58 − ET demandé) / (58 − ET nominal)` et `(77 − ET demandé + cale) / (77 − ET nominal)`.
- Une seule variante de roue et une seule famille `Tyre` ou `TyreAlt` apparaissent à la fois. Les quatre coins partagent les mêmes données de maillage par variante.
- Depuis la racine, `blender -b --factory-startup --python-exit-code 1 -P Art/validate_wheels.py` contrôle les volumes fermés, le contact avec le sol, le déport aux bornes, le contact cale-moyeu, les cotes des disques et les dégagements au déport nominal. Les contrôles d’auto-intersections excluent les sous-ensembles mécaniques dont plusieurs volumes sont volontairement emboîtés.
