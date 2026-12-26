#!/bin/zsh
# Nécessite les outils Xcode (xcode-select --install)
# ./build.sh : compile build/Epure.app et dist/Epure.dmg      ./build.sh test : lance les tests
set -e
cd "${0:A:h}"
mkdir -p build
CC=(clang -Os -Wall -Wextra -c src/scanner.c)
SW=(-swift-version 5 -import-objc-header src/scanner.h)
if [[ "$1" == test ]]; then
  $CC -o build/scanner.o
  swiftc -O $SW build/scanner.o src/Engine.swift src/Sorter.swift src/DiskScan.swift tests/tri.swift tests/disque.swift tests/main.swift -o build/tests && exec build/tests
fi
A=build/Epure.app
rm -rf $A; mkdir -p $A/Contents/{MacOS,Resources} build/Epure.iconset
# Une version par type de processeur, à partir de macOS 13
pids=()
for arch in arm64 x86_64; do
  (
  T=$arch-apple-macos13.0
  $CC -target $T -o build/scanner-$arch.o
  swiftc -Osize -target $T $SW build/scanner-$arch.o src/Engine.swift src/Sorter.swift src/DiskScan.swift src/App.swift src/SorterWindow.swift src/DiskWindow.swift src/main.swift -o build/Epure-$arch
  ) & pids+=($!)
done
for p in $pids; do wait $p; done
lipo -create build/Epure-arm64 build/Epure-x86_64 -output $A/Contents/MacOS/Epure
strip -x $A/Contents/MacOS/Epure
swift icon.swift build/Epure.iconset && iconutil -c icns build/Epure.iconset -o $A/Contents/Resources/Epure.icns
cat > $A/Contents/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Épure</string>
<key>CFBundleDisplayName</key><string>Épure</string>
<key>CFBundleIdentifier</key><string>local.epure.app</string>
<key>CFBundleExecutable</key><string>Epure</string>
<key>CFBundleIconFile</key><string>Epure</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>fr</string>
<key>CFBundleLocalizations</key><array><string>fr</string></array>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSRemovableVolumesUsageDescription</key><string>Épure lit le disque que vous choisissez pour mesurer son contenu et trouver les doublons.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Épure mesure et range Téléchargements quand vous le demandez.</string>
</dict></plist>
P
codesign --force --sign - $A

# Installateur : un seul fichier à copier sur un disque
S=build/dmg; rm -rf $S build/Epure.dmg; mkdir $S
ditto $A "$S/Épure.app"
ln -s /Applications $S/Applications
cat > "$S/Lisez-moi.txt" <<P
INSTALLER ÉPURE

1. Glissez Épure dans le dossier Applications.
2. Ouvrez Épure depuis Applications, puis cliquez sur « Ouvrir les réglages ».
3. Activez Épure dans « Accès complet au disque » et rouvrez l'app.

Si macOS bloque l'ouverture : Réglages Système > Confidentialité et sécurité,
puis « Ouvrir quand même » en bas de la page.

Nécessite macOS 13 ou plus récent.
P
hdiutil create -quiet -volname "Épure" -srcfolder $S -fs HFS+ -format UDZO build/Epure.dmg
rm -rf $S
mkdir -p dist docs; cp build/Epure.dmg dist/; cp build/Epure.iconset/icon_128x128@2x.png docs/icon.png
echo "OK : $PWD/$A et dist/Epure.dmg"
