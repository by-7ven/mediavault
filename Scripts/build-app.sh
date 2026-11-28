#!/bin/zsh
# Construit MediaVault.app (Swift + yt-dlp + ffmpeg) et la signe localement.
#   Scripts/build-app.sh [dossier de sortie]
# Les outils (yt-dlp, ffmpeg, ffprobe) sont copiés depuis TOOLS_SOURCE, par défaut
# ~/Library/Caches/MediaVault-build/tools. Ils ne sont pas versionnés.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="1.0.0"
BUILD="2"
CACHE="$HOME/Library/Caches/MediaVault-build"
OUT_DIR="${1:-$CACHE/app}"
TOOLS_SOURCE="${TOOLS_SOURCE:-$CACHE/tools}"
APP="$OUT_DIR/MediaVault.app"

swift build -c release --scratch-path "$CACHE"
BIN="$(swift build -c release --scratch-path "$CACHE" --show-bin-path)/MediaVault"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MediaVault"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"
cp Resources/MediaVault.icns "$APP/Contents/Resources/"
for tool in yt-dlp ffmpeg ffprobe; do
  if [[ -x "$TOOLS_SOURCE/$tool" ]]; then
    cp "$TOOLS_SOURCE/$tool" "$APP/Contents/Resources/$tool"
  else
    echo "Attention : $tool absent de $TOOLS_SOURCE" >&2
  fi
done
# Les disques externes ajoutent des fichiers « ._ » qui cassent la signature.
find "$APP" -name '._*' -delete
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"
echo "$APP"
