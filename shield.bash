#!/bin/bash

set -u

# A Git alias may invoke ../../shield.bash from the visible checkout symlink.
script_dir="$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)" || exit 1
work_dir="${script_dir}/.work"
mirror_dir="${work_dir}/qbittorrent-mirror"
patches_root="${script_dir}/patches/shield"
upstream_repo="${SHIELD_UPSTREAM_REPO:-https://github.com/qbittorrent/qBittorrent.git}"

mapfile -t supported_versions < "${script_dir}/shield-versions"
default_version="${supported_versions[0]}"

msg_info() {
	printf '[shield] %s\n' "$1"
}

msg_ok() {
	printf '[shield] OK: %s\n' "$1"
}

msg_warn() {
	printf '[shield] WARN: %s\n' "$1" >&2
}

msg_err() {
	printf '[shield] ERROR: %s\n' "$1" >&2
}

normalize_version() {
	local input="${1:-$default_version}"
	local ver="${input#release-}" supported
	for supported in "${supported_versions[@]}"; do
		if [[ $ver == "$supported" ]]; then
			printf '%s' "$ver"
			return 0
		fi
	done
	msg_err "Unsupported version: ${input}"
	return 1
}

normalize_tag() {
	local ver
	ver="$(normalize_version "${1:-$default_version}")" || return 1
	printf 'release-%s' "$ver"
}

worktree_path_for() {
	local ver
	ver="$(normalize_version "$1")" || return 1
	printf '%s/qbittorrent-%s' "$work_dir" "$ver"
}

ensure_mirror() {
	mkdir -p "$work_dir" || return 1
	if [[ ! -d "${mirror_dir}/objects" ]]; then
		if [[ -e $mirror_dir ]]; then
			msg_err "Refusing to overwrite non-mirror directory: ${mirror_dir}"
			return 1
		fi
		msg_info "Initializing upstream mirror for ${upstream_repo}..."
		if ! git init --bare "$mirror_dir" > /dev/null 2>&1; then
			msg_err "Failed to initialize mirror directory."
			return 1
		fi
		git -C "$mirror_dir" remote add origin "$upstream_repo" || return 1
	fi
	return 0
}

ensure_tag_in_mirror() {
	local tag="$1"
	ensure_mirror || return 1

	if ! git -C "$mirror_dir" rev-parse --verify "refs/tags/${tag}" > /dev/null 2>&1; then
		msg_info "Fetching tag ${tag} into mirror..."
		if ! git -C "$mirror_dir" fetch --depth=1 origin "refs/tags/${tag}:refs/tags/${tag}"; then
			msg_err "Failed to fetch tag ${tag}."
			return 1
		fi
	fi
	return 0
}

