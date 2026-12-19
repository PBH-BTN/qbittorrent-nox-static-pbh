"""Select native GUI jobs and validate the exact set of published files."""
import argparse
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LOCK = json.loads((ROOT / "gui_dependencies.json").read_text())
VERSIONS = (ROOT / "shield-versions").read_text().splitlines()
RUNNERS = {
	"windows": {"x86_64": "windows-2022"},
	"linux": {"x86_64": "ubuntu-24.04", "arm64": "ubuntu-24.04-arm"},
	"macos": {"x86_64": "macos-15-intel", "arm64": "macos-15"},
}
FORMATS = {"windows": ["_setup.exe", "_portable.zip"], "linux": [".AppImage", ".deb"], "macos": [".dmg"]}


def select(version="all", platform="all", arch="all", libtorrent="all"):
	jobs = {os: [] for os in RUNNERS}
	for os, runners in RUNNERS.items():
		for cpu, runner in runners.items():
			for ver in VERSIONS:
				for lt in LOCK["libtorrent"]:
					if (platform in ("all", os) and version in ("all", ver)
							and arch in ("all", cpu) and libtorrent in ("all", lt)):
						if ver not in LOCK["sources"]:
							raise ValueError(f"Missing source lock for {ver}")
						jobs[os].append(dict(version=ver, arch=cpu, lt=lt, runner=runner,
							name=f"gui_qBittorrent-ShieldEdition_{ver}_lt{lt}_{os}_{cpu}"))
	if not any(jobs.values()):
		raise ValueError("No supported GUI build matches these inputs")
	return jobs


def verify(directory, jobs):
	expected = {row["name"] + ext for os, rows in jobs.items() for row in rows for ext in FORMATS[os]}
	actual = {path.name for path in directory.iterdir() if path.is_file() and path.stat().st_size}
	if expected != actual:
		raise ValueError(f"Unexpected or missing packages: {expected ^ actual}")
	with (directory / "gui_SHA256SUMS").open("w", newline="\n") as output:
		for name in sorted(expected):
			with (directory / name).open("rb") as stream:
				digest = hashlib.file_digest(stream, "sha256").hexdigest()
			print(f"{digest}  {name}", file=output)


if __name__ == "__main__":
	parser = argparse.ArgumentParser(description=__doc__)
	for field in ("version", "platform", "arch", "libtorrent"):
		parser.add_argument("--" + field, default="all")
	parser.add_argument("--verify", type=Path)
	args = vars(parser.parse_args())
	folder = args.pop("verify")
	try:
		matrix = select(**args)
	except ValueError as error:
		parser.error(str(error))
	if folder:
		verify(folder, matrix)
	else:
		for system, entries in matrix.items():
			print(system + "=" + json.dumps(entries, separators=(",", ":")))
		print("versions=" + json.dumps(sorted({j["version"] for rows in matrix.values() for j in rows})))
		print("qt=" + LOCK["qt"])
