#!/bin/bash
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || exit 1
# shellcheck source=packaging/common.bash
source "$here/common.bash" || exit 1
parse_args "$@"
IFS=, read -r -a selected <<< "$formats"
((${#selected[@]})) || fail 'No formats selected'
# Preflight every requested mapping before producing partial results.
for format in "${selected[@]}"; do
	case "$format" in deb | spk | fpk | docker) map_arch "$format" ;; *) fail "Unknown format: $format" ;; esac
done
for format in "${selected[@]}"; do
	bash "$here/package-$format.bash" "$@" || exit 1
done
