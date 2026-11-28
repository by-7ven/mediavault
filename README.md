# MediaVault

Application macOS (SwiftUI) pour télécharger une vidéo ou un son depuis un
lien, ou convertir un fichier local, et ranger le tout dans une bibliothèque
lisible.

Reconstruite en novembre 2026 d'après la maquette de l'audit. Le code de
l'ancienne version 0.3.1 avait disparu.

## Ce que fait l'app

- **Un seul champ.** On colle un lien, ou plusieurs (un par ligne). L'app
  reconnaît la plateforme, affiche la miniature, le titre et la durée, et
  propose trois actions : Vidéo MP4, Audio MP3 et Couper un extrait.
- **Fichiers déposés.** Une vidéo ou un son glissé dans la fenêtre peut être
  converti en MP3 (audio extrait) ou en MP4.
- **File d'attente.** Deux téléchargements à la fois, avec la progression.
  On peut annuler ou réessayer.
- **Bibliothèque.** Elle reprend le dossier `~/Movies/MediaVault Library`,
  y compris les fichiers de l'ancienne version, et affiche pour chacun :
  - une miniature (Quick Look, ou ffmpeg pour les WebM) ;
  - le vrai titre ;
  - le lien d'origine ;
  - le statut favori.

  Supprimer un fichier l'envoie à la Corbeille.
- **Mise à jour de yt-dlp** en un clic. L'app met à jour une copie hors du
  bundle signé, qui reste intact.
- **Ce qui a été retiré** par rapport à la 0.3.1 : les GIF, les stickers, la
  case « J'ai le droit » et l'accueil à 8 cartes.

## Développement

```bash
Scripts/test.sh          # tests (Swift Testing, sans Xcode)
Scripts/build-app.sh     # construit et signe MediaVault.app
```

Les fichiers de construction sont dans `~/Library/Caches/MediaVault-build`,
pas sur le disque externe, pour éviter les fichiers `._`.
`Scripts/build-app.sh` reprend `yt-dlp`, `ffmpeg` et `ffprobe` de
`/Applications/MediaVault.app/Contents/Resources`. On peut choisir une
autre source avec la variable `TOOLS_SOURCE`.

Données : `~/Library/Application Support/MediaVault/v2/library.json` (index
de la bibliothèque). L'ancien `library.json` est seulement lu, jamais
modifié.
