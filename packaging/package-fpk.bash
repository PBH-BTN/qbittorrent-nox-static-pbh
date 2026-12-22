#!/bin/bash
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || exit 1
# shellcheck source=packaging/common.bash
source "$here/common.bash" || exit 1
parse_args "$@"
map_arch fpk
command -v "$fnpack" > /dev/null || fail 'Official fnpack is required; use --fnpack PATH (see README)'
fnpack="$(command -v "$fnpack")"
fnpack="$(realpath "$fnpack")" || fail 'Cannot resolve fnpack'
make_work
mkdir -p "$work/project/app/bin" "$work/project/config" "$work/project/cmd" "$work/project/wizard" || fail 'Cannot stage FPK'
install -m 755 "$binary" "$work/project/app/bin/qbittorrent-nox" || fail 'Cannot install binary'
install -m 755 "$here/nas-service.bash" "$work/project/cmd/main" || fail 'Cannot install service'
for script in install_init install_callback upgrade_init upgrade_callback uninstall_init uninstall_callback config_init config_callback; do
	# No migration or destructive cleanup is needed; fnOS owns persistent data.
	printf '#!/bin/bash\n# Persistent data is managed by fnOS, not removed by this hook.\nexit 0\n' > "$work/project/cmd/$script" || fail 'Cannot create lifecycle script'
	chmod 755 "$work/project/cmd/$script" || fail 'Cannot set permissions'
done
printf '{"defaults":{"run-as":"package"},"username":"%s","groupname":"%s"}\n' "$name" "$name" > "$work/project/config/privilege"
printf '{"data-share":{"shares":[{"name":"%s/downloads"}]}}\n' "$name" > "$work/project/config/resource"
cat > "$work/project/manifest" << EOF
appname=$name
version=$version-$revision
display_name=qBittorrent-ShieldEdition LT$libtorrent
desc=Static qBittorrent-ShieldEdition with libtorrent $libtorrent
maintainer=qBittorrent-ShieldEdition contributors
source=thirdparty
platform=$target_arch
ctl_stop=true
service_port=8080
checkport=false
EOF
# Render the package's own simple shield icon without external imaging libraries.
python3 "$here/render-icon.py" "$work/project" || fail 'Cannot render package icons (python3 required)'
sign_args=(--nosign)
[[ $fpk_sign != yes ]] || sign_args=()
(cd "$work" && "$fnpack" build "${sign_args[@]}" --directory "$work/project") || fail 'Official fnpack build failed'
shopt -s nullglob
packages=("$work/"*.fpk "$work/project/"*.fpk)
((${#packages[@]} == 1)) || fail 'Expected exactly one fnpack output'
mv "${packages[0]}" "$output/$stem.fpk" || fail 'Cannot move FPK'
printf '%s\n' "$output/$stem.fpk"
