# Carnet d’entretien de la Golf IV

## Parcours

1. **Entretien → Compteur** : saisir le kilométrage affiché et la date. Sans relevé, seules les dates comptent.
2. **Entretien → À prévoir** : les échéances connues, puis les opérations encore sans date. Choisir une opération, noter la dernière fois, l’app propose la prochaine à partir d’un intervalle indicatif.
3. **Entretien → Carnet** : les interventions par année, avec leur coût. Ajouter une vidange, une réparation ou une pièce, puis joindre les factures.
4. **C’est fait**, sur une échéance, ouvre une nouvelle fiche liée à la précédente. L’ancienne garde sa date, son prix et ses factures.

## Hypothèses vérifiables

Le [profil du projet](protocoles.md) retient une Golf IV 1J, 1.9 TDI 85 kW, moteur AJM, millésime présumé 2001. Vérifier le code moteur, les codes PR et le millésime dans les documents du véhicule. Une première immatriculation en 2001 ne suffit pas à confirmer ces éléments. En cas de divergence, suivre le carnet correspondant au véhicule et les préconisations actualisées du constructeur.

Les [tables d’atelier Golf et Bora reproduites par Workshop Manuals](https://workshop-manuals.com/volkswagen/golf-mk4/4_cylinder_injection_engine_1_6_l_roller/repairing_ignition_system/service_tables/) couvrent plusieurs motorisations, dont l’AJM. Le nom de la page mentionne un 1.6 essence. Les lignes utilisées concernent les opérations communes, les diesels et le moteur AJM. Il s’agit d’une reproduction, distincte du carnet individuel du véhicule.

| Opération | Distance | Délai | Conditions |
|---|---:|---:|---|
| Vidange et filtre à huile | 15 000 km | 12 mois | Entretien fixe à partir du millésime 2000, QG0, QG2 ou QG1 configuré en fixe |
| Révision périodique | 30 000 km | 24 mois | Même hypothèse d’entretien fixe |
| Filtre d’habitacle | 30 000 km | 24 mois | Vérifier les conditions d’usage |
| Filtre à air moteur | 60 000 km | 48 mois | Vérifier les conditions d’usage |
| Filtre à gazole | 60 000 km | — | Gazole EN 590, purge d’eau distincte à 30 000 km |
| Courroie de distribution et galet tendeur | 90 000 km | — | AJM à partir du millésime 2001. La table indique 60 000 km pour l’AJM jusqu’au millésime 2000 |
| Liquide de frein | — | 24 mois | Après le premier remplacement sur cette génération, selon [Volkswagen France](https://www.volkswagen.fr/fr/entretenir-ma-volkswagen/entretien-et-pieces/reparations-controles/freins/informations-freins.html/__layer/layers/after_sales_4_0/service_and_parts/repairs_and_checks/brakes/brakes/brake-fluid/master.layer) |
| Contrôle technique | — | 24 mois | France, voiture particulière ordinaire, résultat favorable. Vérifier la limite portée au procès-verbal et les [règles de Service Public](https://www.service-public.gouv.fr/particuliers/vosdroits/F2878) |

Lorsque deux limites sont renseignées, la première atteinte déclenche l’alerte. Un tiret signifie que l’application ne propose aucun seuil sur cet axe. Il ne garantit pas une durée de vie illimitée. Pour un véhicule en entretien variable, consulter l’indicateur de maintenance et le carnet. [Volkswagen France détaille la différence entre les régimes de vidange](https://www.volkswagen.fr/fr/entretenir-ma-volkswagen/entretien-et-pieces/fluides-huile-moteur.html/__layer/layers/after_sales_4_0/service_and_parts/engine_oil_and_fluid/oil-change/master.layer).

La [discussion de propriétaires sur GolfIV.fr](https://www.golfiv.fr/problemes-diesel-mecaniques-f81/periodicite-d-entretien-t14837.html) illustre la confusion entre seuils de 60 000 et 90 000 km. Le forum fournit un retour d’expérience. La table par code moteur et millésime, puis la documentation du véhicule permettent de choisir. Les huit suggestions ne couvrent pas les contrôles d’usure, l’historique inconnu ni tous les équipements. **Planifier** accepte une échéance libre.

## Calcul des alertes

- Le dernier relevé connu est choisi par date dans les saisies et interventions actives. En cas d’égalité, la valeur la plus élevée est retenue. L’application signale les incohérences à la saisie.
- Une échéance est atteinte le jour prévu ou si le compteur atteint la limite. Par défaut, **À prévoir** apparaît à 30 jours ou 1 000 km, seuils modifiables au bas de la page. Ces seuils d’anticipation relèvent du choix utilisateur.
- Si le compteur manque, les alertes par date continuent de fonctionner. Les autres rappels concernés demandent un relevé. Le classement compare les distances et délais restants à leurs fenêtres d’alerte respectives. Il ne prédit aucune date de kilométrage futur.
- Les alertes vivent dans l’application. Aucun service en arrière-plan ne surveille le véhicule. Aucune valeur simulée ne rejoint automatiquement le carnet. Les [intervalles de maintenance du combiné](https://www.ross-tech.com/vag-com/cars/vw_sri.html) ne constituent pas une mesure de la distance totale. Les rapports USB associent les résultats disponibles en lecture seule. Le carnet n’écrit rien sur le véhicule.

## Sauvegarde et récupération

Le répertoire local de l’application contient `entretien.json` et les copies des justificatifs dans `justificatifs/`. Le carnet d’origine non versionné reste lisible. Le premier enregistrement le migre vers la version 1 avec ses interventions et son dernier relevé manuel éventuel. Le coût est stocké en décimal. Les fichiers sources sont conservés à leur emplacement d’origine.

Les PDF non verrouillés et photos JPEG, PNG ou HEIC sont limités à 32 Mio chacun. Le type est identifié sur le contenu. La copie utilise un identifiant UUID et une extension issue du type détecté. Le nom d’origine reste disponible pour la recherche. Une empreinte SHA-256 et la longueur détectent une pièce modifiée depuis son importation. Elles ne prouvent pas l’authenticité d’une facture. L’index JSON est limité à 16 Mio.

Le carnet part avec le reste de l’app dans **Réglages → Mes données**, voir [les sauvegardes](sauvegardes.md). Un carnet illisible n’est jamais écrasé : l’app le signale et attend une restauration. Les factures peuvent contenir des données personnelles et ne sont pas chiffrées par l’app.

## Validation

Les tests Swift emploient des dossiers temporaires indépendants. Ils créent des PDF de test, vérifient la migration et l’intégrité des pièces, les conflits de versions, les seuils et la récupération après corruption. Ils ne nécessitent ni véhicule, ni câble, ni données personnelles.

```sh
swift test --filter 'Service(Log|Files)Tests'
```
