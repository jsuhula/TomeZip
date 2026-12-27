#!/bin/bash
set -e
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$DIR"

export TMPDIR=/tmp
export CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache
export SWIFTPM_MODULECACHE_OVERRIDE=/tmp/swiftpm-module-cache

if [ ! -f "Resources/AppIcon.icns" ]; then
    echo "==> Generando icono oficial TomeZip Retina..."
    swift -module-cache-path /tmp/clang-module-cache scripts/generate_icon.swift
    iconutil -c icns AppIcon.iconset -o Resources/AppIcon.icns
fi

echo "==> Compilando TomeZip en modo Release..."
swift build --disable-sandbox -c release --scratch-path .build -Xcc -fmodules-cache-path=/tmp/clang-module-cache -Xswiftc -module-cache-path -Xswiftc /tmp/clang-module-cache

echo "==> Cerrando instancias previas en segundo plano (si existen)..."
killall TomeZipApp 2>/dev/null || true
killall MacRARApp 2>/dev/null || true

echo "==> Empaquetando TomeZip.app..."
rm -rf TomeZip.app
mkdir -p TomeZip.app/Contents/MacOS TomeZip.app/Contents/Resources TomeZip.app/Contents/Resources/bin
cp .build/release/TomeZipApp TomeZip.app/Contents/MacOS/TomeZipApp
cp Resources/Info.plist TomeZip.app/Contents/Info.plist
cp Resources/AppIcon.icns TomeZip.app/Contents/Resources/AppIcon.icns
cp Resources/AppIcon.png TomeZip.app/Contents/Resources/AppIcon.png
chmod +x TomeZip.app/Contents/MacOS/TomeZipApp

# Incrustar binario standalone 7zz si está instalado vía Homebrew
SEVENZZ_BIN=$(ls /opt/homebrew/Cellar/sevenzip/*/libexec/7zz /usr/local/Cellar/sevenzip/*/libexec/7zz 2>/dev/null | head -n 1 || true)
if [ -n "$SEVENZZ_BIN" ] && [ -f "$SEVENZZ_BIN" ]; then
    echo "==> Incrustando motor 7zz standalone en TomeZip.app..."
    cp "$SEVENZZ_BIN" TomeZip.app/Contents/Resources/bin/7zz
    chmod +x TomeZip.app/Contents/Resources/bin/7zz
    codesign -s - --force TomeZip.app/Contents/Resources/bin/7zz 2>/dev/null || true
fi

echo "==> Optimizando binario..."
strip -x TomeZip.app/Contents/MacOS/TomeZipApp 2>/dev/null || true

echo "==> Firmando ad-hoc..."
codesign -s - --force TomeZip.app

echo "==> Refrescando LaunchServices..."
touch TomeZip.app
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f TomeZip.app 2>/dev/null || true

echo "==> ¡Listo! TomeZip.app generado en $DIR/TomeZip.app"
