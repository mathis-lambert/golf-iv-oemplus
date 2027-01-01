# Cartographie moteur

**Programmation → Cartographie** est un atelier sur fichier. L’app ne lit et n’écrit pas la mémoire du calculateur par le câble : ce dialogue n’a pas de source publique assez sûre pour l’EDC15P, et une écriture coupée peut rendre le calculateur muet. La lecture et l’écriture se font avec un outil de reprogrammation, l’app encadre tout le reste.

> **Rien n’a encore été essayé sur un vrai fichier.** Les tests emploient des images fabriquées par l’app. Avant la première écriture, il faut ouvrir l’original lu sur la voiture, constater que ses sommes de contrôle sont justes et comparer quelques cartes avec un outil reconnu.

## Déroulement

1. **Ouvrir** le fichier de 512 Kio lu dans la voiture. L’original est copié une fois sous le nom de son empreinte SHA-256 et n’est plus jamais écrit.
2. **Reconnaître** : références, blocs, cartes et sommes de contrôle. Un fichier n’est modifiable que si une seule variante valide toutes ses sommes et si sa référence est de la famille 038906019. Sinon il se consulte seulement. L’export demande une seconde lecture du calculateur, identique au bit près : les sommes de contrôle ne surveillent pas 80 Kio du programme.
3. **Modifier** une carte en tableau, relief ou courbe : fixer, ajouter, pourcentage, lisser, interpoler. Chaque geste s’annule. Le travail en cours est gardé à la fermeture.
4. **Contrôler** : règles de sécurité, estimation de couple, liste des écarts.
5. **Enregistrer une version**, puis **exporter** l’original, le fichier modifié et le résumé dans un dossier neuf.
6. **Relire** le calculateur après l’écriture et comparer la relecture à l’export, octet par octet.

## Ce qui protège

- Les cartes au sens incertain, l’EGR et le programme du calculateur sont verrouillés.
- Chaque changement garde l’ancienne valeur. Un projet ne s’applique qu’à l’original dont il porte l’empreinte.
- Les sommes de contrôle sont recalculées, puis le résultat est relu depuis zéro : même structure, sommes justes, aucun octet changé hors des cases modifiées et des sommes.
- Les règles bloquantes interdisent l’export : mélange trop riche, pression au-delà du plafond du turbo, couple, avance, durée d’injection. Les avertissements demandent un accord.
- Chaque case garde la forme de l’origine : pédale relâchée sans gazole, décroissance après le régime de puissance maximale, réduction en altitude, injecteur fermé à quantité nulle, durée à 10 % près, pression limitée case par case.
- Une carte reconnue à sa seule forme, comme le limiteur de couple, demande un accord explicite. Si la carte RGE manque dans un bloc, la commande N75 qui lui ressemble est verrouillée.
- Une référence différente de celle lue dans la voiture bloque l’export.
- L’app ne remplace jamais un fichier existant. Le projet d’essai ne crée aucun fichier.

Les seuils se trouvent dans `TuningLimits`. Certains viennent de guides publics, d’autres sont des choix prudents sans source : pentes, commande du turbo, excès de demande, réponse à la pédale, écart de durée, altitude. Un fichier déjà reprogrammé, aux sommes justes, passe pour un original : l’app ne peut pas le deviner.

La puissance affichée est un calcul. Seul un banc la mesure. Une reprogrammation se déclare : [Service Public](https://www.service-public.gouv.fr/particuliers/vosdroits/F1478).
