# Antenne de pavillon

Le brin long suit les dimensions de la [pièce Volkswagen 1J0 035 849 B](https://www.volkswagen-classic-parts.com/catalog/en_global/part/1J0035849B), 410 × 16 mm. Le modèle prend la longueur totale entre l’extrémité du goujon et la pointe. La [vue du brin](https://i.ebayimg.com/images/g/HW8AAOSwyAxddW8o/s-l500.jpg) guide la transition entre manchon, tige hélicoïdale et embout. La spirale est un volume distinct.

Le [pied 1J0 035 501 C](https://shop.ahw-shop.de/original-vw-antennenfuss-dachantenne-1j0035501c?c=1578) est commun aux deux brins. Le raccord de 5 mm reprend la [variante M5](https://kfz-premiumteile24.de/Wartung-Reparatur/fuer-Volkswagen/fuer-VW-Golf-IV-Bora-1J-Wartung/Original-VW-Antennenfuss-M5-Dachantenne-mit-Dichtung-fuer-Golf-4-Bora-Passat-Polo-Lupo.html). La [semelle](https://shop.ahw-shop.de/media/image/cc/4a/99/3014a62b812116b93e697040c597aadd.jpg) et la [coque inclinée](https://i.ebayimg.com/images/g/yRkAAOSw6wZm4GWb/s-l1200.jpg) ont servi de références de forme.

Les photos du véhicule montrent un brin long et, sur une autre vue, une partie visible plus courte. Le second brin de 99,2 mm est une proposition visuelle. Sa référence est inconnue. L’angle de 33° à la verticale, les treize tours et les profils de la semelle sont estimés. Le goujon est lisse. Le modèle ne simule ni filetage, ni réception radio.

Le joint descend dans chacune des deux coques. Le pavillon cinq portes du modèle se trouve environ 6,1 mm sous le trois portes à l’aplomb de la fixation. La partie visible du joint est donc plus épaisse en cinq portes. Les surfaces du brin, du pied et du joint ont des rugosités spécifiques. Le grain fin est appliqué dans Cycles.

Après reconstruction de l’atelier, lancer `blender -b --factory-startup --python-exit-code 1 -P Art/validate_aerial.py`. Ce test vérifie les sept volumes et leurs jonctions, les longueurs et largeurs des deux brins, la variante initiale et le contact avec chaque pavillon par 96 rayons. Le contrôle général des trois études dans `Art/validate_scene.py` vérifie également que seul le brin long est visible.
