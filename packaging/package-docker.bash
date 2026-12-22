#!/bin/bash
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || exit 1
# shellcheck source=packaging/common.bash
source "$here/common.bash" || exit 1
parse_args "$@"
map_arch docker
command -v docker > /dev/null || fail 'Docker is required'
make_work
install -m 755 "$binary" "$work/qbittorrent-nox" || fail 'Cannot stage binary'
cp "$here/Dockerfile" "$here/docker-entrypoint.sh" "$work/" || fail 'Cannot stage Docker context'
tag_version="${version//+/_plus_}"
tag_version="${tag_version//\~/_tilde_}"
tag="qbittorrent-shield:lt${libtorrent}-${tag_version}-${revision}-${arch}"
docker build --load --platform "$target_arch" --build-arg "BASE_IMAGE=$docker_base" -t "$tag" "$work" || fail 'Docker build failed'
if [[ $docker_load == yes ]]; then
	printf 'Loaded local image: %s\n' "$tag"
else
	docker save -o "$output/$stem.docker.tar" "$tag" || fail 'Cannot export Docker image'
	printf '%s\n' "$output/$stem.docker.tar"
fi
