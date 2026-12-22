#!/bin/bash
set -u
set -o pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)" || exit 1
work="${1:?Usage: smoke.bash OUTPUT_DIRECTORY [OFFICIAL_FNPACK_PATH]}"
mkdir -p "$work" || exit 1
work="$(realpath "$work")" || exit 1
[[ "$(uname -m)" == x86_64 ]] || {
	printf '%s\n' 'This native smoke fixture requires x86_64.' >&2
	exit 1
}

run() {
	local status
	printf 'COMMAND:'
	printf ' %q' "$@"
	printf '\n'
	"$@"
	status="$?"
	printf 'EXIT: %s\n' "$status"
	((status == 0)) || exit "$status"
}

expect() {
	local expected="$1" status
	shift
	printf 'EXPECT_EXIT: %s COMMAND:' "$expected"
	printf ' %q' "$@"
	printf '\n'
	"$@"
	status="$?"
	printf 'EXIT: %s\n' "$status"
	[[ $status == "$expected" ]] || exit 1
}

cleanup() {
	if [[ -n ${nas_target:-} ]]; then
		TRIM_APPDEST="$nas_target" TRIM_PKGVAR="$work/state" TRIM_DATA_SHARE_PATHS="$work/downloads" \
			bash "$here/nas-service.bash" stop
	fi
	if [[ -n ${synostate:-} ]]; then
		SYNOPKG_PKGDEST="$nas_target" SYNOPKG_PKGVAR="$synostate" bash "$here/nas-service.bash" stop
	fi
	if [[ -n ${container:-} ]]; then docker rm -f "$container" > /dev/null 2>&1; fi
}
trap cleanup EXIT
run gcc -static -O2 -Wall -Wextra -o "$work/probe" "$here/tests/probe.c"
run "$work/probe" --version
run gcc -O2 -o "$work/dynamic-probe" "$here/tests/probe.c"
expect 1 bash "$here/package-deb.bash" --binary "$work/dynamic-probe" --version 1.0.0 --arch x86_64 --libtorrent 2 --output "$work/rejected"
expect 1 bash "$here/package-deb.bash" --binary "$work/probe" --version 1.0.0 --arch aarch64 --libtorrent 2 --output "$work/rejected"
# The child shell expands its own positional parameter.
# shellcheck disable=SC2016
expect 1 bash -c 'source "$1/common.bash"; arch=armv7; map_arch spk' bash "$here"
# shellcheck disable=SC2016
expect 1 bash -c 'source "$1/common.bash"; arch=mips64; map_arch deb' bash "$here"
formats=deb,spk
extra=()
if [[ -n ${2:-} ]]; then
	formats+=,fpk
	extra=(--fnpack "$2")
fi
if [[ ${RUN_DOCKER:-0} == 1 ]]; then formats+=,docker; fi
args=(--binary "$work/probe" --version 1.0.0 --arch x86_64 --libtorrent 2.0 --output "$work/out")
run bash "$here/package-all.bash" "${args[@]}" --formats "$formats" "${extra[@]}"
stem=qbittorrent-shield-lt2_1.0.0-1_x86_64
run mkdir -p "$work/deb" "$work/spk" "$work/payload"
run ar t "$work/out/$stem.deb"
# Extract the ar members separately to avoid hiding producer errors in pipelines.
ar p "$work/out/$stem.deb" control.tar.gz > "$work/control.tar.gz" || exit 1
ar p "$work/out/$stem.deb" data.tar.gz > "$work/data.tar.gz" || exit 1
run tar -xzf "$work/control.tar.gz" -C "$work/deb"
run tar -xzf "$work/data.tar.gz" -C "$work/deb"
run grep -Fx 'Architecture: amd64' "$work/deb/control"
run cmp "$work/probe" "$work/deb/usr/bin/qbittorrent-shield-lt2"
for script in postinst prerm postrm; do
	run bash -n "$work/deb/$script"
done
run tar -xf "$work/out/$stem.spk" -C "$work/spk"
run grep -Fx 'arch="x86_64"' "$work/spk/INFO"
run grep -F '"run-as":"package"' "$work/spk/conf/privilege"
run tar -xzf "$work/spk/package.tgz" -C "$work/payload"
run cmp "$work/probe" "$work/payload/bin/qbittorrent-nox"
nas_target="$work/payload"
run mkdir -p "$work/state" "$work/downloads"
printf '18080\n' > "$work/state/webui-port" || exit 1
run env TRIM_APPDEST="$nas_target" TRIM_PKGVAR="$work/state" TRIM_DATA_SHARE_PATHS="$work/downloads" \
	bash "$work/spk/scripts/start-stop-status" start
run curl --fail --silent http://127.0.0.1:18080/
run env TRIM_APPDEST="$nas_target" TRIM_PKGVAR="$work/state" TRIM_DATA_SHARE_PATHS="$work/downloads" \
	bash "$work/spk/scripts/start-stop-status" start
