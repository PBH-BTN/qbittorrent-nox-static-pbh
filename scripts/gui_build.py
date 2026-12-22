"""Build the native GUI from a verified ShieldEdition source bundle."""
import hashlib
import json
import os
import platform
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LOCK = json.loads((ROOT / "gui_dependencies.json").read_text())
WORK = ROOT / ".work"
DEPS = WORK / "deps"
SYSTEM = platform.system()


def run(*args, cwd=WORK):
	subprocess.run(args, cwd=cwd, check=True)


def download(url, path, digest):
	path = WORK / path
	run("curl", "-fL", "--retry", "4", "-o", path, url)
	with path.open("rb") as stream:
		if hashlib.file_digest(stream, "sha256").hexdigest() != digest:
			raise ValueError(f"SHA256 mismatch for {path}")


def checkout(repo, directory, commit):
	run("git", "init", directory)
	run("git", "-C", directory, "fetch", "--depth=1", f"https://github.com/{repo}.git", commit)
	run("git", "-C", directory, "checkout", "--detach", commit)


def configure(source, target, *flags):
	run("cmake", "-S", source, "-B", target, "-G", "Ninja", "-DCMAKE_BUILD_TYPE=Release",
		"-DCMAKE_POLICY_VERSION_MINIMUM=3.5", *flags)
	run("cmake", "--build", target, "--parallel", os.getenv("GUI_JOBS", "3"))


def dependencies():
	flags = []
	if SYSTEM != "Linux":
		boost = LOCK["boost"]
		version = boost["version"]
		name = "boost_" + version.replace(".", "_")
		path = DEPS / name
		if not path.exists():
			download(f"https://archives.boost.io/release/{version}/source/{name}.tar.gz",
				"boost.tar.gz", boost["sha256"])
			run("tar", "-xf", "boost.tar.gz", "-C", DEPS)
			if SYSTEM == "Windows":
				run("cmd", "/c", "bootstrap.bat", cwd=path)
			else:
				run("./bootstrap.sh", cwd=path)
			run(path / ("b2.exe" if SYSTEM == "Windows" else "b2"), "stage", "--stagedir=.", "--with-headers", cwd=path)
		flags.append(f"-DBoost_DIR={(path / 'lib/cmake' / ('Boost-' + version)).as_posix()}")
	if SYSTEM == "Windows":
		vcpkg = DEPS / "vcpkg"
		if not vcpkg.exists():
			checkout("microsoft/vcpkg", vcpkg, LOCK["vcpkg"])
			run("cmd", "/c", "bootstrap-vcpkg.bat", "-disableMetrics", cwd=vcpkg)
			run(vcpkg / "vcpkg.exe", "install", "openssl", "zlib", "--triplet=x64-windows-static-md",
				"--clean-after-build", cwd=vcpkg)
		flags.extend([f"-DCMAKE_TOOLCHAIN_FILE={vcpkg.as_posix()}/scripts/buildsystems/vcpkg.cmake",
			"-DVCPKG_TARGET_TRIPLET=x64-windows-static-md"])
	elif SYSTEM == "Darwin":
		openssl = subprocess.check_output(["brew", "--prefix", "openssl@3"], text=True).strip()
		flags.extend([f"-DOPENSSL_ROOT_DIR={openssl}", "-DOPENSSL_USE_STATIC_LIBS=ON"])
	return flags


def build(version, series, arch):
	if platform.machine().lower() not in {"arm64": ("aarch64", "arm64"), "x86_64": ("amd64", "x86_64")}[arch]:
		raise ValueError("Wrong runner architecture")
	lt = LOCK["libtorrent"][series]
	archive = WORK / f"gui_source_{version}.tar.gz"
	with archive.open("rb") as stream:
		if hashlib.file_digest(stream, "sha256").hexdigest() != Path(str(archive) + ".sha256").read_text().split()[0]:
			raise ValueError("Source checksum mismatch")
	run("tar", "-xzf", archive)
	DEPS.mkdir(exist_ok=True)
	if SYSTEM == "Linux":
		runtime = "runtime-" + ("aarch64" if arch == "arm64" else arch)
		download("https://github.com/AppImage/type2-runtime/releases/download/continuous/" + runtime,
			"runtime", LOCK["runtime"][arch])
	flags = dependencies()
	prefix = DEPS / ("lt-" + series)
	if not prefix.exists():
		checkout("arvidn/libtorrent", "libtorrent", lt["commit"])
		if series == "2.0":
			run("git", "-C", "libtorrent", "submodule", "update", "--init", "deps/try_signal")
		for patch in sorted((ROOT / "patches/libtorrent" / lt["version"]).glob("*.patch")):
			run("git", "-C", "libtorrent", "apply", str(patch))
		configure("libtorrent", "lt-build", *flags, "-DBUILD_SHARED_LIBS=OFF",
			"-DCMAKE_CXX_STANDARD=20", "-Ddeprecated-functions=OFF", "-Dstatic_runtime=OFF",
			f"-DCMAKE_INSTALL_PREFIX={prefix.as_posix()}")
		run("cmake", "--install", "lt-build")
	configure("source", "build", *flags, f"-DCMAKE_PREFIX_PATH={prefix.as_posix()}",
		"-DGUI=ON", "-DWEBUI=ON", "-DPLUGINS=ON", "-DTESTING=OFF")
	(WORK / "packages").mkdir(exist_ok=True)


if __name__ == "__main__":
	build(*sys.argv[1:])
