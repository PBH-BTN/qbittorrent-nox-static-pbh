#!/bin/bash

set -u
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
fixture_root="${SHIELD_TEST_TMPDIR:-${repo}/.work/tests}"
mkdir -p -- "$fixture_root" || exit 1
fixture="$(mktemp -d "${fixture_root}/shield-static-modules.XXXXXXXX")" || exit 1
printf 'Fixture and logs: %s\n' "$fixture"
exec > >(tee "${fixture}/test.log") 2>&1
project="${fixture}/project"
mkdir -p -- "${project}/scripts" "${project}/patches/shield/common" || exit 1
cp -- "${repo}/scripts/build-static.bash" "${project}/scripts/" || exit 1
cp -- "${repo}/shield-versions" "${repo}/shield-architectures" "$project/" || exit 1
printf 'fixture patch\n' > "${project}/patches/shield/common/feature.patch"
export SHIELD_SELECTION_SOURCE="${repo}/qbt-nox-static.bash"
cat > "${project}/qbt-nox-static.bash" << 'EOF'
#!/bin/bash
# Only selection is real; no downloads, compilers or Docker are invoked.
fail() { printf 'FAKE BUILD FAIL: %s\n' "$*" >&2; exit 1; }
[[ $qbt_qbittorrent_tag == "release-${SHIELD_EXPECT_VERSION}" ]] || fail "qbt tag"
[[ $qbt_cross_name == "$SHIELD_EXPECT_ARCH" ]] || fail "arch"
[[ $qbt_with_qemu == yes && $qbt_skip_icu == yes && $qbt_qt_version == 6 ]] || fail "Qt host strategy"
expected_tag=v2.0.16
[[ $qbt_libtorrent_version == 1.2 ]] && expected_tag=v1.2.20
[[ $qbt_libtorrent_tag == "$expected_tag" ]] || fail "LT tag"
[[ $* == "$1 -qt release-${SHIELD_EXPECT_VERSION} -lt ${expected_tag} -ma ${SHIELD_EXPECT_ARCH}" ]] || fail "CLI arguments"
mkdir -p -- "$qbt_build_dir" || exit 1
log="${qbt_build_dir}/calls.log"
case "$1" in
	bootstrap_deps | -bs-a) printf '%s\n' "$1" >> "$log"; exit 0 ;;
esac
declare -A qbt_modules_install=() qbt_modules_delete=() qbt_activated_modules=() skip_modules=()
declare -a qbt_modules_order=() qbt_modules_install_processed=() qbt_modules_selected_compare=()
# Use upstream declarations and the actual selection functions, not the display list.
eval "$(sed -n '/qbt_modules_install\["all"\]/,/qbt_modules_install\["qbittorrent"\]/p' "$SHIELD_SELECTION_SOURCE")"
# shellcheck disable=SC1090
source <(sed -n '/^_sort_modules() {/,/^}/p; /^_installation_modules() {/,/^}/p' "$SHIELD_SELECTION_SOURCE")
qbt_modules_test=""
qbt_install_dir="$qbt_build_dir"
PKG_CONFIG_PATH="${qbt_build_dir}/pkgconfig"
qbt_python_version=3
_installation_modules "$1" > "${qbt_build_dir}/selection-${1}.log" || fail "selector"
[[ ${qbt_modules_install_processed[*]} == "$1" ]] || fail "selection is not positional-only"
printf 'Real selector: %s -> %s\n' "$1" "${qbt_modules_install_processed[*]}"
printf '%s\n' "${qbt_modules_install_processed[@]}" >> "$log"
if [[ $1 == qbittorrent ]]; then
	expected=$'bootstrap_deps\n-bs-a\nzlib'
	[[ $qbt_libtorrent_version == 1.2 ]] && expected+=$'\niconv'
	expected+=$'\nopenssl\nboost\nlibtorrent\nqtbase\nqttools\nqbittorrent'
	[[ $(cat "$log") == "$expected" ]] || fail "dependency order"
	printf 'fixture binary %s\n' "$qbt_libtorrent_version" > "${qbt_build_dir}/completed/qbittorrent-nox"
fi
EOF
version="$(head -n 1 "${project}/shield-versions")"
# Test the module graph against a native target without requiring binfmt.
arch="$(uname -m)"
printf '%s\n' "$arch" > "${project}/shield-architectures"
export SHIELD_EXPECT_VERSION="$version" SHIELD_EXPECT_ARCH="$arch"
failed=0
for lt in 1.2 2.0; do
	bash "${project}/scripts/build-static.bash" --inside --version "$version" --arch "$arch" --libtorrent "$lt"
	code=$?
	printf 'LT%s wrapper exit=%s\n' "$lt" "$code"
	if [[ $code -ne 0 ]] || ! cmp -s -- \
		"${project}/.work/static/${version}-lt${lt}-${arch}/completed/qbittorrent-nox" \
		"${project}/dist/${version}/lt${lt}/${arch}/qbittorrent-nox"; then
		printf 'FAIL: LT%s complete module graph/output missing\n' "$lt" >&2
		failed=1
	fi
done
((failed == 0)) || exit 1
printf 'PASS: LT1/LT2 explicit modules, real upstream selector, tags and copied artifacts\n'
