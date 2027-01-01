# Golf IV 1J · périmètre des communications

## Identification et preuves

La carte grise indique le type national MVW54C2KP725, le 07/03/2001, 1 896 cm³, 85 kW et gazole. Le type et le VIN sont cohérents avec la famille 1J et le millésime 2001. Le profil de travail retient AJM, BVM6 et quatre vitres électriques. Le VIN ne donne pas les références exactes des équipements actuels. La finition reste à vérifier avec les codes PR et les références lues.

Le 26 décembre, le Carly a répondu en ISO 9141-2 aux requêtes génériques du service 01. L’app embarque seulement six réponses de cette capture. La tension affichée de 11,95 V vient du Carly. Une lecture du PID 1C égale à 05 et les services 03 et 07 sans données limitent le bilan. Voir [SAE J1979, table B13](https://www.pgmfi.org/files/sae_obdii_j1979_200204.pdf#page=108). Les numéros de service OBD ne sont pas les adresses des calculateurs VAG.

## Matrice de travail

La [fiche MkIV](https://www.ross-tech.com/vag-com/cars/vwmkIV.html) et le [tableau Golf/Jetta](https://www.ross-tech.com/vag-com/cars/applications/golfjetta.html) décrivent des variantes. Une adresse documentée ne prouve pas sa présence.

| Adresse | Indication documentaire et pertinence | Implémentation |
|---|---|---|
| 01 moteur | KW1281 sur une partie des MkIV, KWP2000 indiqué pour TDI injecteur-pompe. Le protocole constructeur du véhicule reste inconnu, l’app reconnaît les deux. | Identité et défauts en USB, identification fictive KWP2000, lecture OBD générique dans Roulage |
| 03 ABS | Transition KW1281 vers KWP2000 autour du millésime 2001.5. La date de première immatriculation ne suffit pas, l’app reconnaît les deux. | Démo et câble |
| 08 climatisation | KW1281 si calculateur présent, commande manuelle déclarée | Catalogue |
| 15 airbags | KW1281 possible. Risque connu sur certains 6Q0 909 605 A avec certains outils, voir [Ross-Tech](https://www.ross-tech.com/vag-com/vw_issues.html#Airbags). | Exclu |
| 17 instruments | KW1281 probable. Compteur sans FIS déclaré | Démo et câble |
| 19 passerelle | KW1281 selon équipement. Les réseaux CAN internes et le diagnostic par la prise sont distincts. | Démo et câble |
| 25 antidémarrage | Souvent intégré au compteur | Lecture seule, dans le scan complet |
| 35 centralisation | Plutôt vitres manuelles | Catalogue |
| 46 confort | KW1281 probable avec vitres électriques | Démo et câble |
| 56 radio | Autoradio Sony XAV-AX3005DB de seconde monte, sans réponse attendue | Démo et câble, dans le scan complet |

Autres adresses de la gamme selon équipement, notamment 02 boîte automatique, 22 transmission intégrale, 37 navigation ou 55 correcteur des phares. Aucun balayage exploratoire. Les diagnostics CAN directs des générations suivantes ne sont pas la cible du KKL. Voir [Ross-Tech CAN](https://www.ross-tech.com/vcds/canbus.html).

## Transport et fidélité

- Toute session commence par un réveil à 5 bauds, puis l’octet 55 et deux mots clés. 01/8A désigne KW1281, 08/08 ou 94/94 ISO 9141-2, une valeur de 2000 ou plus KWP2000. Un octet 55 déformé fait passer à la vitesse suivante parmi 10 400, 9 600 et 4 800 bauds. Un silence donne droit à un second essai.
- Les temps viennent des tables d’[ISO 14230-2](https://andrewrevill.co.uk/ReferenceLibrary/OBDII%20Specifications%20-%20ISO-14230-2%20%28KWP2000%20Data%20Link%29.pdf) et sont réunis dans `KLineTiming`.

| Temps | Norme | App |
| --- | --- | --- |
| W5, silence avant l’adresse | 300 ms au moins | 300 ms |
| W1, adresse vers 55 | 60 à 300 ms | attente de 350 ms |
| W4, second mot clé vers son complément | 25 à 50 ms | 25 ms, plus la latence USB |
| P1, entre deux octets reçus | 20 ms au plus | attente de 65 ms |
| P2, requête vers réponse | 25 à 50 ms | attente de 150 ms, 1 s en KWP2000 |
| P3, réponse vers requête suivante | 55 ms à 5 s | 55 ms |
| P4, entre deux octets envoyés | 5 à 20 ms | 5 ms, plus la durée de l’octet |

- Une puce FTDI peut garder un octet reçu jusqu’à 16 ms. Les requêtes ISO 9141-2 et KWP2000 sont donc cadencées par l’horloge et leur écho est contrôlé à la fin. L’app demande aussi une latence de 1 ms à macOS, sans garantie que le pilote d’Apple l’applique.
- En KW1281, les octets de bloc sont acquittés par leur complément sauf le dernier, avec 2 ms entre octets et 25 ms avant chaque bloc. Ces valeurs suivent [kw1281test](https://github.com/gmenounos/kw1281test). L’app émet ACK, lecture et effacement des défauts, groupes de mesure, test des actionneurs, code d’accès, adaptation, codage et fin de session. Les écritures passent par les garde-fous de [codage](codage.md). Voir aussi [VAG_KW1281](https://github.com/muki01/VAG_KW1281/blob/main/README.md).
- En KWP2000, l’app émet 10 89 (session), 1A 9B (identité), 18 02 FF 00 (défauts), 14 (effacement), 21 (groupes), 31 et 32 avec B8 à BB (actionneurs, réglages de base, adaptation), 3E (maintien) et 82 (fin). Ces routines sont documentées publiquement pour l’EDC16, pas pour l’EDC15P d’une Golf IV : l’app sonde d’abord le calculateur et ne propose que ce qu’il accepte. Pas de codage dans ce protocole. La réponse 78 prolonge l’attente.
- Le défaut [00896](https://wiki.ross-tech.com/wiki/index.php/00896) illustre la serrure F256. Rien ne prouve que le module de cette Golf produise ce code. La panne physique signalée peut ne laisser aucun défaut enregistré.
- Le [KKL DiagScan](https://www.diagscan.fr/accueil/25-kklusb.html) commandé est annoncé en FT232, pour VCDS Lite et VAG-COM 409.1, sur des Volkswagen jusqu’à 2004. macOS le présente comme un port série sans pilote à ajouter. L’app reconnaît les FT232R (0403:6001) et FT230X (0403:6015), en accès exclusif. Un octet d’essai vérifie d’abord l’écho, absent si la prise diagnostic n’alimente pas le câble. Si la latence reste excessive sur la voiture, étudier [FTDI D2XX](https://ftdichip.com/drivers/d2xx-drivers/).

## Connecteurs

| Connecteur | Calculateurs | Contrôle OBD et trajets |
|---|---|---|
| Câble KKL, puce FTDI | Oui | Oui |
| Carly Universal | Non | Oui |
| ELM327 Bluetooth basse consommation, USB, Wi-Fi | Non | Oui |

Un ELM327 travaille par messages entiers. Il ne peut pas acquitter chaque octet dans les temps de KW1281, ce qui réserve les calculateurs au câble KKL. Le Carly répond aux mêmes commandes. Son service de mise à jour (F000FFC0) n’est jamais utilisé. Quand il répond « Health360 », il refuse les commandes : ferme son application et rebranche-le. Tous les connecteurs passent par le même contrat, `CarLink`, qui dit ce que chacun sait faire.

## Noms des mesures

`Labels.json` décrit 32 familles de calculateurs : 464 groupes, 58 réglages de base, 30 canaux. La famille est choisie sur la référence lue. Quand plusieurs conviennent, le propriétaire choisit. Une plage attendue n’est comparée qu’à une valeur de la même unité. `Faults.json` explique 1 703 codes ; causes, contrôles et gravité sont des conseils généraux, pas une procédure Volkswagen.

## Roulage et mesures

Le câble KKL reste à valider sur cette voiture. Le relevé du Carly prouve seulement que le moteur a répondu à cet autre appareil. Dans **Roulage**, l’app réveille l’adresse générique 33 en hexadécimal à 10 400 bauds, puis utilise le service 01. Le masque des PID disponibles est relu à chaque session. Une trame perturbée est redemandée une fois. Si la ligne est perdue, l’app attend 5 s puis rouvre la session, pendant une minute au plus. Débrancher le câble arrête le relevé. Voir la [couche physique ISO 9141-2](https://andrewrevill.co.uk/ReferenceLibrary/OBDII%20Specifications%20-%20ISO-9141-2%20%28Physical%29.pdf) et les [définitions SAE J1979](https://www.pgmfi.org/files/sae_obdii_j1979_200204.pdf).

Le masque `98 3F 80 10` de la capture annonce entre autres les PID suivants. Une annonce ne garantit ni la cadence réelle ni la pertinence de la donnée sur ce moteur.

| PID hex. | Lecture | Interprétation |
| --- | --- | --- |
| 04, 11 | Charge calculée, position du papillon | Deux pourcentages distincts. Aucune mesure de pédale déduite. |
| 05, 0F | Liquide de refroidissement, air admis | °C |
| 0B | Pression du collecteur | kPa absolus. La pression de suralimentation relative demanderait une référence atmosphérique. |
| 0C, 0D | Régime, vitesse | tr/min et km/h |
| 10 | Débit massique d’air | g/s, à distinguer d’une masse par cycle |

La boucle effectue au plus un ensemble de lectures par seconde, en série. Les valeurs d’un même point peuvent donc être décalées. La tension affichée en simulation ne provient jamais du pilote USB. Le premier point reçu sert d’origine au fichier. Le CSV donne les temps relatifs en secondes et un horodatage UTC dérivé. Les fichiers JSONL sont récupérables par préfixe en cas de coupure. Une session interrompue garde son statut.

Le guide des capteurs distingue ces lectures des [blocs de mesures constructeur](https://www.ross-tech.com/vcds/tour/m-blocks.php). Les groupes 003, 010 et 011 sont mentionnés dans des [retours de propriétaires d’AJM](https://www.golfiv.fr/problemes-diesel-mecaniques-f81/perte-de-puissance-ajm-t112240.html), et le 013 dans une [discussion de régularité des cylindres](https://www.golfiv.fr/viewtopic.php?f=81&start=&t=117978&view=print). Ils restent à identifier sur ce calculateur. Les [exemples Ross-Tech pour TDI](https://www.ross-tech.com/vag-com/cars/tdi.html) ne fixent aucun seuil de diagnostic AJM dans cette app.

## Première validation à réception

1. Vérifier la détection du câble seul dans Connexion. Aucun dialogue véhicule à la sélection du port.
2. Contrôler le câblage K-Line du [faisceau radio](https://www.ross-tech.com/vag-com/aftermarket-radio.html) et l’alimentation. Ne pas déduire la tension de batterie du simulateur. Garder la voiture immobilisée.
3. Commencer par le compteur 17, en lecture seule. Le rapport indique le protocole et la vitesse trouvés. « Aucun écho » désigne le câble ou la prise, « ne répond pas au réveil » le calculateur ou le contact. Ne pas conclure à l’absence d’un module sur un seul essai.
4. Si la session est correcte, exporter le rapport USB et vérifier indépendamment les références. Reprendre ensuite avec 46, puis 01. Garder l’écriture pour après une lecture concluante des trois modules.

## Comparaisons fonctionnelles

Les [écrans de diagnostic VCDS](https://www.ross-tech.com/vcds-lite/manual/open.html) distinguent protocole, référence et identification. [OBDeleven](https://support.obdeleven.com/en/articles/5608818-charts) sépare les graphes des [sauvegardes de calculateurs](https://support.obdeleven.com/en/articles/5627084-backup-of-control-unit). Golf IV compare ses rapports entre eux et copie les valeurs qu’il s’apprête à écrire. Cette copie ne couvre pas tout le calculateur.

## Voiture de démo

La voiture de démo répond aux mêmes trames KW1281 que l’app envoie au câble, par le même code. Identités, codages, défauts et mesures sont inventés, les références commencent par DEMO. Elle vérifie le déroulement, pas la compatibilité avec un calculateur réel.

- Pour le confort, comparer les [générations 2](https://wiki.ross-tech.com/wiki/index.php/VW_Golf_%281J%29_Comfort_System_%28Generation_2%29) et [3](https://wiki.ross-tech.com/wiki/index.php/VW_Golf_%281J%29_Comfort_System_%28Generation_3%29). Les adaptations 03 à 09 et le codage de l’ouverture sélective dépendent du module et de l’équipement.
- Les [intervalles d’entretien](https://www.ross-tech.com/vag-com/cars/vw_sri.html) ne donnent pas le kilométrage total. Le lien avec le carnet associe un rapport existant à une intervention saisie manuellement.
- Les [feuilles de réglages](https://www.gran-turismo.com/sg/gt7/manual/carsettings/02) et [l’atelier](https://www.gran-turismo.com/us/gt7/manual/gtauto/05) de GT7 ont inspiré la séparation des profils et de l’entretien.

## Cartographie moteur

La [fiche technique Volkswagen, SSP 209, p. 5](https://www.vag-technique.fr/ext_files/ssp/vw/SSP_209_1.9-ltr._TDI_Engine_with_Pump_Injection_System_Design_and_Function.pdf#page=5) indique Bosch EDC 15 P pour le moteur AJM. Le [catalogue Alientech](https://alientech-japan.com/wp/wp-content/uploads/2017/03/Supported-Vehicle-List.pdf#page=108) associe l’AJM de 85 kW au Bosch EDC15P+. Il s’agit d’une indication pour cette motorisation. Aucune référence matérielle ou logicielle du calculateur 01 monté sur ce véhicule n’a été lue par l’application. La [fiche du KKL](https://www.diagscan.fr/accueil/25-kklusb.html) annonce des fonctions de diagnostic. Elle ne confirme pas la prise en charge d’une reprogrammation. Un rapport de diagnostic ne permet pas de restaurer un calculateur.

Le [programme technique Volkswagen 209](https://www.vag-technique.fr/ext_files/ssp/vw/SSP_209_1.9-ltr._TDI_Engine_with_Pump_Injection_System_Design_and_Function.pdf#page=26) explique les interactions entre mesure d’air, injection et régulation sur les injecteurs-pompes. L’analyse Turbo superpose la pression demandée et la pression mesurée, en valeur absolue. Sa persistance et les conditions de mesure sont importantes. Plusieurs causes peuvent produire un écart, comme le décrit la [fiche de diagnostic 00575](https://wiki.ross-tech.com/wiki/index.php/00575). L’archive Carly moteur arrêté ne permet pas de juger la réponse sous charge.

En France, une modification notable de puissance implique des démarches de réception et d’immatriculation. Voir [Service Public](https://www.service-public.gouv.fr/particuliers/vosdroits/F1478). Vérifier également la déclaration du changement de risque auprès de l’assureur.
