<p align="center">
  <img src="Resources/MediaVault-1024.png" width="128" alt="Icône de MediaVault">
</p>

<h1 align="center">MediaVault</h1>

<p align="center">
  Collez un lien, récupérez la vidéo ou le son, retrouvez tout dans une bibliothèque claire.<br>
  Application macOS native (SwiftUI).
</p>

![Accueil de MediaVault](docs/captures/accueil.jpg)

## Fonctionnalités

- **Un seul champ.** Collez un lien, ou plusieurs (un par ligne). MediaVault
  reconnaît la plateforme et affiche la miniature, le titre et la durée. Il
  propose ensuite trois actions : **Vidéo MP4**, **Audio MP3** et **Couper un
  extrait**.
- **Lien déjà copié.** À l'ouverture, MediaVault propose les liens présents
  dans le presse-papiers.
- **File d'attente.** Deux téléchargements à la fois, avec la progression. On
  peut annuler ou réessayer.
- **Fichiers locaux.** Glissez une vidéo ou un son dans la fenêtre pour en
  extraire l'audio en MP3, ou le convertir en MP4.
- **Bibliothèque.** Chaque fichier est présenté avec :
  - une miniature ;
  - son vrai titre ;
  - sa durée ;
  - sa plateforme d'origine.

  Vous pouvez chercher par titre, marquer des favoris, et supprimer (le
  fichier va à la Corbeille).
- **yt-dlp à jour.** MediaVault vérifie s'il existe une nouvelle version et
  l'installe en un clic.
- **Paramètres de suivi retirés** des liens (`si=`, `utm_…`, `fbclid`…).

| Un lien collé | La file d'attente |
| --- | --- |
| ![Aperçu d'un lien](docs/captures/lien.jpg) | ![Deux téléchargements en cours](docs/captures/file.jpg) |

![Bibliothèque](docs/captures/bibliotheque.jpg)

## Installation

Il faut macOS 13 ou plus récent, et les outils de développement Apple
(`xcode-select --install`). Xcode n'est pas nécessaire.

MediaVault s'appuie sur [yt-dlp](https://github.com/yt-dlp/yt-dlp) et
[FFmpeg](https://ffmpeg.org) :

```bash
brew install yt-dlp ffmpeg
```

Construire l'application :

```bash
git clone https://github.com/by-7ven/mediavault.git
cd mediavault
Scripts/build-app.sh
```

L'application se trouve dans `~/Library/Caches/MediaVault-build/app/`.
Glissez-la dans Applications. Comme elle n'est pas notarisée, ouvrez-la la
première fois avec un clic droit, puis **Ouvrir**.

Pour livrer une application qui contient déjà ses outils, placez des binaires
autonomes de `yt-dlp`, `ffmpeg` et `ffprobe` dans un dossier, puis indiquez-le
au script :

```bash
TOOLS_SOURCE=/chemin/vers/outils Scripts/build-app.sh
```

Sinon, MediaVault utilise ceux de Homebrew. Dans ce cas, mettez yt-dlp à jour
avec `brew upgrade yt-dlp`.

## Utilisation responsable

MediaVault ne contourne aucune protection : les DRM, les contenus privés ou
payants et les comptes ne sont pas pris en charge. Téléchargez uniquement des
contenus que vous avez le droit de conserver : vos propres contenus, des
œuvres libres ou sous licence Creative Commons, ou des contenus pour lesquels
vous avez une autorisation. Respectez les conditions d'utilisation des
plateformes.

## Confidentialité

Aucune télémétrie. Les seules connexions sont celles de yt-dlp vers le site
du lien, et une vérification de version auprès de GitHub, au plus toutes les
6 heures.

Où sont les fichiers :

- **Les fichiers téléchargés** : dans `~/Movies/MediaVault Library`. Le
  dossier se change dans les Réglages (⌘,).
- **L'index de la bibliothèque** (titres, sources, favoris) : dans
  `~/Library/Application Support/MediaVault/v2/`.

## Développement

```bash
Scripts/test.sh                  # tests (Swift Testing, sans Xcode)
swift run --scratch-path ~/Library/Caches/MediaVault-build MediaVault
```

La logique qui ne dépend pas de l'interface est dans
`Sources/MediaVaultCore` :

- liens et plateformes ;
- commandes yt-dlp et ffmpeg ;
- bibliothèque ;
- vérification des mises à jour.

L'interface SwiftUI est dans `Sources/MediaVault`.

Pour lancer l'app sur des données de démonstration sans toucher aux vôtres :

```bash
open -n --env MEDIAVAULT_SUPPORT_DIR=/tmp/demo/data \
        --env MEDIAVAULT_LIBRARY_DIR=/tmp/demo/Library MediaVault.app
```

## Crédits

- [yt-dlp](https://github.com/yt-dlp/yt-dlp) (Unlicense) et
  [FFmpeg](https://ffmpeg.org) (LGPL/GPL), utilisés comme outils externes.
- Captures réalisées avec les films libres de la
  [Blender Foundation](https://studio.blender.org/films/) (CC BY) et des
  médias de démonstration générés.

## Licence

[MIT](LICENSE), pour le code de MediaVault. yt-dlp et FFmpeg gardent leurs
propres licences.
