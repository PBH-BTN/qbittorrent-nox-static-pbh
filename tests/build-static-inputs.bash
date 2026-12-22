#!/bin/bash

set -u
set -o pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
fixture_root="${SHIELD_TEST_TMPDIR:-${repo}/.work/tests}"
mkdir -p -- "$fixture_root" || exit 1
fixture="$(mktemp -d "${fixture_root}/shield-static-inputs.XXXXXXXX")" || exit 1
printf 'Fixture and logs: %s\n' "$fixture"
exec > >(tee "${fixture}/test.log") 2>&1

fail() {
	printf 'FAIL: %s\n' "$*" >&2
	exit 1
}

project="${fixture}/project"
mkdir -p -- "${project}/scripts" "${project}/patches/shield/common" "${fixture}/bin" || exit 1
cp -- "${repo}/scripts/build-static.bash" "${project}/scripts/build-static.bash" || exit 1
cp -- "${repo}/shield-versions" "${repo}/shield-architectures" "$project/" || exit 1
cp -- "${project}/scripts/build-static.bash" "${fixture}/expected-wrapper.bash" || exit 1
printf '#!/bin/bash\nprintf original-qbt\n' > "${project}/qbt-nox-static.bash"
printf 'original-patch\n' > "${project}/patches/shield/common/feature.patch"
version="$(head -n 1 "${project}/shield-versions")"
arch="$(head -n 1 "${project}/shield-architectures")"
export SHIELD_INPUT_FIXTURE="$fixture"

cat > "${fixture}/bin/docker" << 'EOF'
#!/bin/bash
set -u
fail() { printf 'FAKE DOCKER FAIL: %s\n' "$*" >&2; exit 1; }
if [[ $1 == info ]]; then
	printf '%s\n' "$SHIELD_TEST_HOST"
	exit 0
fi
fixture="$SHIELD_INPUT_FIXTURE"
project="${fixture}/project"
declare -A mounts=() readonly_mounts=()
readonly_count=0
cpuset=""
printf '%q ' "$@" > "${fixture}/docker-args.log"
while (($#)); do
	case "$1" in
		-v)
			(($# >= 2)) || fail "missing mount"
			spec="$2"
			source_path="${spec%%:*}"
			target="${spec#*:}"
			mounts["${target%%:*}"]="$source_path"
			if [[ $target == *:ro ]]; then
				readonly_mounts["${target%%:*}"]="$source_path"
				((readonly_count += 1))
			fi
			shift 2
			;;
		--cpuset-cpus) cpuset="$2"; shift 2 ;;
		*) shift ;;
	esac
done
[[ $cpuset == 2,4 ]] || fail "CPUSET not forwarded"
[[ ${mounts[/workspace]:-} == "$project" ]] || fail "workspace mount changed"
if [[ $SHIELD_TEST_HOST == x86_64 ]]; then
	[[ $readonly_count -eq 3 && -z ${mounts[/run/shield-binfmt]:-} ]] || fail "unexpected native binfmt mount"
	exit 0
fi
[[ $readonly_count -eq 4 ]] || fail "expected exactly four read-only binds"
[[ ${readonly_mounts[/run/shield-binfmt]:-} == /proc/sys/fs/binfmt_misc ]] || fail "missing read-only binfmt mount"
snapshot=""
for target in /workspace/qbt-nox-static.bash /workspace/scripts/build-static.bash /workspace/patches; do
	path="${mounts["$target"]:-}"
	[[ $path == "${project}/.work/build-input/"* ]] || fail "not a frozen input: ${target}"
	[[ ${readonly_mounts["$target"]:-} == "$path" ]] || fail "not read-only: ${target}"
	[[ -n $snapshot ]] || snapshot="${path%/*}"
	[[ ${path%/*} == "$snapshot" ]] || fail "different snapshots"
done
# Mutate live inputs after docker starts; use rename for the executing wrapper.
printf '#!/bin/bash\nprintf changed-qbt\n' > "${project}/qbt-nox-static.bash"
printf 'changed-patch\n' > "${project}/patches/shield/common/feature.patch"
printf 'new-patch\n' > "${project}/patches/shield/common/new.patch"
printf '#!/bin/bash\nexit 99\n' > "${project}/scripts/replacement.bash"
mv -- "${project}/scripts/replacement.bash" "${project}/scripts/build-static.bash" || exit 1
grep -Fq original-qbt "${mounts[/workspace/qbt-nox-static.bash]}" || fail "qbt input changed"
[[ $(cat "${mounts[/workspace/patches]}/shield/common/feature.patch") == original-patch ]] || fail "patch changed"
[[ ! -e "${mounts[/workspace/patches]}/shield/common/new.patch" ]] || fail "new live patch leaked"
cmp -s -- "${mounts[/workspace/scripts/build-static.bash]}" "${fixture}/expected-wrapper.bash" || fail "wrapper changed"
printf 'PASS: three immutable input binds, original contents and CPUSET forwarding\n'
EOF
chmod +x "${fixture}/bin/docker" || exit 1
export PATH="${fixture}/bin:${PATH}" SHIELD_CPUSET=2,4
SHIELD_TEST_HOST=x86_64 bash "${project}/scripts/build-static.bash" \
	--version "$version" --arch x86_64 --libtorrent 2.0 || fail "native build"
SHIELD_TEST_HOST=aarch64 bash "${project}/scripts/build-static.bash" \
	--version "$version" --arch "$arch" --libtorrent 2.0
code=$?
[[ $code -eq 0 ]] || fail "wrapper/fake docker exit ${code}"
grep -Fq 'changed-qbt' "${project}/qbt-nox-static.bash" || fail "live mutation not exercised"
printf 'PASS: build-static frozen input regression\n'
