#!/bin/bash

set -u
set -o pipefail

repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
fixture_root="${SHIELD_TEST_TMPDIR:-${repo}/.work/tests}"
mkdir -p "$fixture_root" || exit 1
fixture="$(mktemp -d "${fixture_root}/shield-workflow.XXXXXX")" || exit 1
printf 'Fixture and logs: %s\n' "$fixture"
exec > >(tee "${fixture}/test.log") 2>&1

fail() {
	printf 'FAIL: %s\n' "$*" >&2
	exit 1
}

run() {
	"$@" || fail "command failed: $*"
}

reject() {
	if "$@"; then
		fail "unexpected success: $*"
	fi
}

upstream="${fixture}/upstream"
project="${fixture}/project"
run mkdir -p "$upstream" "${project}/patches/shield/common"
run cp "${repo}/shield.bash" "${repo}/shield-versions" "$project/"
run git init -q "$upstream"
run git -C "$upstream" config user.name Fixture
run git -C "$upstream" config user.email fixture@localhost
printf 'base\n' > "${upstream}/feature.txt"
run git -C "$upstream" add .
run git -C "$upstream" commit -qm base
run git -C "$upstream" tag release-5.3.0
printf '5.3.1\n' > "${upstream}/version.txt"
run git -C "$upstream" add .
run git -C "$upstream" commit -qm version
run git -C "$upstream" tag release-5.3.1
printf 'first\n' > "${upstream}/feature.txt"
printf 'one\n' > "${upstream}/extra.txt"
run git -C "$upstream" add .
run git -C "$upstream" commit -qm first-feature
run git -C "$upstream" format-patch -1 --stdout --no-signature > "${project}/patches/shield/common/0010-first.patch"
printf 'second\n' > "${upstream}/feature.txt"
run git -C "$upstream" commit -qam second-feature
run git -C "$upstream" format-patch -1 --stdout --no-signature > "${project}/patches/shield/common/0030-second.patch"

export SHIELD_UPSTREAM_REPO="$upstream"
shield() {
	bash "${project}/shield.bash" "$@"
}

run shield check-patches
run shield init 5.3.1
run shield init release-5.3.0
wt="${project}/.work/qbittorrent-5.3.1"
[[ $(cat "${wt}/feature.txt") == second ]] || fail "patch contents"
printf 'dirty\n' >> "${wt}/extra.txt"
reject shield apply 5.3.1
reject shield init 5.3.1
[[ $(tail -n 1 "${wt}/extra.txt") == dirty ]] || fail "dirty tracked file lost"
run git -C "$wt" restore extra.txt
printf 'untracked\n' > "${wt}/untracked.txt"
reject shield apply 5.3.1
run git -C "$wt" add untracked.txt
run git -C "$wt" commit -qm third-feature
head="$(git -C "$wt" rev-parse HEAD)"
reject shield init 5.3.1
[[ $(git -C "$wt" rev-parse HEAD) == "$head" ]] || fail "unexported commit lost"
reject shield rebuild 5.3.1 --target ../../escape
run shield rebuild 5.3.1
[[ $(find "${project}/patches/shield/common" -name '*.patch' | wc -l) -eq 3 ]] || fail "multi-file export"
run shield apply 5.3.1
[[ $(cat "${wt}/untracked.txt") == untracked ]] || fail "export/reapply"
run git -C "$wt" checkout -qb other-work
reject shield apply 5.3.1
run git -C "$wt" checkout -q shield-work-5.3.1
run shield check-patches

