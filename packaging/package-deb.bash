#!/bin/bash
# shellcheck source=packaging/common.bash
source "$(dirname "${BASH_SOURCE[0]}")/common.bash" || exit 1
parse_args "$@"
map_arch deb
make_work
mkdir -p "$work/control" "$work/data/usr/bin" "$work/data/usr/lib/systemd/system" || fail 'Cannot stage package'
install -m 755 "$binary" "$work/data/usr/bin/$name" || fail 'Cannot install binary'
cat > "$work/control/control" << EOF
Package: $name
Version: $version-$revision
Architecture: $target_arch
Maintainer: qBittorrent-ShieldEdition contributors
Depends: bash, adduser, ca-certificates
Section: net
Priority: optional
Description: qBittorrent-ShieldEdition static headless client (libtorrent $libtorrent)
EOF
cat > "$work/data/usr/lib/systemd/system/$name.service" << EOF
[Unit]
Description=qBittorrent-ShieldEdition (libtorrent $libtorrent)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$name
Group=$name
StateDirectory=$name
UMask=0002
ExecStart=/usr/bin/$name --confirm-legal-notice --profile=/var/lib/$name --webui-port=8080 --save-path=/var/lib/$name/downloads
TimeoutStopSec=120
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true

[Install]
WantedBy=multi-user.target
EOF
cat > "$work/control/postinst" << EOF
#!/bin/bash
case "\$1" in
	configure)
		getent group "$name" >/dev/null || addgroup --system "$name" || exit 1
		id "$name" >/dev/null 2>&1 || adduser --system --ingroup "$name" --home "/var/lib/$name" --no-create-home "$name" || exit 1
		install -d -o "$name" -g "$name" -m 750 "/var/lib/$name" "/var/lib/$name/downloads" || exit 1
		if [[ -d /run/systemd/system ]]; then systemctl daemon-reload || exit 1; fi
		;;
esac
exit 0
EOF
cat > "$work/control/prerm" << EOF
#!/bin/bash
case "\$1" in
	remove|deconfigure)
		if [[ -d /run/systemd/system ]]; then systemctl stop "$name.service" || exit 1; fi
		;;
esac
exit 0
EOF
cat > "$work/control/postrm" << 'EOF'
#!/bin/bash
if [[ -d /run/systemd/system ]]; then systemctl daemon-reload || exit 1; fi
exit 0
EOF
chmod 755 "$work/control/"{postinst,prerm,postrm} || fail 'Cannot set script permissions'
printf '2.0\n' > "$work/debian-binary"
tar --owner=0 --group=0 -C "$work/control" -czf "$work/control.tar.gz" . || fail 'Cannot archive control'
tar --owner=0 --group=0 -C "$work/data" -czf "$work/data.tar.gz" . || fail 'Cannot archive data'
command -v ar > /dev/null || fail 'ar is required'
(cd "$work" && ar r "$output/$stem.deb" debian-binary control.tar.gz data.tar.gz) || fail 'Cannot create deb'
printf '%s\n' "$output/$stem.deb"
