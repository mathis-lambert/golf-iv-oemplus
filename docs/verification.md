# Ce qui est vérifié

État au 29 décembre 2026, version 0.9.0. **Aucun connecteur, Carly compris, n’a encore été branché sur une vraie Golf avec cette application, et aucun vrai fichier de calculateur n’a été ouvert.** Tout ce qui touche à la voiture a été contrôlé avec la voiture de démo, des trames enregistrées et un port série simulé.

## Diagnostic et écriture

| Contrôlé | Par |
| --- | --- |
| Trames KW1281, KWP2000 et ISO 9141-2, échos retardés de 16 ms, erreurs de séquence | `swift test`, sur un pseudo-terminal |
| Copie avant écriture, relecture, retour aux valeurs d’origine | `swift test` et parcours sur la voiture de démo |
| Refus d’écrire dans les airbags, l’ABS, l’antidémarrage et les canaux protégés | `swift test` |
| Codage inconnu laissé intact | `swift test` |
| Changement de liaison en plein scan, passages rapides d’un groupe à l’autre | Parcours |
| Rapport enregistré avant d’effacer les défauts | Parcours |
| Dialogue ELM327 sur les réponses enregistrées du Carly, coupures, réponses parasites | `swift test` |
| Stades des réparations, retour d’un défaut, commandes, suivis de santé | `swift test` |
| Test d’une sortie choisie, arrêt en quittant la page | Parcours et `agent`, sur la voiture de démo |
| `golfiv` : chaque commande, refus, accord du propriétaire, départ de l’appelant, installation du lien | `swift test` et `Scripts/check.sh agent` |
| Cartographie : sommes, règles, projets, aucun octet changé hors des cases, cinq réglages dangereux trouvés en relecture et désormais refusés | `swift test`, sur des fichiers fabriqués |
| Copie de l’original, reprise du travail, export en trois fichiers, sauvegarde | Parcours |

Reste à confirmer sur la voiture, dans cet ordre :

1. Le câble est reconnu et le scan lit moteur, ABS, combiné, passerelle et confort.
2. Les références lues correspondent aux étiquettes ou à un relevé VCDS.
3. Les groupes de mesure donnent des valeurs plausibles, moteur arrêté puis au ralenti.
4. Les états « Présent » et « Intermittent » concordent avec VCDS, en particulier sur un calculateur KWP2000.
5. Un actionneur sans risque répond, et s’arrête quand on quitte la page.
6. Les sorties du calculateur de confort : leur ordre, leurs noms, et le verrouillage atteint depuis **Commandes**.
7. Une première écriture réversible, par exemple les clignotants à la fermeture, puis le retour par la sauvegarde.

Avec le Carly : la recherche Bluetooth le trouve, le contrôle du moteur répond, un trajet s’enregistre.

Pour la cartographie : l’original lu sur la voiture s’ouvre en modification, ses références sont celles du calculateur, trois cartes concordent avec un outil reconnu. Rien ne s’écrit avant ces trois points.

## Interface

`Scripts/check.sh journey` ouvre chaque page dans une fenêtre, en 1360 × 860 ou avec `--size 1080x700`, et enregistre une image. `journey hands` clique, tape et écrit comme un utilisateur. `live` contrôle les instruments de conduite. Une passe complète avec VoiceOver et un essai par une autre personne restent à faire.

Quand l’écran du Mac est verrouillé, ces contrôles dessinent eux-mêmes la fenêtre et placent la caméra. Ils ne disent alors rien de la fluidité.

## Modèle et rendu

`Scripts/check.sh look` rend une vue de la scène sans fenêtre, `pace` mesure le coût d’une image et `viewport` passe les configurations en revue. Dernières mesures de `pace`, en 2720 × 1720 sur un M1 Pro occupé par d’autres calculs :

| Mesure | Résultat |
|---|---|
| Ouverture, jusqu’à la porte levée | 3,5 s |
| Au repos | moins de 2 % d’un cœur une fois les préparations finies, environ 15 s après l’ouverture, et environ 1 Go de mémoire |
| Voiture affichée | 406 maillages, 1,36 million de triangles |
| Image, extérieur | 5,8 ms en médiane, 8,9 ms au 95ᵉ centile |
| Image, habitacle | 4,7 ms en médiane, 7,5 ms au 95ᵉ centile |
| Image, combiné | 5,8 ms en médiane, 6,2 ms au 95ᵉ centile |

Sous 8,3 ms, l’image tient à 120 par seconde ; sous 16,7 ms, à 60. Écran allumé : l’intervalle médian entre deux images est de 8,3 ms pendant les changements de page et de 16,6 ms en entrant dans l’habitacle, avec des pointes de 25 à 67 ms au moment d’une coupe. `journey flow` survole le menu à toute vitesse et suit les aiguilles à l’allumage.

Les cotes des pièces reconstruites, les teintes et les textures sont estimées d’après des photos et des références publiques. Les sources sont citées dans les fiches `Art/refs-*.md`. Le modèle ne sert ni à fabriquer une pièce, ni à valider une monte.

## Tout relancer

```sh
swift test
Scripts/check.sh journey
Scripts/check.sh journey hands
Scripts/check.sh live
Scripts/check.sh pace
Scripts/check.sh viewport
Scripts/package.sh .build/essai.app && Scripts/smoke.sh .build/essai.app
```
