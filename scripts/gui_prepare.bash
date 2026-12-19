#!/bin/bash

set -u
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)" || exit 1
cd "$root" || exit 1
selection="${1:?missing version or all}"
mapfile -t versions < shield-versions
# Keep the developer's worktrees and unexported commits out of the build.
mkdir -p .work || exit 1
stage="$(mktemp -d .work/gui-source.XXXXXXXX)" || exit 1
trap 'rm -rf -- "$stage"' EXIT
cp -R shield.bash shield-versions patches "$stage/" || exit 1
# Patch 0011 needs the base release's post-0009 translation blob for git am --3way.
# Replay the base first in the same mirror, even for a standalone 5.3.0 build.
for version in "${versions[@]}"; do
	[[ $selection == all || $selection == "$version" || $version == "${versions[0]}" ]] || continue
	expected="$(python3 -c 'import json, sys; print(json.load(open("gui_dependencies.json"))["sources"][sys.argv[1]])' "$version")" || exit 1
	bash "$stage/shield.bash" init "$version" || exit 1
	source_dir="$stage/.work/qbittorrent-$version"
	[[ "$(git -C "$source_dir" rev-parse "shield-base-$version")" == "$expected" ]] || {
		printf 'Unexpected upstream commit for %s\n' "$version" >&2
		exit 1
	}
	[[ $selection == all || $selection == "$version" ]] || continue
	archive="gui_source_$version.tar.gz"
	git -C "$source_dir" archive --prefix=source/ --format=tar.gz HEAD > ".work/$archive" || exit 1
	(cd .work && sha256sum "$archive" > "$archive.sha256") || exit 1
done
[[ -n ${archive:-} ]] || exit 1
