#!/bin/zsh
# Nécessite les outils Xcode (xcode-select --install)
# ./build.sh : compile build.noindex/Epure.app et dist/Epure.dmg      ./build.sh test : lance les tests
set -e
cd "${0:A:h}"
mkdir -p build.noindex
CC=(clang -Os -Wall -Wextra -c src/scanner.c)
SW=(-lz -swift-version 5 -import-objc-header src/scanner.h)
if [[ "$1" == test ]]; then
  $CC -o build.noindex/scanner.o
  swiftc -O $SW build.noindex/scanner.o src/Engine.swift src/Sorter.swift src/Profiles.swift src/DiskScan.swift src/Purge.swift src/Residues.swift src/Apps.swift tests/tri.swift tests/disque.swift tests/epuration.swift tests/applis.swift tests/profils.swift tests/partage.swift tests/main.swift -o build.noindex/tests && exec build.noindex/tests
fi
A=build.noindex/Epure.app
rm -rf $A; mkdir -p $A/Contents/{MacOS,Resources} build.noindex/Epure.iconset
# Une version par type de processeur, à partir de macOS 13
pids=()
for arch in arm64 x86_64; do
  (
  T=$arch-apple-macos13.0
  $CC -target $T -o build.noindex/scanner-$arch.o
  swiftc -Osize -target $T $SW build.noindex/scanner-$arch.o src/Engine.swift src/Sorter.swift src/Profiles.swift src/DiskScan.swift src/Purge.swift src/Residues.swift src/Apps.swift src/Theme.swift src/App.swift src/SorterWindow.swift src/DiskWindow.swift src/PurgeWindow.swift src/main.swift -o build.noindex/Epure-$arch
  ) & pids+=($!)
done
for p in $pids; do wait $p; done
lipo -create build.noindex/Epure-arm64 build.noindex/Epure-x86_64 -output $A/Contents/MacOS/Epure
strip -x $A/Contents/MacOS/Epure
swift icon.swift build.noindex/Epure.iconset && iconutil -c icns build.noindex/Epure.iconset -o $A/Contents/Resources/Epure.icns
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
S=build.noindex/dmg; rm -rf $S build.noindex/Epure.dmg; mkdir $S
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
hdiutil create -quiet -volname "Épure" -srcfolder $S -fs HFS+ -format UDZO build.noindex/Epure.dmg
rm -rf $S
mkdir -p dist docs; cp build.noindex/Epure.dmg dist/; cp build.noindex/Epure.iconset/icon_128x128@2x.png docs/icon.png
echo "OK : $PWD/$A et dist/Epure.dmg"
