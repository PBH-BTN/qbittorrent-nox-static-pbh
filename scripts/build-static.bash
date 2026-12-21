#!/bin/bash

# Run the same static build locally and in GitHub Actions.
set -u

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="$(cd -- "${script_dir}/.." && pwd)"

main() {
	local version="" arch="" libtorrent="" inside=no
	while (($# > 0)); do
		case "$1" in
			--version | --arch | --libtorrent)
				if (($# < 2)); then
					printf 'Missing value for %s\n' "$1" >&2
					return 1
				fi
				case "$1" in
					--version) version="$2" ;;
					--arch) arch="$2" ;;
					--libtorrent) libtorrent="$2" ;;
				esac
				shift 2
				;;
			--inside)
				inside=yes
				shift
				;;
			--help)
				printf '%s\n' 'Usage: scripts/build-static.bash --version VERSION --arch ARCH --libtorrent 1.2|2.0'
				return 0
				;;
			*)
				printf 'Unknown argument: %s\n' "$1" >&2
				return 1
				;;
		esac
	done

	if [[ ! -f "${repo_dir}/shield-versions" ]] || ! grep -Fxq -- "$version" "${repo_dir}/shield-versions"; then
		printf 'Unsupported qBittorrent version: %s\n' "$version" >&2
		return 1
	fi
	if ! grep -Fxq -- "$arch" "${repo_dir}/shield-architectures"; then
		printf 'Unsupported architecture: %s\n' "$arch" >&2
		return 1
	fi
	case "$libtorrent" in
		1.2 | 2.0) ;;
		*)
			printf 'Unsupported libtorrent series: %s\n' "$libtorrent" >&2
			return 1
			;;
	esac

	local emulator="$arch" host
	if [[ $inside == yes ]]; then
		host="$(uname -m)" || return 1
	else
		host="$(docker info --format '{{.Architecture}}')" || return 1
	fi
	case "$arch" in
		x86) emulator=i386 ;;
		armhf | armv7) emulator=arm ;;
		powerpc) emulator=ppc ;;
		ppc64el) emulator=ppc64le ;;
	esac
	local needs_qemu=no
	if [[ $host != "$emulator" && "$host/$arch" != x86_64/x86 ]]; then
		needs_qemu=yes
	fi

	if [[ $inside == no ]]; then
		if [[ -f "${repo_dir}/.qbt_env" ]]; then
			printf '%s\n' 'Move .qbt_env aside before using the reproducible container entrypoint; use shield.bash build for custom settings.' >&2
			return 1
		fi
		local -a docker_limits=()
		if [[ $needs_qemu == yes ]]; then
			docker_limits+=(-v /proc/sys/fs/binfmt_misc:/run/shield-binfmt:ro)
		fi
		if [[ -n ${SHIELD_CPUSET:-} ]]; then
			docker_limits+=(--cpuset-cpus "$SHIELD_CPUSET")
		fi
		local snapshot
		mkdir -p -- "${repo_dir}/.work/build-input" || return 1
		snapshot="$(mktemp -d "${repo_dir}/.work/build-input/${version}-lt${libtorrent}-${arch}.XXXXXXXX")" || return 1
		cp -- "${repo_dir}/qbt-nox-static.bash" "${snapshot}/qbt-nox-static.bash" || return 1
		cp -- "${BASH_SOURCE[0]}" "${snapshot}/build-static.bash" || return 1
		cp -R -- "${repo_dir}/patches" "${snapshot}/patches" || return 1
		printf 'Frozen build inputs: %s\n' "$snapshot"
		docker run --rm "${docker_limits[@]}" \
			-v "${repo_dir}:/workspace" -w /workspace \
			-v "${snapshot}/qbt-nox-static.bash:/workspace/qbt-nox-static.bash:ro" \
			-v "${snapshot}/build-static.bash:/workspace/scripts/build-static.bash:ro" \
			-v "${snapshot}/patches:/workspace/patches:ro" \
			alpine:3.23 sh -c \
			'apk add --no-cache bash && exec bash scripts/build-static.bash --inside "$@"' \
			-- --version "$version" --arch "$arch" --libtorrent "$libtorrent"
		return $?
	fi

	if [[ $needs_qemu == yes ]]; then
		local handler="/run/shield-binfmt/qemu-$emulator"
		if ! grep -qx enabled /run/shield-binfmt/status 2> /dev/null \
			|| ! grep -qx enabled "$handler" 2> /dev/null || ! grep -q '^flags: .*F' "$handler"; then
			printf 'Cross-build for %s requires qemu-%s registered with binfmt_misc (F flag) on the Docker host. See SHIELD.md.\n' "$arch" "$emulator" >&2
			return 1
		fi
	fi
	cd -- "$repo_dir" || return 1
	export qbt_build_dir=".work/static/${version}-lt${libtorrent}-${arch}"
	export qbt_qbittorrent_tag="release-${version}"
	export qbt_libtorrent_version="$libtorrent"
	local libtorrent_tag=v2.0.16
	[[ $libtorrent == 1.2 ]] && libtorrent_tag=v1.2.20
	export qbt_libtorrent_tag="$libtorrent_tag"
	export qbt_build_tool=cmake
	export qbt_qt_version=6
	export qbt_cross_name="$arch"
	export qbt_mcm_url=userdocs/musl-cross-make
	export qbt_workflow_files=no
	export qbt_skip_icu=yes
	export qbt_with_qemu=yes
	export qbt_linker_mold=yes
	export TMPDIR="${repo_dir}/${qbt_build_dir}/tmp"
	mkdir -p -- "$TMPDIR" || return 1
	mkdir -p -- "${repo_dir}/${qbt_build_dir}/patches" || return 1
	cp -R -- "${repo_dir}/patches/." "${repo_dir}/${qbt_build_dir}/patches/" || return 1

	local phase
	local -a build_args=(-qt "release-${version}" -lt "$libtorrent_tag" -ma "$arch")
	local -a phases=(bootstrap_deps -bs-a zlib)
	[[ $libtorrent != 1.2 ]] || phases+=(iconv)
	phases+=(openssl boost libtorrent qtbase qttools qbittorrent)
	# Upstream selects only positional modules; QEMU removes Qt host-deps modules.
	for phase in "${phases[@]}"; do
		bash qbt-nox-static.bash "$phase" "${build_args[@]}" || return 1
	done

	local output="${repo_dir}/dist/${version}/lt${libtorrent}/${arch}"
	mkdir -p -- "$output" || return 1
	cp -- "${repo_dir}/${qbt_build_dir}/completed/qbittorrent-nox" "$output/" || return 1
	printf 'Static binary: %s/qbittorrent-nox\n' "$output"
}

main "$@"
