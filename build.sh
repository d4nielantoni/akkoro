#!/bin/sh
# Monta o app, instala em Aplicativos e abre. Uso: ./build.sh
set -e
cd "$(dirname "$0")"
swift build -c release
APP=build/Akkoro.app
rm -rf build/Akkoro.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Akkoro "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp -R Resources/AppIcon.icns Resources/MenuIcons "$APP/Contents/Resources/"
# Assinatura estável: assim o Chaves não pede permissão a cada nova versão.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --sign "${ID:--}" "$APP"
# Instalado em Aplicativos, o "Abrir junto com o Mac" funciona e o ícone fica.
pkill -x Akkoro 2>/dev/null && sleep 1 || true
rm -rf /Applications/Akkoro.app
cp -R build/Akkoro.app /Applications/Akkoro.app
rm -rf build/Akkoro.app
open /Applications/Akkoro.app
