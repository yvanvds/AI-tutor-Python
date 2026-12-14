"""Tests for `curriculum.check_live`: LIVE_GOALS against the live `goals`
container, with goals that stay off the site on purpose (OFF_SITE, #395).
A fake Cosmos answers the one query; standard library only:

    python -m unittest discover -s tooling/site/tests
"""

from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))

import curriculum  # noqa: E402


class _FakeCosmos:
    def __init__(self, rows):
        self.rows = rows

    def query(self, container, sql, pk=None):
        return self.rows


def _write_goal(folder: Path, name: str, root: str, subgoals: list[str]) -> None:
    entry = {"goal": {"id": root}, "subgoals": [{"id": s} for s in subgoals]}
    (folder / f"{name}.json").write_text(json.dumps(entry), encoding="utf-8")


def _rows(root: str, subgoals: list[str]) -> list[dict]:
    return [{"id": root, "parentId": None}] + [{"id": s, "parentId": root} for s in subgoals]


class CheckLiveTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.goals = Path(self.tmp.name)
        _write_goal(self.goals, "01-a", "a", ["a1", "a2"])
        _write_goal(self.goals, "02-b", "b", ["b1"])

    def tearDown(self):
        self.tmp.cleanup()

    def check(self, names, rows, off_site):
        return curriculum.check_live(names, self.goals, _FakeCosmos(rows), off_site)

    def test_a_live_goal_off_the_site_is_not_missing(self):
        rows = _rows("a", ["a1", "a2"]) + _rows("b", ["b1"])
        self.assertEqual(self.check(["01-a"], rows, {"02-b": "one traject only"}), [])

    def test_a_live_goal_neither_listed_nor_off_the_site_is_missing(self):
        rows = _rows("a", ["a1", "a2"]) + _rows("b", ["b1"])
        self.assertEqual(self.check(["01-a"], rows, {}), ["b is live but 02-b is not listed"])

    def test_the_subgoals_of_a_goal_off_the_site_are_still_compared(self):
        rows = _rows("a", ["a1", "a2"]) + _rows("b", ["b1", "b2"])
        problems = self.check(["01-a"], rows, {"02-b": "one traject only"})
        self.assertEqual(len(problems), 1)
        self.assertIn("b: subgoals differ", problems[0])

    def test_every_goal_off_the_site_has_a_goal_file_and_is_not_listed(self):
        files = {p.stem for p in curriculum.GOALS.glob("*.json")}
        for name in curriculum.OFF_SITE:
            self.assertIn(name, files)
            self.assertNotIn(name, curriculum.LIVE_GOALS)


if __name__ == "__main__":
    unittest.main()
