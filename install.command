#!/bin/zsh
# Installe Épure dans Applications.
# Double-cliquez sur ce fichier, ou lancez dans le Terminal :
#   curl -fsSL https://raw.githubusercontent.com/aymericdrzs/Epure/main/install.command | zsh
set -e
URL=https://raw.githubusercontent.com/aymericdrzs/Epure/main/dist/Epure.dmg
if pgrep -f "pure.app/Contents/MacOS/Epure" >/dev/null; then
  echo "Épure est ouverte : fermez-la, puis relancez l'installation."; exit 1
fi
TMP=$(mktemp -d); MNT=$TMP/volume
trap 'hdiutil detach -quiet "$MNT" 2>/dev/null || true; rm -rf "$TMP"' EXIT
DMG="${0:A:h}/dist/Epure.dmg"
if [[ ! -f "$DMG" ]]; then
  echo "Téléchargement…"
  DMG=$TMP/Epure.dmg
  curl -fsSL "$URL" -o "$DMG"
fi
mkdir "$MNT"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$MNT" "$DMG"
DEST=${EPURE_DEST:-/Applications}
[[ -w $DEST ]] || { DEST=~/Applications; mkdir -p $DEST; }
APP=$DEST/Épure.app
rm -rf "$APP.new"
ditto "$MNT/Épure.app" "$APP.new"
codesign --verify --strict "$APP.new"
rm -rf "$APP"; mv "$APP.new" "$APP"
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true
echo "Épure est installée dans $DEST."
[[ -n $EPURE_DEST ]] || open "$APP"
