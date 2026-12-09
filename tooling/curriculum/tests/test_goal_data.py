"""The data files that go with a goal (`goals/data/NN-<goal-id>/`): each is
valid JSON, CSV or plain text, small enough to be brought with an exercise, listed in the
folder's README, and named — with its URL — in the teaching tips of the
goal. Standard library only:

    python -m unittest discover -s tooling/curriculum/tests
"""

from __future__ import annotations

import csv
import io
import json
import re
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import push_goal  # noqa: E402

DATA = push_goal.GOALS / "data"
MAX_BYTES = 4096  # QuestionFile.maxBytes


def _folders():
    return sorted(p for p in DATA.iterdir() if p.is_dir()) if DATA.exists() else []


class GoalData(unittest.TestCase):
    def test_every_file_is_small_valid_json(self):
        for folder in _folders():
            for path in sorted(folder.glob("*.json")):
                raw = path.read_bytes()
                self.assertLessEqual(len(raw), MAX_BYTES, path.name)
                json.loads(raw.decode("utf-8"))

    def test_every_csv_file_is_a_small_ascii_table(self):
        for folder in _folders():
            for path in sorted(folder.glob("*.csv")):
                raw = path.read_bytes()
                self.assertLessEqual(len(raw), MAX_BYTES, path.name)
                # ASCII: the student's open() reads it the same under any encoding.
                rows = list(csv.reader(io.StringIO(raw.decode("ascii"))))
                self.assertGreater(len(rows), 1, path.name)
                for row in rows:
                    self.assertEqual(len(row), len(rows[0]), f"{path.name}: {row}")

    def test_every_text_file_is_small_ascii(self):
        for folder in _folders():
            for path in sorted(folder.glob("*.txt")):
                raw = path.read_bytes()
                self.assertLessEqual(len(raw), MAX_BYTES, path.name)
                self.assertTrue(raw.decode("ascii").strip(), path.name)

    def test_the_readme_names_the_columns_of_every_csv_file(self):
        for folder in _folders():
            readme = (folder / "README.md").read_text(encoding="utf-8")
            for path in sorted(folder.glob("*.csv")):
                header = path.read_text(encoding="ascii").splitlines()[0]
                self.assertIn(f"`{header}`", readme, path.name)

    def test_files_readme_and_teaching_tips_name_the_same_sources(self):
        for folder in _folders():
            files = {p.name for p in folder.iterdir() if p.suffix in (".json", ".csv", ".txt")}
            readme = (folder / "README.md").read_text(encoding="utf-8")
            listed = set(re.findall(r"^\| `([\w-]+\.(?:json|csv|txt))` \|", readme, flags=re.M))
            self.assertEqual(listed, files, folder.name)
            goal = push_goal.load(folder.name)
            tips = " ".join(t for sg in goal["subgoals"] for t in sg["teachingTips"])
            for name in files:
                self.assertIn(f"`{name}`", tips, f"{folder.name}: {name} is not in the teaching tips")
            for url in re.findall(r"<(https?://[^>]+)>", readme):
                self.assertIn(url, tips, f"{folder.name}: {url} is not in the teaching tips")

    def test_a_file_with_an_address_on_the_site_is_served_there(self):
        """A README that gives a file an address on the project's own site
        (`.../AI-tutor-Python/data/<name>`): `public/data/<name>` is that file."""
        site = push_goal.GOALS.parents[2] / "public" / "data"
        for folder in _folders():
            readme = (folder / "README.md").read_text(encoding="utf-8")
            for name in re.findall(r"<https://yvanvds\.github\.io/AI-tutor-Python/data/([\w.-]+)>", readme):
                self.assertTrue((site / name).exists(), f"public/data/{name} is missing")
                served = (site / name).read_bytes().replace(b"\r\n", b"\n")
                self.assertEqual(served, (folder / name).read_bytes().replace(b"\r\n", b"\n"), name)

    def test_a_folder_belongs_to_a_goal_file(self):
        for folder in _folders():
            self.assertTrue((push_goal.GOALS / f"{folder.name}.json").exists(), folder.name)


if __name__ == "__main__":
    unittest.main()
