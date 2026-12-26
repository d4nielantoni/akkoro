#!/bin/sh
# Gera o app para distribuição: a Apple assina (Developer ID) e verifica.
# Uso: TEAM_ID=… ASC_KEY_PATH=… ASC_KEY_ID=… ASC_ISSUER_ID=… ./release.sh
# Resultado: build/Akkoro-<versão>.zip
set -e
cd "$(dirname "$0")"
: "${TEAM_ID:?}" "${ASC_KEY_PATH:?}" "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)
BUILD=$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' Resources/Info.plist)
swift build -c release --arch arm64 --arch x86_64
BIN=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)

ARCHIVE=build/Akkoro.xcarchive
APP="$ARCHIVE/Products/Applications/Akkoro.app"
rm -rf build/Akkoro.xcarchive build/export
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Akkoro" "$APP/Contents/MacOS/"
strip -S "$APP/Contents/MacOS/Akkoro" # sem isto o programa leva os caminhos das pastas de quem compilou
cp Resources/Info.plist "$APP/Contents/"
cp -R Resources/AppIcon.icns Resources/MenuIcons "$APP/Contents/Resources/"
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --options runtime --timestamp --sign "$ID" "$APP"

cat > "$ARCHIVE/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>ApplicationProperties</key><dict>
<key>ApplicationPath</key><string>Applications/Akkoro.app</string>
<key>CFBundleIdentifier</key><string>com.danielantoni.akkoro</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD</string>
<key>SigningIdentity</key><string>Apple Development</string>
<key>Team</key><string>$TEAM_ID</string>
</dict>
<key>ArchiveVersion</key><integer>2</integer>
<key>CreationDate</key><date>$(date -u +%Y-%m-%dT%H:%M:%SZ)</date>
<key>Name</key><string>Akkoro</string>
<key>SchemeName</key><string>Akkoro</string>
</dict></plist>
EOF
cat > build/export.plist <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>method</key><string>developer-id</string>
<key>destination</key><string>upload</string>
<key>teamID</key><string>$TEAM_ID</string>
<key>signingStyle</key><string>automatic</string>
</dict></plist>
EOF

auth="-allowProvisioningUpdates -authenticationKeyPath $ASC_KEY_PATH -authenticationKeyID $ASC_KEY_ID -authenticationKeyIssuerID $ASC_ISSUER_ID"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist build/export.plist -exportPath build/export $auth
# A verificação leva alguns minutos; tenta buscar o app aprovado até sair.
for try in $(seq 1 40); do
    sleep 30
    xcodebuild -exportNotarizedApp -archivePath "$ARCHIVE" -exportPath build/export $auth > build/notarized.log 2>&1 && break
    grep -qiE 'invalid|rejected' build/notarized.log && break
done
[ -d build/export/Akkoro.app ] || { tail -15 build/notarized.log; exit 1; }
xcrun stapler validate build/export/Akkoro.app
spctl -a -vv build/export/Akkoro.app
! LC_ALL=C grep -q "$HOME" build/export/Akkoro.app/Contents/MacOS/Akkoro || { echo "O programa leva caminhos deste Mac."; exit 1; }
ditto -c -k --keepParent build/export/Akkoro.app "build/Akkoro-$VERSION.zip"
shasum -a 256 "build/Akkoro-$VERSION.zip"
