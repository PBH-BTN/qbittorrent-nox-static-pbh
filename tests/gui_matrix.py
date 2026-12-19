import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from gui_matrix import FORMATS, VERSIONS, select, verify


class GuiMatrix(unittest.TestCase):
	def test_filter(self):
		self.assertEqual(len(select(VERSIONS[0], "windows", "x86_64", "1.2")["windows"]), 1)
		for values in [("all", "windows", "arm64"), ("bad",), ("all", "bad")]:
			with self.assertRaises(ValueError):
				select(*values)

	def test_packages(self):
		jobs = select()
		names = {j["name"] for rows in jobs.values() for j in rows}
		self.assertEqual(len(names), 10 * len(VERSIONS))
		with tempfile.TemporaryDirectory() as tmp:
			folder = Path(tmp)
			with self.assertRaises(ValueError):
				verify(folder, jobs)
			for os, rows in jobs.items():
				for row in rows:
					for ext in FORMATS[os]:
						(folder / (row["name"] + ext)).write_bytes(b"test")
			verify(folder, jobs)
			self.assertEqual(len((folder / "gui_SHA256SUMS").read_text().splitlines()), 16 * len(VERSIONS))


if __name__ == "__main__":
	unittest.main()
