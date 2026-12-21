#!/bin/bash
# This library deliberately exports parser/mapping results to its callers.
# shellcheck disable=SC2034

fail() {
	printf 'packaging: %s\n' "$*" >&2
	exit 1
}

parse_args() {
	binary='' version='' arch='' libtorrent='' output=dist fnpack="${FNPACK:-${FN_PACK:-fnpack}}"
	docker_base=alpine:3.23 docker_load=no formats=deb,spk,fpk,docker fpk_sign=no revision=1
	while (($#)); do
		case "$1" in
			--binary | --version | --arch | --libtorrent | --output | --fnpack | --docker-base | --formats | --revision)
				(($# >= 2)) || fail "Missing value for $1"
				case "$1" in
					--binary) binary="$2" ;;
					--version) version="$2" ;;
					--arch) arch="$2" ;;
					--libtorrent) libtorrent="$2" ;;
					--output) output="$2" ;;
					--fnpack) fnpack="$2" ;;
					--docker-base) docker_base="$2" ;;
					--formats) formats="$2" ;;
					--revision) revision="$2" ;;
				esac
				shift 2
				;;
			--load)
				docker_load=yes
				shift
				;;
			--fpk-sign)
				fpk_sign=yes
				shift
				;;
			--help)
				printf '%s\n' 'Usage: package-FORMAT.bash --binary FILE --version VERSION --arch ARCH --libtorrent 1|2 [--output DIR] [--revision N] [--fnpack PATH] [--fpk-sign] [--docker-base IMAGE] [--load] [--formats deb,spk,fpk,docker]'
				exit 0
				;;
			*) fail "Unknown argument: $1" ;;
		esac
	done
	[[ -f $binary && -x $binary ]] || fail '--binary must be an executable file'
	[[ $version =~ ^[0-9]+(\.[0-9]+){1,3}([~+.-][a-zA-Z0-9.]+)?$ ]] || fail 'Invalid --version'
	case "$libtorrent" in
		1 | 1.2) libtorrent=1 ;;
		2 | 2.0) libtorrent=2 ;;
		*) fail '--libtorrent must be 1, 1.2, 2 or 2.0' ;;
	esac
	[[ $revision =~ ^[1-9][0-9]*$ ]] || fail '--revision must be a positive integer'
	case "$arch" in
		x86 | x86_64 | armhf | armv7 | aarch64 | s390x | powerpc | ppc64el | mips | mipsel | mips64 | mips64el | riscv64 | loongarch64) ;;
		*) fail "Unsupported binary architecture: $arch" ;;
	esac
	binary="$(realpath "$binary")" || fail 'Cannot resolve binary'
	mkdir -p "$output" || fail 'Cannot create output directory'
	output="$(realpath "$output")" || fail 'Cannot resolve output directory'
	command -v readelf > /dev/null || fail 'readelf is required to validate static ELF input'
	local header segments dynamic machine
	header="$(LC_ALL=C readelf -h "$binary")" || fail 'Input is not ELF'
	segments="$(LC_ALL=C readelf -l "$binary")" || fail 'Cannot inspect ELF segments'
	dynamic="$(LC_ALL=C readelf -d "$binary")" || fail 'Cannot inspect ELF dynamic section'
	[[ $segments != *INTERP* && $dynamic != *NEEDED* ]] || fail 'Input must be fully static (no interpreter or shared dependencies)'
	machine="$(printf '%s\n' "$header" | sed -n 's/.*Machine: *//p')"
	case "$arch:$machine" in
		x86:*80386* | x86_64:*X86-64* | armhf:ARM | armv7:ARM | aarch64:AArch64 | s390x:*S/390* | powerpc:PowerPC | ppc64el:PowerPC64 | mips*:MIPS* | riscv64:*RISC-V* | loongarch64:LoongArch) ;;
		*) fail "ELF machine '$machine' does not match --arch $arch" ;;
	esac
	case "$arch" in
		x86 | armhf | armv7 | powerpc | mips | mipsel) [[ $header == *ELF32* ]] || fail 'Expected ELF32' ;;
		*) [[ $header == *ELF64* ]] || fail 'Expected ELF64' ;;
	esac
	case "$arch" in
		s390x | powerpc | mips | mips64) [[ $header == *"big endian"* ]] || fail 'Expected big-endian ELF' ;;
		*) [[ $header == *"little endian"* ]] || fail 'Expected little-endian ELF' ;;
	esac
	name="qbittorrent-shield-lt${libtorrent}"
	stem="${name}_${version}-${revision}_${arch}"
}

make_work() {
	work="$(mktemp -d "$output/.package.XXXXXXXX")" || fail 'Cannot create staging directory'
	trap 'rm -rf -- "$work"' EXIT
}

map_arch() {
	case "$1:$arch" in
		deb:x86) target_arch=i386 ;;
		deb:x86_64) target_arch=amd64 ;;
		deb:armv7) target_arch=armhf ;;
		deb:aarch64) target_arch=arm64 ;;
		deb:powerpc) target_arch=powerpc ;;
		deb:ppc64el) target_arch=ppc64el ;;
		deb:s390x | deb:mips | deb:mipsel | deb:mips64el | deb:riscv64) target_arch="$arch" ;;
		deb:loongarch64) target_arch=loong64 ;;
		spk:x86_64) target_arch=x86_64 ;;
		spk:aarch64) target_arch=armv8 ;;
		fpk:x86_64) target_arch=x86 ;;
		fpk:aarch64) target_arch=arm ;;
		docker:x86) target_arch=linux/386 ;;
		docker:x86_64) target_arch=linux/amd64 ;;
		docker:armhf) target_arch=linux/arm/v6 ;;
		docker:armv7) target_arch=linux/arm/v7 ;;
		docker:aarch64) target_arch=linux/arm64 ;;
		docker:ppc64el) target_arch=linux/ppc64le ;;
		docker:s390x) target_arch=linux/s390x ;;
		*) fail "$1 does not support architecture '$arch'; see packaging/README.md" ;;
	esac
}
