# Golf IV berline · catalogue et limites du configurateur

## Identifier la voiture

La configuration initiale est une étude cinq portes en bleu Indigo. Elle ne confirme ni la carrosserie, ni le code peinture, ni la finition de la voiture photographiée. Contrôler l’étiquette d’identification dans le coffre et le carnet avant de choisir une référence. Un millésime constructeur peut différer de l’année de première immatriculation.

Dans **Garage → Peinture**, la première référence est le code peinture et la deuxième le code de commande. Les appellations françaises sont des libellés de travail. Le menu permet de rechercher un code ou un nom et de limiter la liste au nuancier britannique.

## Couleurs et matières

Le catalogue regroupe **21 teintes**. Les 14 peintures britanniques figurent dans [The Golf, millésime 2003, p. 66–67](https://xr793.com/wp-content/uploads/2022/12/2002-VW-Golf-UK.pdf#page=34). La [couverture](https://xr793.com/wp-content/uploads/2022/12/2002-VW-Golf-UK.pdf#page=1) indique une publication en juin 2002. Le filtre utilise le millésime 2003. Sur V6 4MOTION, les trois exclusions recensées concernent le beige 1W, le vert 6F et le rouge 9W.

Les six teintes supplémentaires du nuancier allemand et plusieurs correspondances de codes proviennent des tableaux par millésime de [Doppel-Wobber](https://www.doppel-wobber.de/lexicon/index.php?entry-pdf-export%2F2100-farben-vw-golf-4%2F=#page=1). Le jaune LD1B apparaît sous 9108 entre 2000 et 2002. Les attributions de dates indiquent où la référence a été trouvée et ne délimitent pas nécessairement toute sa commercialisation. Le bleu profond de la R32 complète cette sélection. Les références LA7W et LB5R se recoupent avec le [catalogue de peinture Sherwin-Williams](https://industrial.sherwin-williams.com/content/dam/pcg/sherwin-williams/automotive/emeai/nl/nl-nl/pdfs/swaf-2006_sw_import_colorbook.pdf#page=50) et le [répertoire RWC Motorsport](https://www.rwcmotorsport.com/paint.php). Pour le vert Océan, consulter aussi [PaintScratch, LC6X/8Z](https://www.paintscratch.com/colors/volkswagen/oceanic-green-pearl-lc6x8z/).

Les valeurs sRGB et les paramètres de réflexion et de rugosité sont des approximations artistiques. Les familles unie, métallisée et nacrée sont modélisées sous éclairage de studio. Une correspondance colorimétrique précise demanderait des échantillons physiques, des mesures sous plusieurs angles et un affichage calibré. L’app ne fournit aucune formule de mélange ni texture de sellerie certifiée.

## Finitions, selleries et équipements

- **Royaume-Uni**. Les [pages 68 à 71](https://xr793.com/wp-content/uploads/2022/12/2002-VW-Golf-UK.pdf#page=35) documentent les 17 codes de sellerie. Le sélecteur tient compte de la finition, dont les restrictions RF et RG sur GTI 150 bhp. Les restrictions de combinaison peinture et sellerie ne sont pas toutes modélisées. Les [pages 80 et 81](https://xr793.com/wp-content/uploads/2022/12/2002-VW-Golf-UK.pdf#page=41) alimentent la sélection partielle de série. Dans **Finition**, choisir le millésime 2003 puis une ligne UK. Déplier la sélection et confirmer son application pour remplacer uniquement l’inventaire courant. Les pièces, la peinture, la sellerie et les projets enregistrés sont conservés.
- **France**. Les fiches [Confort cinq portes](https://www.largus.fr/fiche-technique/Volkswagen/Golf/IV/2001/Berline/19%2BTDI%2B115ch%2BConfort%2B5p%2B7cv-726077.html) et [Sport cinq portes](https://www.largus.fr/fiche-technique/Volkswagen/Golf/IV/2001/Berline/19%2BTDI%2B115ch%2BSport%2B5p-726160.html) concernent le TDI 115. [Auto Plus](https://www.autoplus.fr/occasion/occasion-une-volkswagen-golf-4-essence-a-moins-de-4-000-e-1382868.html) décrit notamment Confort Plus, Sport Plus, Match, GTI et Carat sur les versions essence. Ces libellés ne constituent pas une matrice de compatibilité moteur et finition.
- **Allemagne**. Les lignes et séries spéciales s’appuient sur le [guide de Michael Neuhaus](https://www.michaelneuhaus.de/golf/golf4beratung.htm). [Volkswagen](https://www.volkswagen-newsroom.com/en/golf-4-19972003-19476) situe le lancement de la R32 en 2002.

Pour préserver les modifications après livraison, les écarts au catalogue sont signalés sans bloquer la sauvegarde. Le Sony XAV-AX3005DB est un équipement ajouté. Le remplacement de la radio ou de la climatisation dans l’inventaire désélectionne les autres choix du même type.

## Partage et validation

L’export concerne le projet courant. Charger d’abord une variante enregistrée pour l’exporter. L’import crée une nouvelle variante, avec un suffixe en cas de doublon. Le fichier est limité à 64 Kio. Les choix absents du catalogue local sont refusés à l’import. Un projet visuel ne modifie aucun calculateur.

Les tests du catalogue se lancent avec `swift test --filter garage`.
