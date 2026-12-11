#!/bin/bash
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || exit 1
# shellcheck source=packaging/common.bash
source "$here/common.bash" || exit 1
parse_args "$@"
map_arch spk
[[ $version =~ ^[0-9]+(\.[0-9]+){1,3}$ ]] || fail 'Synology requires numeric dotted --version'
make_work
mkdir -p "$work/payload/bin" "$work/spk/scripts" "$work/spk/conf" || fail 'Cannot stage SPK'
install -m 755 "$binary" "$work/payload/bin/qbittorrent-nox" || fail 'Cannot install binary'
install -m 755 "$here/nas-service.bash" "$work/spk/scripts/start-stop-status" || fail 'Cannot install service'
for script in preinst postinst preuninst postuninst preupgrade postupgrade; do
	printf '#!/bin/bash\nexit 0\n' > "$work/spk/scripts/$script" || fail 'Cannot create lifecycle script'
	chmod 755 "$work/spk/scripts/$script" || fail 'Cannot set permissions'
done
printf '{"defaults":{"run-as":"package"},"username":"%s","groupname":"%s"}\n' "$name" "$name" > "$work/spk/conf/privilege"
cat > "$work/spk/INFO" << EOF
package="$name"
displayname="qBittorrent-ShieldEdition LT$libtorrent"
version="$version-$revision"
description="Static qBittorrent-ShieldEdition with libtorrent $libtorrent. WebUI port 8080; grant download folder access to the package system user."
arch="$target_arch"
os_min_ver="7.0-40000"
maintainer="qBittorrent-ShieldEdition contributors"
thirdparty="yes"
startable="yes"
silent_install="yes"
silent_upgrade="yes"
silent_uninstall="yes"
EOF
tar --owner=0 --group=0 -C "$work/payload" -czf "$work/spk/package.tgz" . || fail 'Cannot archive payload'
tar --owner=0 --group=0 -C "$work/spk" -cf "$output/$stem.spk" . || fail 'Cannot archive SPK'
printf '%s\n' "$output/$stem.spk"
