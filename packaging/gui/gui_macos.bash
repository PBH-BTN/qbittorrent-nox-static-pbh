#!/bin/bash

set -u
cd "$(dirname -- "${BASH_SOURCE[0]}")/../../.work" || exit 1
name="${1:?missing package name}"
app="image/qBittorrent-ShieldEdition.app"
mkdir image || exit 1
cp -R build/qbittorrent.app "$app" || exit 1
macdeployqt "$app" -no-strip || exit 1
# Only SQLite is used. The other Qt SQL drivers depend on external database clients.
drivers="$app/Contents/PlugIns/sqldrivers"
[[ -f "$drivers/libqsqlite.dylib" ]] || exit 1
find "$drivers" -type f -name '*.dylib' ! -name libqsqlite.dylib -delete || exit 1
xattr -cr "$app" || exit 1
codesign --force --deep --sign - "$app" || exit 1
codesign --verify --deep --strict "$app" || exit 1
ln -s /Applications image/Applications || exit 1
dmg="packages/$name.dmg"
hdiutil create -fs HFS+ -srcfolder image -volname qBittorrent-ShieldEdition "$dmg" || exit 1
hdiutil verify "$dmg" || exit 1
hdiutil attach -readonly -nobrowse -mountpoint "$PWD/mounted" "$dmg" || exit 1
trap 'hdiutil detach "$PWD/mounted"' EXIT
binary="mounted/qBittorrent-ShieldEdition.app/Contents/MacOS/qbittorrent"
lipo "$binary" -verify_arch "$(uname -m)" || exit 1
python3 ../tests/gui_smoke.py "$binary" || exit 1
