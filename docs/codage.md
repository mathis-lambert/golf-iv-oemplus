# Réglages, adaptation et codage

L’app écrit dans un calculateur comme le fait VCDS-Lite : codage sur cinq chiffres, canaux d’adaptation, code d’accès si le module le demande.

## Réglages décrits

**Programmation → Confort** et **Programmation → Combiné** présentent les réglages courants en clair. Leur effet se voit sur la voiture 3D avant l’écriture.

| Calculateur | Réglages | Rangement |
|---|---|---|
| 46 confort | Verrouillage en roulant, déverrouillage au retrait de la clé, clignotants et bips | Canaux 03 à 09 |
| 46 confort | Porte conducteur d’abord | Codage |
| 17 combiné | Plaquettes, ceinture, lave-glace, radio à l’écran | Codage, montants 1 000, 2 000, 4 000 et 16 000 |
| 17 combiné | Rappel d’entretien, consommation, langue | Canaux 02, 03 et 04 |

La numérotation des canaux du confort varie selon la génération du module, voir les [générations 2](https://wiki.ross-tech.com/wiki/index.php/VW_Golf_%281J%29_Comfort_System_%28Generation_2%29) et [3](https://wiki.ross-tech.com/wiki/index.php/VW_Golf_%281J%29_Comfort_System_%28Generation_3%29). Un réglage dont la valeur lue ne correspond pas à la documentation n’est pas proposé. Pour les options rangées dans le codage, c’est le nombre entier qui doit suivre la forme connue.

## Adaptation et codage libres

**Calculateurs → un module → Adaptation** lit un canal, essaie une valeur, puis l’enregistre. **Codage** change les cinq chiffres et le code d’atelier. Ces pages demandent de savoir ce que l’on écrit.

## Réglages de base et codes d’accès

**Calculateurs → un module → Réglages de base** lance une procédure que le calculateur exécute lui-même : papillon, EGR, calage. Les procédures décrites donnent leurs conditions, leurs étapes et ce qui prouve la réussite. Elles s’arrêtent quand la page se ferme.

**Code d’accès** envoie un code une seule fois. L’app ne cherche jamais un code et n’en essaie pas plusieurs. Après un code accepté, l’identité et le codage sont relus.

## Garde-fous

- L’écriture par le câble s’ouvre calculateur par calculateur, après confirmation de l’identité lue.
- Une sauvegarde est enregistrée sur le disque avant chaque écriture. Si elle échoue, rien n’est écrit.
- L’identité donnée à l’ouverture de la session est comparée avant chaque écriture. Une session perdue se rouvre et relit l’identité, une référence différente arrête tout.
- La valeur est relue après l’écriture. Si une série s’arrête en route, l’app dit ce qui est écrit et ce qui reste à vérifier.
- Effacer les défauts demande la même confirmation d’identité et l’enregistrement d’un rapport.
- Airbags jamais contactés. ABS et antidémarrage en lecture, sans codage ni adaptation.

**Programmation → Sauvegardes** montre ce qui diffère et rend au calculateur ses valeurs d’avant.

## Commandes

Les boutons ronds de l’accueil bougent la voiture 3D : verrouillage, détresse, phares, essuie-glaces, portes, tous les feux. Ils se masquent dans Réglages → Accueil.

**Diagnostic → Commandes** agit aussi sur la vraie voiture, avec un câble KKL et un calculateur déjà reconnu. Le seul moyen que donne la Golf IV est le test des sorties : le calculateur les lance l’une après l’autre, dans son ordre, sans qu’on puisse en choisir une. L’app avance donc jusqu’à celle demandée, puis s’arrête dessus. Elle retient l’ordre et les noms propres à chaque calculateur. Quitter la page arrête le test, une minute sans action aussi. Garde une clé sur toi : le test du confort peut verrouiller les portes.
