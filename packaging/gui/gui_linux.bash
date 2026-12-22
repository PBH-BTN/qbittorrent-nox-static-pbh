#!/bin/bash

set -u
cd "$(dirname -- "${BASH_SOURCE[0]}")/../../.work" || exit 1
name="${1:?missing package name}"
version="${2:?missing version}"
arch="$(dpkg --print-architecture)" || exit 1
cmake --install build --prefix "$PWD/deb/usr" || exit 1
sed -Ei 's/^(Name(\[[^]]+\])?)=qBittorrent$/\1=qBittorrent-ShieldEdition/' \
	deb/usr/share/applications/org.qbittorrent.qBittorrent.desktop || exit 1
mkdir -p deb/DEBIAN debian || exit 1
touch debian/control || exit 1
depends="$(dpkg-shlibdeps -O deb/usr/bin/qbittorrent)" || exit 1
cat > deb/DEBIAN/control << EOF
Package: qbittorrent-shieldedition
Version: $version
Architecture: $arch
Maintainer: ShieldEdition <shield@localhost>
Section: net
Priority: optional
Conflicts: qbittorrent
Depends: ${depends#shlibs:Depends=}, qt6-qpa-plugins, libqt6sql6-sqlite, qt6-svg-plugins, libxcb-cursor0
Description: qBittorrent-ShieldEdition desktop client
EOF
dpkg-deb --root-owner-group --build deb "packages/$name.deb" || exit 1
mkdir -p AppDir/usr/lib || exit 1
cp -a deb/usr/. AppDir/usr/ || exit 1
cp AppDir/usr/share/applications/org.qbittorrent.qBittorrent.desktop AppDir/ || exit 1
cp AppDir/usr/share/icons/hicolor/scalable/apps/qbittorrent.svg AppDir/ || exit 1
plugins="$(qtpaths6 --query QT_INSTALL_PLUGINS)" || exit 1
for group in platforms imageformats iconengines xcbglintegrations tls; do
	cp -a "$plugins/$group" AppDir/usr/ || exit 1
done
mkdir -p AppDir/usr/sqldrivers || exit 1
cp "$plugins/sqldrivers/libqsqlite.so" AppDir/usr/sqldrivers/ || exit 1
printf '[Paths]\nPlugins=..\n' > AppDir/usr/bin/qt.conf || exit 1
# Keep the host C runtime, display server and graphics drivers.
ldd AppDir/usr/bin/qbittorrent AppDir/usr/*/*.so > libraries || exit 1
awk '/=> \// && $1 !~ /^lib(c|dl|m|pthread|resolv|rt|GL.*|EGL.*|drm|gbm|X.*)\.so/ {print $3}' libraries | sort -u > bundle || exit 1
while read -r library; do
	cp -L "$library" AppDir/usr/lib/ || exit 1
done < bundle
cat > AppDir/AppRun << 'EOF'
#!/bin/bash
base="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)" || exit 1
export LD_LIBRARY_PATH="$base/usr/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec "$base/usr/bin/qbittorrent" "$@"
EOF
chmod +x AppDir/AppRun || exit 1
mksquashfs AppDir filesystem.squashfs -noappend -all-root -no-progress || exit 1
cat runtime filesystem.squashfs > "packages/$name.AppImage" || exit 1
chmod +x "packages/$name.AppImage" || exit 1
dpkg-deb --extract "packages/$name.deb" extracted || exit 1
xvfb-run -a python3 ../tests/gui_smoke.py extracted/usr/bin/qbittorrent || exit 1
"packages/$name.AppImage" --appimage-extract > /dev/null || exit 1
xvfb-run -a python3 ../tests/gui_smoke.py squashfs-root/AppRun || exit 1
