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
# Do not inherit user aliases, signing rules or other Git configuration.
export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL="${fixture}/gitconfig"
: > "$GIT_CONFIG_GLOBAL"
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

rebuild_from_source() (
	cd -- "$1" || exit 1
	shift
	git rebuild-patches "$@"
)

run shield check-patches
run shield checkout
wt="${project}/.work/qbittorrent-5.3.1"
visible="${project}/qbittorrent-5.3.1"
[[ -L $visible && $visible -ef $wt ]] || fail "default checkout link"
[[ $(cat "${visible}/feature.txt") == second && $(cat "${visible}/extra.txt") == one ]] || fail "checkout did not apply all patches"
head="$(git -C "$wt" rev-parse HEAD)"
run shield checkout release-5.3.1
[[ $(git -C "$wt" rev-parse HEAD) == "$head" ]] || fail "checkout reset existing worktree"
# A real directory at the convenient path belongs to the developer.
run mkdir "${project}/qbittorrent-5.3.0"
printf 'keep\n' > "${project}/qbittorrent-5.3.0/owner.txt"
reject shield checkout 5.3.0
[[ ! -L "${project}/qbittorrent-5.3.0" && $(cat "${project}/qbittorrent-5.3.0/owner.txt") == keep ]] || fail "checkout overwrote real directory"
run mv "${project}/qbittorrent-5.3.0" "${project}/preserved-directory"
run shield init 5.3.1
run shield init release-5.3.0
run shield checkout 5.3.0
[[ -L "${project}/qbittorrent-5.3.0" && "${project}/qbittorrent-5.3.0" -ef "${project}/.work/qbittorrent-5.3.0" ]] || fail "explicit checkout link"
run mkdir -p "${visible}/src/nested" "${project}/qbittorrent-5.3.0/src/nested"
[[ $(cat "${wt}/feature.txt") == second ]] || fail "patch contents"
head="$(git -C "$wt" rev-parse HEAD)"
printf 'dirty\n' >> "${wt}/extra.txt"
run shield checkout
[[ $(git -C "$wt" rev-parse HEAD) == "$head" ]] || fail "dirty checkout reset HEAD"
reject shield apply 5.3.1
reject shield init 5.3.1
reject shield rebuild 5.3.1
reject rebuild_from_source "${visible}/src/nested"
[[ $(tail -n 1 "${wt}/extra.txt") == dirty ]] || fail "dirty tracked file lost"
run git -C "$wt" restore extra.txt
printf 'untracked\n' > "${wt}/untracked.txt"
run shield checkout
[[ $(cat "${wt}/untracked.txt") == untracked ]] || fail "checkout removed untracked file"
reject shield apply 5.3.1
reject shield rebuild 5.3.1
reject rebuild_from_source "${visible}/src/nested"
run git -C "$wt" add untracked.txt
run git -C "$wt" commit -qm third-feature
head="$(git -C "$wt" rev-parse HEAD)"
tree="$(git -C "$wt" rev-parse 'HEAD^{tree}')"
run shield checkout 5.3.1
[[ $(git -C "$wt" rev-parse HEAD) == "$head" ]] || fail "checkout reset unexported commit"
reject shield init 5.3.1
[[ $(git -C "$wt" rev-parse HEAD) == "$head" ]] || fail "unexported commit lost"
reject shield rebuild 5.3.1 --target ../../escape
reject rebuild_from_source "${visible}/src/nested" --target ../../escape
reject rebuild_from_source "$visible" 5.3.0
run git -C "$wt" config format.coverLetter true
run git -C "$wt" config format.suffix .diff
run git -C "$wt" config diff.noprefix true
run git -C "$wt" commit --allow-empty -qm empty
reject shield rebuild 5.3.1
run git -C "$wt" reset --soft HEAD^
run rebuild_from_source "$visible"
run rebuild_from_source "${visible}/src/nested"
[[ $(find "${project}/patches/shield/common" -name '*.patch' | wc -l) -eq 3 ]] || fail "multi-file export"
run shield apply 5.3.1
[[ $(cat "${wt}/untracked.txt") == untracked ]] || fail "export/reapply"
[[ $(git -C "$wt" rev-parse 'HEAD^{tree}') == "$tree" ]] || fail "export/reapply tree mismatch"
# Queue a conflicting middle patch; --continue must also apply the tail.
run cp "${project}/patches/shield/common/0002-second-feature.patch" "${fixture}/second.patch"
run git -C "$upstream" checkout -q --detach release-5.3.1
printf 'conflicting\n' > "${upstream}/feature.txt"
run git -C "$upstream" commit -qam second-feature
run git -C "$upstream" format-patch -1 --stdout --no-signature > "${project}/patches/shield/common/0002-second-feature.patch"
run git -C "$upstream" checkout -q -
reject shield apply 5.3.1
reject shield checkout 5.3.1
[[ -n $(git -C "$wt" ls-files -u) ]] || fail "middle patch did not conflict"
[[ $(git -C "$wt" log -1 --format=%s) == first-feature && ! -e "${wt}/untracked.txt" ]] || fail "am did not stop before tail"
reject rebuild_from_source "${visible}/src/nested"
printf 'second\n' > "${wt}/feature.txt"
run git -C "$wt" add feature.txt
run git -C "$wt" am --continue
[[ ! -d $(git -C "$wt" rev-parse --git-path rebase-apply) ]] || fail "am did not finish queued patches"
[[ $(git -C "$wt" log -1 --format=%s) == third-feature ]] || fail "am --continue omitted tail commit"
[[ $(git -C "$wt" rev-parse 'HEAD^{tree}') == "$tree" ]] || fail "am --continue omitted tail contents"
run cp "${fixture}/second.patch" "${project}/patches/shield/common/0002-second-feature.patch"
run shield rebuild 5.3.1
# A failed am with a clean index must still block export and replacement.
head="$(git -C "$wt" rev-parse HEAD)"
reject git -C "$wt" am "${project}/patches/shield/common/0001-first-feature.patch"
[[ -d $(git -C "$wt" rev-parse --git-path rebase-apply) ]] || fail "missing active am fixture"
[[ -z $(git -C "$wt" status --porcelain) ]] || fail "am fixture should have a clean worktree"
reject shield rebuild 5.3.1
reject rebuild_from_source "${visible}/src/nested"
reject shield apply 5.3.1
reject shield init 5.3.1
[[ $(git -C "$wt" rev-parse HEAD) == "$head" ]] || fail "active am HEAD changed"
run git -C "$wt" am --abort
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
	run rebuild_from_source "${project}/qbittorrent-5.3.0/src/nested" --target 5.3.0
	[[ -f "${patches_root}/5.3.0/.complete-series" ]] || fail "complete-series marker"
	[[ $(collect_patches 5.3.0 | wc -l) -eq 2 ]] || fail "common duplicated with complete series"
	run shield rebuild 5.3.0 --target 5.3.0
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
	cache_dir="${fixture}/untouched-cache-${build}"
	run cp -a "$source_dir" "$cache_dir"
	qbt_dl_folder_path="$cache_dir"
	run _apply_shield_patches "$source_dir"
	[[ ! -f "$cache_dir/untracked.txt" ]] || fail "cached sources modified"
	qbt_dl_folder_path="$source_dir"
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
	reject _prepare_shield_patches
	script_parent_path="$fixture/no-local"
	_git_git() {
		if [[ $1 == clone ]]; then
			[[ $5 != */failed ]] || return 1
			git clone -q "$fixture/remote" "$6"
		else
			git "$@"
		fi
	}
	run git init -q "$fixture/remote"
	run mkdir -p "$fixture/remote/patches/shield/common"
	run cp "$fixture/middle.patch" "$fixture/remote/patches/shield/common/test.patch"
	run git -C "$fixture/remote" add .
	run git -C "$fixture/remote" -c user.name=Fixture -c user.email=fixture@localhost commit --allow-empty -qm remote
	qbt_patches_url="fixture/ok fixture/failed"
	reject _prepare_shield_patches
	reject _has_shield_patches
	qbt_patches_url="fixture/ok"
	run _prepare_shield_patches
	run _has_shield_patches
	app_version[qbittorrent]=5.3.0
	reject _has_shield_patches
	run _prepare_shield_patches
	# shellcheck disable=SC2034
	app_version[qbittorrent]=5.3.1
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
export DRIVER_MARKER="$fixture/driver-started"
# shellcheck disable=SC2016 # Expanded by the fake driver.
printf '#!/bin/bash\n: > "$DRIVER_MARKER"\nexit 23\n' > "${project}/fake-build.bash"
run chmod +x "${project}/fake-build.bash"
shield build --script fake-build.bash
code=$?
[[ $code -eq 23 ]] || fail "build exit status ${code}, expected 23"
[[ -f $DRIVER_MARKER ]] || fail "missing build marker"
run rm "$DRIVER_MARKER"
# A selected empty version override must not silently fall back to common.
run mkdir -p "${project}/patches/shield/5.3.1"
: > "${project}/patches/shield/5.3.1/0001-first-feature.patch"
reject shield check-patches
reject shield build --script fake-build.bash
reject bash "${fixture}/empty/shield.bash" build --script "${project}/fake-build.bash"
[[ ! -f $DRIVER_MARKER ]] || fail "invalid series reached driver"
printf 'PASS: checkout/alias workflow, both build helpers, dirty/commit/am protection and failure propagation\n'
