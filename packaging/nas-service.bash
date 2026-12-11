#!/bin/bash
# Both NAS managers execute this script as the dedicated package user.
if [[ -n ${TRIM_APPDEST:-} ]]; then
	target="$TRIM_APPDEST"
	state="${TRIM_PKGVAR:?}"
	downloads="${TRIM_DATA_SHARE_PATHS%%:*}"
	[[ -n $downloads ]] || downloads="$state/downloads"
else
	target="${SYNOPKG_PKGDEST:?}"
	state="${SYNOPKG_PKGVAR:?}"
	downloads="$state/downloads"
fi
pidfile="$state/qbittorrent.pid"
port=8080
[[ ! -f "$state/webui-port" ]] || read -r port < "$state/webui-port"
[[ $port =~ ^[0-9]+$ && $port -ge 1024 && $port -le 65535 ]] || exit 1

running() {
	local pid expected actual
	[[ -r $pidfile ]] || return 1
	read -r pid < "$pidfile" || return 1
	[[ $pid =~ ^[0-9]+$ ]] || return 1
	expected="$(readlink -f "$target/bin/qbittorrent-nox")" || return 1
	actual="$(readlink -f "/proc/$pid/exe")" || return 1
	[[ $actual == "$expected" ]] && kill -0 "$pid" 2> /dev/null
}

start_error() {
	local message="$1"
	printf '%s\n' "$message" >&2
	if [[ -n ${TRIM_TEMP_LOGFILE:-${SYNOPKG_TEMP_LOGFILE:-}} ]]; then
		printf '%s\n' "$message" > "${TRIM_TEMP_LOGFILE:-$SYNOPKG_TEMP_LOGFILE}"
	fi
	exit 1
}

case "${1:-}" in
	start)
		running && exit 0
		if (exec 3<> "/dev/tcp/127.0.0.1/$port") 2> /dev/null; then
			start_error "WebUI port $port is already in use; stop the conflicting service first."
		fi
		mkdir -p "$state" "$downloads" || exit 1
		umask 002
		"$target/bin/qbittorrent-nox" --confirm-legal-notice --profile="$state" --webui-port="$port" --save-path="$downloads" >> "$state/qbittorrent.log" 2>&1 &
		printf '%s\n' "$!" > "$pidfile" || exit 1
		for ((attempt = 0; attempt < 30; attempt++)); do
			running || break
			if (exec 3<> "/dev/tcp/127.0.0.1/$port") 2> /dev/null; then exit 0; fi
			sleep 1
		done
		if running; then
			read -r pid < "$pidfile"
			kill -TERM "$pid" || exit 1
		fi
		start_error 'WebUI did not become ready; inspect qbittorrent.log in the package data directory.'
		;;
	stop)
		if running; then
			read -r pid < "$pidfile"
			kill -TERM "$pid" || exit 1
			for ((attempt = 0; attempt < 120; attempt++)); do
				running || break
				sleep 1
			done
			running && exit 1
		fi
		rm -f "$pidfile" || exit 1
		;;
	status)
		running && exit 0
		exit 3
		;;
	*) exit 1 ;;
esac
