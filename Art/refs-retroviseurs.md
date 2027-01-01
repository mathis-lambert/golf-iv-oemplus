# Rétroviseurs extérieurs Golf IV

Les deux tracés suivent des pièces distinctes. Les glaces et leur support sont construits dans leur plan de montage, avant orientation et correction d’échelle de la coque.

- À gauche, [VW Classic Parts 1J1 857 521 D](https://www.volkswagen-classic-parts.com/catalog/en_global/part/1J1857521D) donne une enveloppe de 173 × 103 mm. Le contour, la séparation asphérique et le retour de la coiffe suivent les [vues du verre](https://i.ebayimg.com/images/g/oX4AAOSwAYphXQSX/s-l1200.jpg) et de [l’ensemble démonté](https://www.desguacesbecerril.com/464587-large_default/retrovisor_izquierdo_3b1857537a_1j1857507d_1j1857521_4b0857535b_volkswagen_golf_iv_1j1_1_9_tdi.jpg).
- À droite, [VW Classic Parts 1J1 857 522 E](https://www.volkswagen-classic-parts.com/catalog/en_de/part/1J1857522E) donne 125 × 100 mm pour la version convexe courte avec son support. La [vue directe](https://cdn.manomano.com/pim-media/images/medium/e7eac18e3964d1249c31ddca6324c975c5acac76.jpg), le [dos de la platine](https://i.ebayimg.com/images/g/lo8AAeSwwINo~6wN/s-l960.jpg) et la [pièce complète](https://www.mozzon.it/853225-XXL/specchietto-elettrico-destro-e10204-volkswagen-golf-mk4-1997-2006-usato-90367.jpg) montrent le sommet incliné, le coin intérieur étroit et le retour peint sur le pied.

Le modèle comporte une platine dont l’épaisseur suit la porte, un joint périphérique, un socle évasé, un joint de pivot, un bras à insert peint, une coque avec lèvre, une jupe noire avec ligne de séparation, un canal intérieur, un support et la glace galbée. Le côté conducteur comprend aussi un filet vertical marquant la zone asphérique. Les deux ensembles sont solidaires de leur porte respective. Le réglage électrique et le rabattement du miroir restent hors simulation.

Les photos du véhicule montrent peu les rétroviseurs. La forme exacte des coques, les rayons optiques, la teinte bleutée et les angles montés restent des estimations. Les vues de l’habitacle utilisent les réflexions Cycles. Le moteur temps réel peut produire un reflet différent.

## Contrôle

Depuis la racine du dépôt, `blender -b --factory-startup --python-exit-code 1 -P Art/validate_mirrors.py` contrôle les 25 volumes fermés, l’absence d’auto-intersections, les cotes locales, l’emboîtement de la chaîne platine-pied-coque-glace et le rattachement aux pivots des portes avant. La jonction porte-platine est également inspectée dans le modèle complet, sur les deux côtés et les deux carrosseries.
