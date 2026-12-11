#!/bin/bash

# Download the fixed official packer into a caller-selected tools directory.
set -u

main() {
	if (($# != 1)); then
		printf '%s\n' 'Usage: scripts/install-fnpack.bash TOOLS_DIRECTORY' >&2
		return 1
	fi
	local destination="$1" artifact checksum
	case "$(uname -m)" in
		x86_64)
			artifact=fnpack-1.3.4-linux-amd64
			checksum=f1c8579c161b4dea79cbe193343a32a52b238a77312c73ade7672880408a0269
			;;
		aarch64)
			artifact=fnpack-1.3.4-linux-arm
			checksum=443a8020576e415f753f1e9ef672ab168b00c9de8530f50d25fd8707797190ce
			;;
		*)
			printf '%s\n' 'fnpack requires a Linux x86_64 or aarch64 host.' >&2
			return 1
			;;
	esac
	mkdir -p -- "$destination" || return 1
	local download
	download="$(mktemp "${destination}/fnpack.XXXXXXXX")" || return 1
	if ! curl --fail --location --proto '=https' --tlsv1.2 \
		"https://static2.fnnas.com/fnpack/${artifact}" --output "$download"; then
		rm -f -- "$download"
		return 1
	fi
	if ! printf '%s  %s\n' "$checksum" "$download" | sha256sum --check; then
		rm -f -- "$download"
		return 1
	fi
	chmod +x -- "$download" || return 1
	mv -- "$download" "${destination}/fnpack" || return 1
	printf 'Installed verified fnpack 1.3.4: %s/fnpack\n' "$destination"
}

main "$@"