: > "$work/state/webui-port"
expect 1 env TRIM_APPDEST="$nas_target" TRIM_PKGVAR="$work/state" TRIM_DATA_SHARE_PATHS="$work/downloads" \
	bash "$work/spk/scripts/start-stop-status" start
run env TRIM_APPDEST="$nas_target" TRIM_PKGVAR="$work/state" TRIM_DATA_SHARE_PATHS="$work/downloads" \
	bash "$work/spk/scripts/start-stop-status" status
run env TRIM_APPDEST="$nas_target" TRIM_PKGVAR="$work/state" TRIM_DATA_SHARE_PATHS="$work/downloads" \
	bash "$work/spk/scripts/start-stop-status" stop
run test -s "$work/state/identity"
expect 3 env TRIM_APPDEST="$nas_target" TRIM_PKGVAR="$work/state" TRIM_DATA_SHARE_PATHS="$work/downloads" \
	bash "$work/spk/scripts/start-stop-status" status
synostate="$work/synostate"
run mkdir -p "$synostate"
printf '18081\n' > "$synostate/webui-port" || exit 1
run env SYNOPKG_PKGDEST="$nas_target" SYNOPKG_PKGVAR="$synostate" bash "$work/spk/scripts/start-stop-status" start
run curl --fail --silent http://127.0.0.1:18081/
run env SYNOPKG_PKGDEST="$nas_target" SYNOPKG_PKGVAR="$synostate" bash "$work/spk/scripts/start-stop-status" stop
run test -s "$synostate/identity"
run bash "$here/package-deb.bash" --binary "$work/probe" --version 1.0.0 --arch x86_64 --libtorrent 1.2 --output "$work/lt1"
run test -s "$work/lt1/qbittorrent-shield-lt1_1.0.0-1_x86_64.deb"
if [[ -n ${2:-} ]]; then
	run mkdir -p "$work/fpk" "$work/fpk-payload"
	run tar -xf "$work/out/$stem.fpk" -C "$work/fpk"
	run grep -Ex 'platform[[:space:]]*=[[:space:]]*x86' "$work/fpk/manifest"
	run grep -F '"run-as":"package"' "$work/fpk/config/privilege"
	run tar -xzf "$work/fpk/app.tgz" -C "$work/fpk-payload"
	run cmp "$work/probe" "$work/fpk-payload/bin/qbittorrent-nox"
	run cmp "$here/nas-service.bash" "$work/fpk/cmd/main"
fi
if [[ ${RUN_DOCKER:-0} == 1 ]]; then
	run docker run --rm -v "$work/out:/packages:ro" debian:trixie bash -c '
		apt-get update && apt-get install -y --no-install-recommends adduser ca-certificates || exit 1
		dpkg-deb --info /packages/'"$stem"'.deb || exit 1
		dpkg -i /packages/'"$stem"'.deb || exit 1
		id qbittorrent-shield-lt2 || exit 1
		test "$(id -u qbittorrent-shield-lt2)" -gt 0 || exit 1
		printf "retained\n" > /var/lib/qbittorrent-shield-lt2/upgrade-check || exit 1
		dpkg -i /packages/'"$stem"'.deb || exit 1
		dpkg -r qbittorrent-shield-lt2 || exit 1
		grep -Fx retained /var/lib/qbittorrent-shield-lt2/upgrade-check'
	run test -s "$work/out/$stem.docker.tar"
	run mkdir -p "$work/config" "$work/docker-downloads"
	container="shield-packaging-smoke-$$"
	run docker run -d --name "$container" -e PUID=1234 -e PGID=2345 \
		-v "$work/config:/config" -v "$work/docker-downloads:/downloads" \
		qbittorrent-shield:lt2-1.0.0-1-x86_64
	run docker exec "$container" sh -c 'for n in 1 2 3 4 5; do test -s /config/identity && exit 0; sleep 1; done; exit 1'
	run docker exec "$container" sh -c 'for n in 1 2 3 4 5; do wget -T 2 -qO- http://127.0.0.1:8080/ && exit 0; sleep 1; done; exit 1'
	run docker exec "$container" grep -Fx 'uid=1234 gid=2345' /config/identity
	run docker exec "$container" sh -c 'test "$(awk "/^Uid:/{print \$2}" /proc/1/status)" = 1234'
	run docker stop -t 10 "$container"
	run docker start "$container"
	run docker exec "$container" sh -c 'for n in 1 2 3 4 5; do test "$(wc -l < /config/identity)" -ge 2 && exit 0; sleep 1; done; exit 1'
	run docker stop -t 10 "$container"
	run docker inspect --format '{{.State.ExitCode}}' "$container"
	run test "$(docker inspect --format '{{.State.ExitCode}}' "$container")" = 0
	run docker rm "$container"
	container=''
fi
printf '%s\n' 'PASS: payloads, metadata, NAS lifecycle, and enabled container checks.'
