# Aérateurs de Golf IV

Les volumes de `vents.py` sont reconstruits d'après les photos de pièces déposées et la vue d'ensemble fournie par le propriétaire. Les références sont celles des pièces photographiées. Leur présence sur cette voiture reste à vérifier.

| Vue consultée | Repères visibles utilisés |
|---|---|
| [Aérateur conducteur 1J1 819 703 C](https://img.ricardostatic.ch/images/5963142b-ece5-4565-8410-902a81d8ec60/t_1000x750/1j1819703c-armaturenbrett-luftungsduse-vw-golf-mit-schalter) | Six lames horizontales, cinq guides verticaux en retrait, petite roue horizontale entre les deux lames du milieu, molette verticale et marquage zéro du côté du combiné. |
| [Boîtier central nu 1J0 819 728 F](https://ouikeep.fr/13948-large_default/central-air-vent--volkswagen-golf-4--1j0819728f.jpg) | La pièce est photographiée à l'envers, les logements des boutons au-dessus des conduits. Une seule molette striée occupe le montant entre les deux ouvertures. |
| [Marquages du boîtier de ventilation](https://img.ricardostatic.ch/images/10797996-c0aa-4ca5-8866-564af36fc59a/t_1000x750/vw-golf-4-iv-grille-chauffage-ventilation-tableau-de-bord) | La vue du dos confirme la référence de l'ensemble central. |

Les dimensions en millimètres résultent de l'ajustement à la planche numérique. Les ouvertures centrales reprennent le nombre de lames du côté conducteur. Les deux aérateurs latéraux partagent une construction de cassette. Leur inclinaison, le profil longitudinal et la découpe de la planche sont distincts. La [fiche de la pièce droite 1J1 819 704 C](https://www.kleinanzeigen.de/s-anzeige/vw-golf-4-iv-luftausstroemer-1j1819704c-rechts-lueftungsduese/2694422552-223-780) aide à distinguer son côté de montage. La [fiche centrale 1J0 819 728 F](https://globalparts.de/en/dashboard-panels/1J0819728F/volkswagen-golf-mk4-dashboard-centre-air-vent-trim-cover-panel-1j0819728f) décrit la commande par molette. Le symbole de ventilation est simplifié. Il manque un relevé de chaque façade et des axes de pivotement pour valider les cotes et le débattement.

Dans Blender, `Cassette` porte les six `Louvre` et le curseur. L'inclinaison se règle autour de X. Les guides arrière `Guide` ont un axe de rotation vertical. `Regulator` et son index tournent autour de X. Ces axes concernent les maillages du modèle, sans liaison physique avec la voiture.

## Raccords latéraux

La planche suit la disposition du manuel Volkswagen, *Controls and Equipment*, page 82, figure B1J-124D. La [pièce passager 1J1 819 704 C](https://www.rar-carparts.com/ersatzteile/innenraum/armaturenbrett-handschuhfach/vw-golf-4-iv-luftduese-luftausstroemer-aussen-rechts-schwarz-1j1819704c-1j081975_211450_63518) et la [commande des feux côté conducteur](https://golf4.org/images/Birnen/Zerlegen/20170209_132832.jpg) complètent les vues d’ensemble.

`form_sockets` façonne les deux logements dans le maillage de la planche. La grille, le rebord et le sommet du support de commande utilisent le même repère `side_point`. Le jeu nominal de 0,85 mm en façade et la profondeur de 61 mm sont des choix de modélisation. La bride arrière fixe `Seat` pénètre de 0,15 mm dans la paroi pour fermer le raccord. Pour contrôler le montage hors de la scène complète, appliquer `sculpt.fit` à chaque pièce comme dans `dashboard.build`, y compris à la planche.
