#!/usr/bin/env python3
"""Check matrix selection and agreement with the real package architecture mapper."""

import json
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parent.parent


def matrix(*args):
    return subprocess.run(
        ["python3", str(ROOT / "scripts/ci-matrix.py"), *args],
        text=True, capture_output=True, check=False,
    )


class MatrixTests(unittest.TestCase):
    def test_all(self):
        result = matrix("--arch", "all")
        self.assertEqual(result.returncode, 0, result.stderr)
        entries = json.loads(result.stdout)["include"]
        self.assertEqual(len(entries), 56)
        self.assertEqual(len({(e["version"], e["arch"], e["libtorrent"]) for e in entries}), 56)
        for entry in entries:
            advertised = set(filter(None, entry["formats"].split(",")))
            for format_name in ["deb", "spk", "fpk", "docker"]:
                actual = subprocess.run(
                    ["bash", "-c", 'source "$1"; arch="$2"; map_arch "$3"',
                     "bash", str(ROOT / "packaging/common.bash"), entry["arch"], format_name],
                    capture_output=True, check=False,
                )
                self.assertEqual(actual.returncode == 0, format_name in advertised, entry)
            self.assertEqual(entry["docker"], "docker" in advertised)
            self.assertEqual(entry["fpk"], "fpk" in advertised)

    def test_defaults(self):
        result = matrix()
        self.assertEqual(result.returncode, 0, result.stderr)
        entries = json.loads(result.stdout)["include"]
        self.assertEqual(len(entries), 4)
        self.assertEqual({e["arch"] for e in entries}, {"x86_64"})

    def test_one(self):
        result = matrix("--version", "5.3.0", "--arch", "aarch64", "--libtorrent", "1.2")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(json.loads(result.stdout)["include"]), 1)

    def test_invalid(self):
        for args in [("--arch", "../bad"), ("--version", "master"), ("--libtorrent", "3")]:
            self.assertEqual(matrix(*args).returncode, 2)


if __name__ == "__main__":
    unittest.main()
