# Planche de bord de la Golf IV

La photographie d’habitacle transmise par le propriétaire a servi à la comparaison visuelle directe. J’ai comparé le rendu de face et en vue conducteur aux proportions de la casquette, au décroché du bloc de feux, au panneau supérieur passager et au retrait de la poignée de boîte à gants. La géométrie modélisée reste une étude en millimètres sans relevé tridimensionnel de la voiture.

## Repères par pièce

La recherche d’images a également fourni les références photographiques et leurs descriptions ci-dessous. Le navigateur intégré était indisponible pour vérifier les fichiers originaux en pleine définition. Les numéros ci-dessous sont les références indiquées par les vendeurs, à vérifier sur la voiture.

| Pièce | Référence | Ajustement dans le modèle |
|---|---|---|
| Planche supérieure et airbag | [Photographie de la planche nue 1J1857181A, 1J1857003E](https://www.ebay.de/itm/255042275163), [ensemble passager 1J1857002C](https://gebrauchtteile24.de/de/hersteller/vw/golf-4/innenausstattung-6761/armaturenbrett-vw-golf-4-1j1857181a-mit-beifahrerairbag-1j1857002c-12-1999-gebraucht.html) | Peau continue grainée remontant vers le pare-brise, couvercle galbé à joint périphérique et lettrage AIRBAG en relief. |
| Combiné et visière | [Vue du raccord entre aérateur et combiné](https://golf4.org/images/Birnen/Zerlegen/20170209_132912.jpg) | Voûte à sections successives, lèvre retournée et fond assombri. Le premier rendu laissait voir les coins de la plaque de fond à travers la visière. J’ai réduit et arrondi cette plaque. |
| Aérateur conducteur | [Élément démonté 1J1819703C](https://www.ricardo.ch/de/a/1j1819703c-armaturenbrett-lueftungsduese-vw-golf-mit-schalter-1281589476/) | Ailettes à profil courbe, molette latérale crantée et curseur central. |
| Commande des feux | [Photographie du sélecteur](https://golf4.org/images/Birnen/Zerlegen/20170209_132832.jpg), [dossier Golf4.org](https://golf4.org/Datenbank/Birnen.html) | Sélecteur rotatif, repères blancs, deux molettes et encadrement bombé raccordé à la partie basse. |
| Boîte à gants | [Ensemble Golf IV et Jetta](https://carparts4sale.com/glovebox-vw-99-05-jetta-golf-gti-mk4-glove-box-compartment-black-genuine-cp068744) | Couvercle incurvé sur la peau inférieure, serrure et encoche de préhension. Le premier rendu était trop saillant. Le bord a été rapproché de la planche. |

## Ajustement du modèle

La référence du combiné diesel est la photo personnelle du propriétaire. La position des aiguilles, les graduations jusqu’à 260 km/h, les deux jauges supérieures et les afficheurs à segments sont des maillages. Le centre de construction se trouve à X 320 mm, Y −384 mm et Z 875 mm dans le châssis. `cluster_profile.py` donne un contour partagé à la glace, au support, au joint et à la lèvre intérieure. La voûte porte un autre profil dans `insert.py`. L’échelle des aiguilles est reprise dans `CabinRig.swift`. L’heure et les kilométrages recopiés sur les LCD correspondent à la photo de référence, sans mesure actuelle.

La planche, le cache passager, le couvercle inférieur et sa gorge utilisent les courbes communes de `sculpt.py`. La partie inférieure de la boîte à gants revient vers le tablier. Sur le modèle enregistré, l’écart longitudinal entre le haut et le bas du panneau près de X −354 mm est de 111 mm. Cette valeur est une estimation de forme. Le mécanisme de charnière et le bac intérieur restent à modéliser.

Le [rendu neutre](../docs/visuels/Volume.jpg) et le [contrôle des arêtes](../docs/visuels/Topologie.jpg) permettent d’examiner les surfaces sans peinture. Les angles, les rayons et les profondeurs restent à relever sur les pièces. Les photos des annonces ne sont pas redistribuées.
