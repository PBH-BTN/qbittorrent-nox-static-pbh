#!/usr/bin/env python3
"""Generate the explicit Shield build matrix for Actions or local inspection."""

import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def select(value, allowed, parser):
    if value == "all":
        return allowed
    if value not in allowed:
        parser.error(f"unsupported selection: {value}")
    return [value]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", default="all")
    parser.add_argument("--arch", default="x86_64")
    parser.add_argument("--libtorrent", default="all")
    args = parser.parse_args()
    versions = select(args.version, (ROOT / "shield-versions").read_text().splitlines(), parser)
    arches = select(args.arch, (ROOT / "shield-architectures").read_text().splitlines(), parser)
    series = select(args.libtorrent, ["1.2", "2.0"], parser)
    entries = []
    for version in versions:
        for arch in arches:
            for libtorrent in series:
                formats = []
                if arch not in {"armhf", "mips64"}:
                    formats.append("deb")
                if arch in {"x86_64", "aarch64"}:
                    formats.extend(["spk", "fpk"])
                if arch in {"x86", "x86_64", "armhf", "armv7", "aarch64", "ppc64el", "s390x"}:
                    formats.append("docker")
                entries.append({
                    "version": version,
                    "arch": arch,
                    "libtorrent": libtorrent,
                    "formats": ",".join(formats),
                    "fpk": "fpk" in formats,
                    "docker": "docker" in formats,
                })
    print(json.dumps({"include": entries}, separators=(",", ":")))


if __name__ == "__main__":
    main()
