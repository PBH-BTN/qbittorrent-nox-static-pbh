#!/bin/sh
fail() {
	printf '%s\n' "$*" >&2
	exit 1
}
uid="${PUID:-1000}"
gid="${PGID:-1000}"
port="${WEBUI_PORT:-8080}"
for value in "$uid" "$gid" "$port"; do
	case "$value" in '' | *[!0-9]*) fail 'PUID, PGID and WEBUI_PORT must be numeric' ;; esac
done
[ "$uid" -gt 0 ] && [ "$gid" -gt 0 ] || fail 'PUID and PGID must be non-root'
[ "$port" -ge 1024 ] && [ "$port" -le 65535 ] || fail 'WEBUI_PORT must be 1024..65535'
umask "${UMASK:-002}" || exit 1
if [ "$(id -u)" = 0 ]; then
	mkdir -p /config /downloads || exit 1
	# Only adjust mount roots; never recursively chown existing downloads.
	chown "$uid:$gid" /config /downloads || exit 1
	exec su-exec "$uid:$gid" "$0" "$@"
fi
[ -w /config ] && [ -w /downloads ] || fail '/config and /downloads must be writable by the runtime user'
export HOME=/config
exec /usr/bin/qbittorrent-nox --confirm-legal-notice --profile=/config --webui-port="$port" --save-path=/downloads "$@"
