# Golf IV · rétroviseur intérieur manuel

Deux photographies de la même pièce d’occasion ont été observées dans le navigateur. Les photos ne sont ni appliquées sur l'objet ni jointes au modèle.

- [Face et levier, Nürburgring Auto Parts](https://store.nurburgringautoparts.com/media/catalog/product/174/040/174040_410.jpg) · Le contour du verre suit un arc très peu prononcé sur le haut. Les coins supérieurs sont plus ouverts que les coins inférieurs. La lèvre fine, la ligne de joint et la commande jour/nuit sont des maillages distincts.
- [Coque et pied, Nürburgring Auto Parts](https://store.nurburgringautoparts.com/media/catalog/product/174/040/174040_413.jpg) · La coque se bombe vers la rotule. Le pied s'évase jusqu'à la coupelle circulaire contre le pare-brise. La platine est représentée en position montée. Les clips cachés et l’intérieur du mécanisme jour/nuit restent à documenter.

## Méthode de contrôle

Le contour est construit avec des courbes de Bézier cubiques et des profils successifs. Le point d’assise du pied vient d’un lancer de rayon sur le pare-brise du modèle. La largeur de 236 mm et la hauteur de 69 mm sont des estimations de construction. Aucune mesure sur la voiture ne confirme ces cotes ni le code de teinte.

Dans Blender Cycles, la glace est une surface réfléchissante dont la normale partage en deux l’angle entre la caméra de référence et un point de la lunette arrière. Après cinq essais, le réglage retenu cadre l’appuie-tête et le bord de la lunette. Les grandes sources d’appoint du studio sont exclues des reflets spéculaires pour éviter la réflexion d’une boîte à lumière blanche dans la glace. Le rendu temps réel macOS peut utiliser une autre méthode de réflexion.
