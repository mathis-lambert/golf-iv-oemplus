# Sauvegarde de l’atelier

**Réglages → Mes données** gère une copie locale du véhicule et des données persistées par l’application. Stocker le dossier obtenu dans un emplacement protégé. Les factures et les relevés peuvent contenir des informations personnelles. Les fichiers ne sont pas chiffrés par l’application.

## Utilisation

- **Sauvegarder** crée un nouveau dossier daté à l’emplacement choisi. L’opération écrit et relit une copie temporaire, puis la publie en la renommant après les vérifications.
- **Restaurer** vérifie le dossier choisi et affiche le nombre de fiches et de trajets. Une confirmation explicite autorise le remplacement. Une catégorie absente revient à son état initial, sans fusion avec l’état existant.
- L’app relâche le câble ou la voiture de démo. Aucun code n’est envoyé à la voiture.
- L’état précédent est conservé dans le dossier `GolfIV-Sauvegardes` voisin de `GolfIV`.
- Le diagnostic, l’enregistrement de roulage, la fermeture du journal, sa relecture et les opérations sur le carnet doivent être terminés. L’interface est suspendue pendant le transfert.

## Contenu de la version 1

Le manifeste `sauvegarde.json` réunit la version, la date, un identifiant unique, des réglages et l’inventaire des fichiers avec taille et empreinte SHA-256. Les chemins lus sont construits depuis les noms connus de l’application. Le manifeste ne permet pas de choisir arbitrairement des chemins. Les empreintes détectent des altérations accidentelles. Elles ne prouvent pas la provenance d’une sauvegarde.

| Dans `donnees/` | Contenu |
|---|---|
| `garage.json` | Configuration courante et variantes enregistrées |
| `profil.json` | Nom, moteur, boîte et calculateurs débloqués en écriture |
| `calculateurs.json` | Copies faites avant chaque écriture |
| `rapports.json` | Rapports USB et simulations conservés localement |
| `mesures.json` | Analyses gardées pour comparaison, avec leurs repères |
| `reparations.json` | Réparations, pièces et commandes |
| `cartographie/` | Fichiers d’origine, nommés par leur empreinte, projets et travail en cours |
| `projet.json`, `codage-simulation.json`, `banc.json`, `evolutions.json` | Fichiers des versions précédentes, conservés tels quels |
| `entretien.json` et `justificatifs/` | Carnet complet, corbeille et pièces encore référencées |
| `roulages/<UUID>.jsonl` | Journaux des trajets, vérifiés avec le lecteur de roulage |

Une sauvegarde contient la voiture affichée. Avec plusieurs voitures, il en faut une par voiture. La qualité de la 3D et l’arrangement de l’accueil sont propres à chaque Mac, ils ne sont pas exportés. Le port du câble, les fichiers inconnus et les copies de secours ne le sont pas non plus.

## Vérification et limites

L’import valide à nouveau le manifeste approuvé, les données métier, les pièces du carnet et le contenu des fichiers JSONL. Un fichier de roulage ignoré par l’index rapide car corrompu interrompt la sauvegarde complète. Cette précaution évite une perte silencieuse. Les limites s’appliquent par fichier, avec 8 Mio pour le manifeste, 32 Mio pour un enregistrement JSON principal, 16 Mio pour le carnet, 32 Mio par justificatif et moins de 48 000 000 octets par roulage.

Le remplacement prépare une copie sur le volume local, conserve les fichiers annexes du Mac, écrit le manifeste de secours et revérifie l’état local avant un échange atomique des deux répertoires avec `renamex_np(RENAME_SWAP)`. Le volume doit autoriser cette opération. L’index du carnet et l’historique de roulage sont rechargés après l’échange. Les préférences macOS, distinctes des fichiers, sont appliquées juste après l’échange.

L’aperçu indique le nombre de rapports USB liés au carnet ou aux évolutions qui manquent dans la copie choisie. Leurs identifiants restent dans le carnet et les versions du véhicule.

### Si le dossier local est endommagé

Une sauvegarde illisible est refusée. Si seule la session locale est endommagée, la restauration s’arrête et demande une seconde confirmation. **Garder une copie brute et restaurer** place le dossier d’origine dans `GolfIV-Sauvegardes/Copie brute - …/donnees/` avec les réglages de l’atelier dans `preferences.json` à côté. Cette copie sert à examiner les fichiers d’origine. Elle ne permet pas de retour automatique tant que les données ne sont pas réparées. L’annulation conserve l’atelier actif.

Les liens symboliques et fichiers spéciaux présents dans l’arborescence locale empêchent tout échange, y compris avec confirmation d’une copie brute.

Le verrou applicatif couvre cette instance. Éviter les modifications externes simultanées. Les copies de secours occupent de l’espace et ne sont pas automatiquement supprimées.

Les tests isolés reposent sur des répertoires temporaires et des données fabriquées pour le test.

```sh
swift test --filter 'Service(Log|Files)Tests|WorkshopArchiveTests|Drive'
```