collect_patches() {
	local ver="$1"
	local -A override_map=()
	local file base
	if [[ ! -f "${patches_root}/${ver}/.complete-series" ]]; then
		for file in "${patches_root}/common"/*.patch; do
			[[ -f $file ]] || continue
			override_map["${file##*/}"]="$file"
		done
	fi
	for file in "${patches_root}/${ver}"/*.patch; do
		[[ -f $file ]] || continue
		override_map["${file##*/}"]="$file"
	done
	if ((${#override_map[@]})); then
		while IFS= read -r base; do
			printf '%s\n' "${override_map["$base"]}"
		done < <(printf '%s\n' "${!override_map[@]}" | LC_ALL=C sort)
	fi
}

require_clean_worktree() {
	local wt="$1" status git_dir
	git_dir="$(git -C "$wt" rev-parse --absolute-git-dir)" || return 1
	status="$(git -C "$wt" status --porcelain --untracked-files=all)" || return 1
	if [[ -n $status || -d "${git_dir}/rebase-apply" || -d "${git_dir}/rebase-merge" ]]; then
		msg_err "Uncommitted changes or an active am/rebase in ${wt}; commit/resolve them first."
		return 1
	fi
}

guard_worktree() {
	local wt="$1" base="$2" branch="$3" marker head
	if [[ "$(git -C "$wt" symbolic-ref --short HEAD)" != "$branch" ]]; then
		msg_err "Expected branch ${branch} in ${wt}; refusing to replace another branch."
		return 1
	fi
	require_clean_worktree "$wt" || return 1
	head="$(git -C "$wt" rev-parse HEAD)" || return 1
	marker="$(git -C "$wt" rev-parse --git-path shield-exported-head)" || return 1
	if [[ $head != "$(git -C "$wt" rev-parse "$base")" ]] \
		&& { [[ ! -f $marker ]] || [[ $head != "$(cat "$marker")" ]]; }; then
		msg_err "Unexported commits in ${wt}; run rebuild before init/apply."
		return 1
	fi
}

mark_exported() {
	local marker
	marker="$(git -C "$1" rev-parse --git-path shield-exported-head)" || return 1
	git -C "$1" rev-parse "${2:-HEAD}" > "$marker"
}

cmd_checkout() {
	local ver wt entry link_target alias_cmd existing base
	if (($# > 1)); then
		msg_err "Usage: ./shield.bash checkout [version]"
		return 1
	fi
	ver="$(normalize_version "${1:-$default_version}")" || return 1
	wt="$(worktree_path_for "$ver")"
	entry="${script_dir}/${wt##*/}"
	link_target="${wt#"${script_dir}/"}"
	if [[ -e $entry || -L $entry ]] && [[ "$(readlink "$entry")" != "$link_target" ]]; then
		msg_err "Refusing to replace existing path: ${entry}"
		return 1
	fi

	# Opening an existing project must not replay patches over local development.
	if [[ ! -e "${wt}/.git" ]]; then
		cmd_init "$ver" || return 1
	elif [[ ! "$(git -C "$wt" rev-parse --git-common-dir)" -ef $mirror_dir ]]; then
		msg_err "Not a Shield worktree: ${wt}"
		return 1
	else
		local git_dir
		git_dir="$(git -C "$wt" rev-parse --absolute-git-dir)" || return 1
		if [[ -d "$git_dir/rebase-apply" ]]; then
			msg_err "Unfinished patch application in $wt; run git am --continue or git am --abort there."
			return 1
		fi
		base="$(git -C "$wt" rev-parse --verify "shield-base-${ver}")" || return 1
		if [[ "$(git -C "$wt" rev-parse HEAD)" == "$base" ]]; then
			cmd_apply "$ver" || return 1
		fi
	fi

	# Git's early alias lookup reads the mirror config, not config.worktree.
	# Shell aliases run at the worktree root, including from source subdirectories.
	# shellcheck disable=SC2016
	alias_cmd='!bash ../../shield.bash rebuild "${PWD##*/qbittorrent-}"'
	if ! existing="$(git -C "$mirror_dir" config --local --get alias.rebuild-patches)"; then
		git -C "$mirror_dir" config --local alias.rebuild-patches "$alias_cmd" || return 1
	elif [[ $existing != "$alias_cmd" ]]; then
		msg_err "An existing git rebuild-patches alias is configured in ${mirror_dir}."
		return 1
	fi
	if [[ ! -L $entry ]]; then
		ln -sT "$link_target" "$entry" || return 1
	fi
	msg_ok "Open ${entry} in your IDE or run: cd qbittorrent-${ver}"
	git -C "$wt" status --short --branch || return 1
	msg_info "Edit, git add, git commit, then run: git rebuild-patches"
}

cmd_init() {
	local ver tag wt branch_name
	ver="$(normalize_version "${1:-$default_version}")" || return 1
	tag="$(normalize_tag "$ver")"
	wt="$(worktree_path_for "$ver")"
	branch_name="shield-work-${ver}"

	ensure_tag_in_mirror "$tag" || return 1

	if [[ -e "${wt}/.git" ]]; then
		cmd_apply "$ver"
		return $?
	else
		if [[ -e $wt ]]; then
			msg_err "Refusing to overwrite existing path: ${wt}"
			return 1
		fi
		git -C "$mirror_dir" worktree prune > /dev/null 2>&1 || true
		msg_info "Creating qBittorrent worktree at ${wt} (${tag})..."
		if ! git -C "$mirror_dir" worktree add -b "$branch_name" "$wt" "refs/tags/${tag}"; then
			msg_err "Failed to create worktree from mirror."
			return 1
		fi
	fi

	git -C "$wt" tag -f "shield-base-${ver}" HEAD > /dev/null || return 1
	git -C "$wt" config extensions.worktreeConfig true > /dev/null 2>&1 || true
	git -C "$wt" config --worktree core.bare false > /dev/null 2>&1 || true
	git -C "$wt" config --worktree commit.gpgsign false > /dev/null 2>&1 || true
	git -C "$wt" config --worktree user.name "${GIT_AUTHOR_NAME:-ShieldEdition}" > /dev/null 2>&1 || git -C "$wt" config user.name "${GIT_AUTHOR_NAME:-ShieldEdition}"
	git -C "$wt" config --worktree user.email "${GIT_AUTHOR_EMAIL:-shield@localhost}" > /dev/null 2>&1 || git -C "$wt" config user.email "${GIT_AUTHOR_EMAIL:-shield@localhost}"
	msg_ok "Initialized ${wt} at ${tag} (shield-base-${ver})."

	cmd_apply "$ver"
}

cmd_apply() {
	local ver wt base_tag branch_name
	ver="$(normalize_version "${1:-$default_version}")" || return 1
	wt="$(worktree_path_for "$ver")"
	base_tag="shield-base-${ver}"
	branch_name="shield-work-${ver}"

	if [[ ! -e "${wt}/.git" ]]; then
		cmd_init "$ver"
		return $?
	fi

	if ! git -C "$wt" rev-parse --verify "$base_tag" > /dev/null 2>&1; then
		msg_err "Missing ${base_tag} tag in ${wt}. Run: ./shield.bash init ${ver}"
		return 1
	fi

	local -a patches=()
	mapfile -t patches < <(collect_patches "$ver")
	if ((${#patches[@]} == 0)); then
		msg_err "No Shield patches found for ${ver}."
		return 1
	fi
	guard_worktree "$wt" "$base_tag" "$branch_name" || return 1
	git -C "$wt" checkout --no-overwrite-ignore -B "$branch_name" "$base_tag" > /dev/null || return 1

	# A single am session lets --continue finish the entire remaining series.
	if ! git -C "$wt" -c commit.gpgsign=false am --3way --whitespace=nowarn "${patches[@]}"; then
		msg_err "Resolve inside ${wt}, run 'git am --continue', then run './shield.bash rebuild ${ver}' from the project root."
		return 1
	fi

	mark_exported "$wt" || return 1
	msg_ok "Applied ${#patches[@]} patch(es) to ${wt}."
}

cmd_rebuild() {
	local ver=""
	local target="common"

	while (($# > 0)); do
		case "$1" in
			--target)
				if (($# < 2)); then
					msg_err "--target requires an argument (common|5.3.1|5.3.0)"
					return 1
				fi
				target="$2"
				shift 2
				;;
			*)
				if [[ -n $ver ]]; then
					msg_err "Only one workspace version can be exported."
					return 1
				fi
				ver="$(normalize_version "$1")" || return 1
				shift
				;;
		esac
	done
	ver="${ver:-$default_version}"
	if [[ $target != common ]]; then
		target="$(normalize_version "$target")" || return 1
		if [[ $target != "$ver" ]]; then
			msg_err "Export target must be common or the workspace version (${ver})."
			return 1
		fi
	else
		local override
		for override in "${supported_versions[@]}"; do
			if [[ -n "$(find "${patches_root}/${override}" -maxdepth 1 -type f \( -name '*.patch' -o -name .complete-series \) -print 2> /dev/null)" ]]; then
				msg_err "Version overrides exist; export --target ${ver} or reconcile overrides before exporting common."
				return 1
			fi
		done
	fi

	local wt out_dir tmp_dir base_tag
	wt="$(worktree_path_for "$ver")"
	out_dir="${patches_root}/${target}"
	base_tag="shield-base-${ver}"

	if [[ ! -e "${wt}/.git" ]]; then
		msg_err "Workspace ${wt} does not exist. Run: ./shield.bash init ${ver}"
		return 1
	fi

	require_clean_worktree "$wt" || return 1

	if ! git -C "$wt" rev-parse --verify "$base_tag" > /dev/null 2>&1; then
		msg_err "Missing ${base_tag} tag in ${wt}."
		return 1
	fi

	local commit_count head commit backup
	head="$(git -C "$wt" rev-parse HEAD)" || return 1
	if ! git -C "$wt" merge-base --is-ancestor "$base_tag" "$head" \
		|| [[ -n "$(git -C "$wt" rev-list --merges "${base_tag}..${head}")" ]]; then
		msg_err "Export requires a linear commit stack based on ${base_tag}."
		return 1
	fi
	commit_count="$(git -C "$wt" rev-list --count "${base_tag}..${head}")" || return 1
	if [[ $commit_count -eq 0 ]]; then
		msg_err "No commits ahead of ${base_tag} in ${wt}; nothing to export."
		return 1
	fi
	while read -r commit; do
		if git -C "$wt" diff-tree --quiet "$commit^" "$commit"; then
			msg_err "Remove empty commit $commit before export."
			return 1
		fi
	done < <(git -C "$wt" rev-list "${base_tag}..${head}")

	mkdir -p "$patches_root" || return 1
	tmp_dir="$(mktemp -d "${patches_root}/.rebuild.XXXXXXXX")" || return 1
	backup="$tmp_dir/previous"
	mkdir "$tmp_dir/new" || return 1
	if [[ -d $out_dir ]]; then
		cp -a "$out_dir/." "$tmp_dir/new/" || return 1
		rm -f "$tmp_dir/new/"*.patch || return 1
	fi
	if ! git -C "$wt" format-patch --suffix=.patch --src-prefix=a/ --dst-prefix=b/ --no-cover-letter --no-signature --zero-commit -N -o "$tmp_dir/new" "${base_tag}..${head}" > /dev/null; then
		rm -rf "$tmp_dir"
		msg_err "git format-patch failed."
		return 1
	fi
	if [[ $target != common ]]; then
		: > "$tmp_dir/new/.complete-series" || return 1
	fi
	if [[ -d $out_dir ]]; then
		mv "$out_dir" "$backup" || return 1
	fi
	if ! mv "$tmp_dir/new" "$out_dir"; then
		if [[ -d $backup ]]; then
			mv "$backup" "$out_dir" || msg_err "Restore previous patches from $backup."
		fi
		return 1
	fi
	rm -rf "$tmp_dir" || return 1
	mark_exported "$wt" "$head" || return 1

	msg_ok "Rebuilt ${commit_count} patch file(s) into ${out_dir#"${script_dir}/"}."
	msg_info "From the ShieldEdition root, run ./shield.bash check-patches and review git status -- patches/shield."
}

cmd_check_patches() {
	local ver tag tmp_wt failed=0
	for ver in "${supported_versions[@]}"; do
		tag="$(normalize_tag "$ver")"
		ensure_tag_in_mirror "$tag" || return 1

		tmp_wt="$(mktemp -d "${work_dir}/check-${ver}.XXXXXX")" || return 1
		rm -rf "$tmp_wt"
		if ! git -C "$mirror_dir" worktree add --detach "$tmp_wt" "refs/tags/${tag}" > /dev/null 2>&1; then
			msg_err "Failed to create check worktree for ${ver}."
			return 1
		fi

		git -C "$tmp_wt" config extensions.worktreeConfig true > /dev/null 2>&1 || true
		git -C "$tmp_wt" config --worktree core.bare false > /dev/null 2>&1 || true
		git -C "$tmp_wt" config --worktree commit.gpgsign false > /dev/null 2>&1 || true
		git -C "$tmp_wt" config --worktree user.name "ShieldEdition" > /dev/null 2>&1 || git -C "$tmp_wt" config user.name "ShieldEdition"
		git -C "$tmp_wt" config --worktree user.email "shield@localhost" > /dev/null 2>&1 || git -C "$tmp_wt" config user.email "shield@localhost"

		local -a patches=()
		mapfile -t patches < <(collect_patches "$ver")
		if ((${#patches[@]} == 0)); then
			msg_err "[${ver}] No Shield patches to check."
			failed=1
			git -C "$mirror_dir" worktree remove --force "$tmp_wt" > /dev/null 2>&1 || rm -rf "$tmp_wt"
			continue
		fi

		local patch_file ver_failed=0
		for patch_file in "${patches[@]}"; do
			if ! git -C "$tmp_wt" -c commit.gpgsign=false am -q --3way --whitespace=nowarn "$patch_file" > /dev/null 2>&1; then
				msg_err "[${ver}] Failed to apply ${patch_file##*/}"
				git -C "$tmp_wt" am --abort > /dev/null 2>&1 || true
				ver_failed=1
				failed=1
				break
			fi
		done

		if ((ver_failed == 0)); then
			msg_ok "[${ver}] All ${#patches[@]} patch(es) apply cleanly to ${tag}."
		fi
		git -C "$mirror_dir" worktree remove --force "$tmp_wt" > /dev/null 2>&1 || rm -rf "$tmp_wt"
	done

	git -C "$mirror_dir" worktree prune > /dev/null 2>&1 || true
	return "$failed"
}

cmd_status() {
	local ver wt
	msg_info "Supported qBittorrent versions: ${supported_versions[*]}"

	local dir
	for dir in "${patches_root}/common" "${supported_versions[@]/#/${patches_root}/}"; do
		if [[ -d $dir ]]; then
			msg_info "Patches in ${dir#"${script_dir}/"}:"
			local p
			shopt -s nullglob
			for p in "${dir}"/*.patch; do
				printf '  - %s\n' "${p##*/}"
			done
			shopt -u nullglob
		fi
	done

	for ver in "${supported_versions[@]}"; do
		wt="$(worktree_path_for "$ver")"
		if [[ -e "${wt}/.git" ]]; then
			msg_info "Workspace ${wt#"${script_dir}/"}:"
			git -C "$wt" log --oneline "shield-base-${ver}..HEAD"
		else
			msg_info "Workspace ${wt#"${script_dir}/"}: (not initialized)"
		fi
	done
}

cmd_build() {
	local build_script="${script_dir}/qbt-nox-static.bash"
	local build_ver="$default_version" patch_file
	local -a pass_args=()
	local -a patches=()
	local has_qt_arg=0

	while (($# > 0)); do
		case "$1" in
			--script)
				if (($# < 2)); then
					msg_err "--script requires a path or filename"
					return 1
				fi
				if [[ $2 == /* ]]; then
					build_script="$2"
				else
					build_script="${script_dir}/$2"
				fi
				shift 2
				;;
			-qm | --qbittorrent-master | -m | --master)
				msg_err "Shield builds require a supported release, not master."
				return 1
				;;
			-qt | --qbittorrent-tag)
				(($# >= 2)) || return 1
				build_ver="$(normalize_version "$2")" || return 1
				has_qt_arg=1
				pass_args+=("$1" "$2")
				shift 2
				;;
			*)
				pass_args+=("$1")
				shift
				;;
		esac
	done
	mapfile -t patches < <(collect_patches "$build_ver")
	if ((${#patches[@]} == 0)); then
		msg_err "No Shield patches found for ${build_ver}; refusing an unpatched Shield build."
		return 1
	fi
	for patch_file in "${patches[@]}"; do
		if [[ ! -s $patch_file ]]; then
			msg_err "Empty Shield patch: ${patch_file}"
			return 1
		fi
	done

	if [[ ! -x $build_script ]]; then
		msg_err "Build script not found or not executable: ${build_script}"
		return 1
	fi

	if ((has_qt_arg == 0)); then
		pass_args=("-qt" "release-${default_version}" "${pass_args[@]}")
	fi

	msg_info "Running ${build_script##*/} ${pass_args[*]}"
	bash "$build_script" "${pass_args[@]}"
}

cmd_package() {
	if (($# < 1)); then
		msg_err "Usage: ./shield.bash package <deb|spk|fpk|docker|all> [args...]"
		return 1
	fi

	local kind="$1"
	shift
	local pkg_script="${script_dir}/packaging/package-${kind}.bash"
	if [[ ! -f $pkg_script ]]; then
		msg_err "Packaging script not found: ${pkg_script}"
		return 1
	fi
	bash "$pkg_script" "$@"
}

usage() {
	cat << 'EOF'
qBittorrent-ShieldEdition live-patch & build manager (Paper-style Bash workflow)

Usage:
  ./shield.bash checkout [version]         Open qbittorrent-<version> with all patches applied
                                           Edit there, git commit, then git rebuild-patches
  ./shield.bash init [version]             Create upstream worktree & apply patches
  ./shield.bash apply [version]            Re-apply patches (requires clean, exported worktree)
  ./shield.bash rebuild [5.3.1|5.3.0] [--target common|5.3.1|5.3.0]
                                           Export committed changes to multi-file patches
  ./shield.bash check-patches              Verify all patches apply cleanly on 5.3.1 & 5.3.0
  ./shield.bash status                     Show patch list and workspace commit stacks
  ./shield.bash build [--script ...] [args]
                                           Run qbt-nox-static with Shield patches
  ./shield.bash package <deb|spk|fpk|docker|all> [args]
                                           Build distribution packages locally
EOF
}

main() {
	if (($# == 0)); then
		usage
		return 0
	fi

	local cmd="$1"
	shift

	case "$cmd" in
		checkout)
			cmd_checkout "$@"
			;;
		init | setup)
			cmd_init "$@"
			;;
		apply | apply-patches)
			cmd_apply "$@"
			;;
		rebuild | rebuild-patches)
			cmd_rebuild "$@"
			;;
		check | check-patches)
			cmd_check_patches "$@"
			;;
		status)
			cmd_status "$@"
			;;
		build)
			cmd_build "$@"
			;;
		package)
			cmd_package "$@"
			;;
		-h | --help | help)
			usage
			;;
		*)
			msg_err "Unknown command: ${cmd}"
			usage
			return 1
			;;
	esac
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
	main "$@"
fi
