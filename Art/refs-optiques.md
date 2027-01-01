# Optiques de Golf IV 1J à hayon

## Repères

Les photos du véhicule servent au placement. Sur `IMG_2561.jpeg` et `IMG_2562.jpeg`, le réflecteur extérieur est visiblement le plus grand. Sur `IMG_4851.jpeg`, les feux arrière ont deux bandes médianes fumées et une fenêtre claire en bas côté hayon. Les images des annonces ont été consultées comme repères visuels. Aucune photo d'optique n'est plaquée sur la géométrie.

| Élément | Source et choix de modélisation |
| --- | --- |
| Feux avant | [Volkswagen SSP 200, fig. 200/087, p. 54](https://www.vaglinks.com/Docs/SSP/VWUSA.COM_SSP_200_GolfIV.pdf#page=54) et [bloc Hella avec antibrouillard](https://www.dm-autoteile.de/VW-Golf-IV-4-Headlight-Right-Hella-with-Fog-Lights-97-03). Variante halogène, deux grands réflecteurs, clignotant au-dessus du petit projecteur et veilleuse à côté. |
| Détail du phare | [Vue du phare gauche démonté](https://www.ebay.com/itm/153322786891) et [référence Hella 1EL 007 700-061](https://www.autodoc.parts/hella/930174). Cache de l'ampoule H7 suspendu par deux pattes, étagère basse, cannelures sur les lentilles centrales et joint périphérique. |
| Feux arrière | [Notice Golf à hayon](https://workshop-manuals.com/volkswagen/golf-mk4/vehicle_electrics/electrical_system/lights_lamps_switches_outside/tail_lights/assembly_overview_tail_lights_golf/) et [platine N94-0058](https://workshop-manuals.com/volkswagen/golf-mk4/images/golf-mk4-2839.png). Le stop, le clignotant et la position sont alignés de haut en bas. Le recul et l'antibrouillard sont sur la rangée inférieure. La variante conduite à gauche retient un seul antibrouillard côté conducteur, comme sur [cette configuration documentée](https://charm.li/Volkswagen/2004/Golf%20%281J1%29%20L4-2.0L%20%28BBW%29/Repair%20and%20Diagnosis/Lighting%20and%20Horns/Tail%20Lamp/Locations/). |
| Diffuseurs | [Bloc arrière fumé VAG Parts](https://vagparts.co.nz/vw-volkswagen-golf-mk4-1998-2005-left-or-right-rear-taillight-tinted-gti-type-1j6945095s-1j6945096t-genuine-used-part/) et [gros plan des reliefs](https://www.ebay.com/itm/326644088339). Les stries horizontales et facettes du retour sur l'aile sont du maillage sous la surface lisse du capot. |
| Troisième stop | [Procédure d'atelier Golf](https://workshop-manuals.com/volkswagen/golf-mk4/vehicle_electrics/electrical_system/lights_lamps_switches_outside/additional_brake_lights/removing_and_installing_additional_brake_light_golf/) et [barrette 1J6 945 097 C démontée](https://globalparts.at/dritte-mittlere-bremsleuchten/1J6945097C/volkswagen-golf-mk4-1j-dritte-bremsleuchte-hinten-heckklappe-1j6945097c). La barrette de LED suit la courbure intérieure de la lunette, avec une commande commune. |

## Géométrie et simulation

Les modules [headlamps.py](headlamps.py) et [taillamps.py](taillamps.py) utilisent les coordonnées de la carrosserie assemblée, en millimètres. Le support de montage est relevé numériquement sur la coque. La glace avant est reconstruite par sections sur le pourtour du logement. Une surface polie et sa contre-face avec retour forment un volume fermé. Sur les axes modélisés, la glace fait environ 3,3 mm et la distance de la face avant au filament vaut environ 89 mm pour le plein phare et 92 mm pour le croisement. Ces dimensions décrivent la maquette. Le test de rayons traverse les deux faces puis contrôle la présence de chaque filament. Dans l’app, ouvre Vue 3D → Vue éclatée → Optiques puis choisis un bloc et déplace le curseur. Le masque chromé ajouré, les réflecteurs, les supports, les bobines, les capsules, les répétiteurs et l'ensemble des optiques arrière sont reconstruits. Les affectations des matériaux et la commande Cycles sont dans [lighting_parts.py](lighting_parts.py).

Chaque nom de circuit désigne son réflecteur. Le suffixe `_Bulb` identifie son filament ou sa barrette. Les 22 circuits du modèle se répartissent en 10 phares et signaux avant, 2 répétiteurs latéraux, 9 ampoules de blocs arrière et 1 stop central. Ils peuvent être essayés indépendamment. Cette simulation locale ne commande aucun calculateur.

Dans la console de Blender, avec le module chargé depuis le répertoire Art et la scène Atelier ouverte, ces appels allument les trois stops puis les éteignent.

```python
import bpy, lighting_parts
parts = [o for o in bpy.context.scene.objects if o.type == "MESH"]
lighting_parts.set_lights(parts, {"OpticBackL_Brake", "OpticBackR_Brake", "OpticCentre_Brake"})
lighting_parts.set_lights(parts, set())
```

Le contrôle suivant rouvre le fichier, teste les 22 circuits à tour de rôle puis leur extinction, et quitte sans enregistrer.

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -t 3 -P Art/validate_lights.py
```

Les diamètres, profondeurs, pas de stries, nombre de LED, teintes et intensités sont estimés. La présence effective d'un projecteur H3 fonctionnel est à vérifier sur la voiture. La diffusion dans les réflecteurs et les inserts est une approximation visuelle. Elle ne permet pas de mesurer un faisceau ni de vérifier une conformité photométrique. Les connecteurs, fixations détaillées et tolérances de montage restent hors de ce modèle.
