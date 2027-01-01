# Publier une version

Tout se passe sur GitHub. Rien ne se signe ni ne s’envoie depuis un Mac.

## Les règles

- `main` est toujours publiable. Un changement passe par une pull request, et la CI doit être verte.
- Une version s’appelle `X.Y.Z`. **Z** corrige, **Y** ajoute, **X** change quelque chose que les utilisateurs doivent savoir avant de mettre à jour, comme un format de données.
- `X.Y.Z-beta.N` est une préversion. Tout ce qui touche à l’écriture dans la voiture sort d’abord en bêta et y reste tant que ce n’est pas essayé sur une vraie Golf.
- Une version publiée ne change plus. Une erreur se corrige par la version suivante.

## Publier

1. Sous `## X.Y.Z` dans [CHANGELOG.md](../CHANGELOG.md), les notes de la version sont sur `main`.
2. **Actions → Release → Run workflow**, avec le numéro de version.
3. Quand les tests sont passés, GitHub demande l’accord du mainteneur. **Review deployments → PROD → Approve**.

Le workflow compile pour Apple Silicon et Intel, signe, fait valider par Apple, ouvre l’app depuis l’image disque, puis crée l’étiquette `vX.Y.Z`, la page de téléchargement et l’annonce dans le canal de mise à jour. S’il échoue avant l’étape **Publish**, rien n’est publié : corriger, puis relancer avec le même numéro.

## Les mises à jour dans l’app

L’app lit un fichier public, [`appcast.xml`](https://github.com/mathis-lambert/golf-iv-oemplus/releases/download/appcast/appcast.xml), rangé dans la version technique `appcast`. Le workflow l’entretient, ne pas y toucher à la main. Le fichier et chaque image disque sont signés : l’app refuse tout ce qui ne vient pas de cette chaîne.

- Tout le monde reçoit les versions stables. Les bêtas vont à ceux qui ont coché **Golf IV → Recevoir les versions bêta**, ou installé une bêta.
- L’app demande avant de chercher seule des mises à jour. Elle ne cherche, n’installe et ne se relance jamais pendant un échange avec la voiture.
- Les compilations locales ne cherchent rien.

## L’environnement PROD

Il contient les accès de signature. Seul le workflow lancé depuis `main` peut s’en servir, après l’accord du mainteneur. Une pull request n’y accède jamais.

| Nom | Contenu |
|---|---|
| Secret `APPLE_CERTIFICATE_P12_BASE64` | Certificat Developer ID Application avec sa clé, en `.p12`, encodé en base64 |
| Secret `APPLE_CERTIFICATE_PASSWORD` | Mot de passe de ce `.p12` |
| Secret `APPLE_API_PRIVATE_KEY` | Clé App Store Connect, tout le fichier `.p8` |
| Secret `SPARKLE_PRIVATE_KEY` | Clé qui signe les mises à jour, dans le trousseau du mainteneur sous le compte `golfiv` |
| Variable `APPLE_API_KEY_ID` | Identifiant de cette clé |
| Variable `APPLE_API_ISSUER_ID` | Identifiant de l’émetteur |

**Ne jamais perdre la clé Sparkle** : sans elle, les copies installées refuseront les versions suivantes.

Le certificat expire le 28 janvier 2028. Les versions déjà publiées continueront de s’ouvrir, mais il en faudra un nouveau pour publier la suivante.
