# Contribuer

Les retours d’essai sur une vraie Golf 4 sont ce qui manque le plus : ouvre une issue avec le moteur, l’année, le connecteur, ce que l’app a montré et ce que dit un autre outil comme VCDS. Retire le numéro de châssis et l’immatriculation des captures et des rapports.

Pour le code :

1. Ouvre une issue avant un gros changement.
2. Pars de `main`, lance `swift test`, puis ouvre une pull request. La CI refait les tests et ouvre l’app sur Apple Silicon et Intel.
3. Ajoute une ligne dans [CHANGELOG.md](CHANGELOG.md) si les utilisateurs verront la différence.

Ce qui écrit dans la voiture suit des règles fermes, décrites dans [docs/codage.md](docs/codage.md) : airbags jamais contactés, copie avant écriture, relecture après. Un changement qui touche à ces règles vient avec ses tests.

Ne sont pas acceptés : la neutralisation de la dépollution, la modification du kilométrage, l’extraction du code antidémarrage, et tout fichier de calculateur ou document constructeur protégé.

Une faille de sécurité se signale en privé, par **Security → Report a vulnerability**.