# Load only the functions; never execute the real build script.
# shellcheck disable=SC1091
source "${project}/shield.bash"
# Keep the fixture path explicit; the dynamic source is not followed by ShellCheck.
patches_root="${project}/patches/shield"
printf 'intermediate\n' > "${upstream}/middle.txt"
run git -C "$upstream" add .
run git -C "$upstream" commit -qm middle
run git -C "$upstream" format-patch -1 --stdout --no-signature > "${fixture}/middle.patch"
for build in qbt-nox-static.bash qbittorrent-nox-static.sh; do
	# shellcheck disable=SC1090
	source <(sed -n '/^_resolve_shield_patches_root() {/,/^_download() {/p' "${repo}/${build}" | sed '$d')
	run mkdir -p "${patches_root}/5.3.0"
	run cp "${patches_root}/common/0002-second-feature.patch" "${patches_root}/5.3.0/0002-second-feature.patch"
	run cp "${fixture}/middle.patch" "${patches_root}/5.3.0/0000-middle.patch"
	manager_selection="$(collect_patches 5.3.0)"
	build_selection="$(_collect_shield_patches "$patches_root" 5.3.0)"
	[[ $manager_selection == "$build_selection" ]] || fail "selection mismatch: ${build}"
	[[ ${manager_selection%%$'\n'*} == */0000-middle.patch ]] || fail "not globally sorted"
	[[ $(printf '%s\n' "$manager_selection" | grep -c '0002-second-feature.patch') -eq 1 ]] || fail "override duplicated"
	[[ $manager_selection == *'/5.3.0/0002-second-feature.patch'* ]] || fail "version override not selected"
	run shield check-patches
	reject shield rebuild 5.3.1
	run shield rebuild 5.3.0 --target 5.3.0
	[[ -f "${patches_root}/5.3.0/.complete-series" ]] || fail "complete-series marker"
	[[ $(collect_patches 5.3.0 | wc -l) -eq 2 ]] || fail "common duplicated with complete series"
	run shield apply 5.3.0
	run shield check-patches

	source_dir="${fixture}/source-${build}"
	run mkdir -p "$source_dir"
	run git -C "$upstream" archive release-5.3.1 | tar -x -C "$source_dir"
	# Simulate a renamed/re-exported local series alongside stale install patches.
	qbt_install_dir="${fixture}/install-${build}"
	run mkdir -p "${qbt_install_dir}/patches/shield/common"
	run cp "${fixture}/middle.patch" "${qbt_install_dir}/patches/shield/common/obsolete.patch"
	script_parent_path="$project"
	[[ $(_resolve_shield_patches_root) == "${project}/patches/shield" ]] || fail "stale install cache took priority"
	# Variables consumed by the dynamically loaded build functions.
	# shellcheck disable=SC2034
	qbt_dl_folder_path="$source_dir"
	# shellcheck disable=SC2034
	qbt_patches_url=""
	# shellcheck disable=SC2034
	declare -A app_version=([qbittorrent]=5.3.1)
	# shellcheck disable=SC2034
	unicode_green_circle='' color_cyan_light='' color_end='' unicode_red_circle=''
	run _apply_shield_patches
	[[ $(cat "${source_dir}/untracked.txt") == untracked ]] || fail "non-git build apply"
	[[ $(cat "${source_dir}/feature.txt") == second && $(cat "${source_dir}/extra.txt") == one ]] || fail "non-git patch contents"
	[[ ! -e "${source_dir}/middle.txt" ]] || fail "obsolete cached patch applied"
	reject _apply_shield_patches
	run _has_shield_patches
	git_source="${fixture}/git-source-${build}"
	run git -c advice.detachedHead=false clone -q --branch release-5.3.1 "$upstream" "$git_source"
	git_head="$(git -C "$git_source" rev-parse HEAD)"
	# The command-local discovery ceiling must still allow the source's own .git.
	# shellcheck disable=SC2034
	qbt_dl_folder_path="$git_source"
	run _apply_shield_patches
	[[ $(cat "${git_source}/feature.txt") == second && $(cat "${git_source}/untracked.txt") == untracked ]] || fail "git source patch contents"
	[[ $(git -C "$git_source" rev-parse HEAD) == "$git_head" ]] || fail "build created commits"
	# An empty local series must not fall back to stale install patches or a remote.
	script_parent_path="${fixture}/empty-local-${build}"
	run mkdir -p "${script_parent_path}/patches/shield/common"
	# shellcheck disable=SC2034
	qbt_patches_url="fixture/must-not-fetch"
	reject _apply_shield_patches
	reject _has_shield_patches
	script_parent_path="$project"
	# shellcheck disable=SC2034
	qbt_patches_url=""
	# Restore only the disposable fixture override directory for the next script.
	run rm -f "${patches_root}/5.3.0/"*.patch "${patches_root}/5.3.0/.complete-series"
done

reject shield init master
reject shield build --master
run mkdir -p "${fixture}/empty/patches/shield/common"
run cp "${repo}/shield.bash" "${repo}/shield-versions" "${fixture}/empty/"
reject bash "${fixture}/empty/shield.bash" check-patches
# shellcheck disable=SC2034
qbt_install_dir="${fixture}/empty"
# shellcheck disable=SC2034
script_parent_path="${fixture}/empty"
reject _apply_shield_patches
reject _has_shield_patches
printf '#!/bin/bash\nexit 23\n' > "${project}/fake-build.bash"
run chmod +x "${project}/fake-build.bash"
shield build --script fake-build.bash
code=$?
[[ $code -eq 23 ]] || fail "build exit status ${code}, expected 23"
# A selected empty version override must not silently fall back to common.
run mkdir -p "${project}/patches/shield/5.3.1"
: > "${project}/patches/shield/5.3.1/0001-first-feature.patch"
reject shield check-patches
reject shield build --script fake-build.bash
reject bash "${fixture}/empty/shield.bash" build --script "${project}/fake-build.bash"
printf 'PASS: patch workflow, both build helpers, dirty/commit protection and failure propagation\n'
