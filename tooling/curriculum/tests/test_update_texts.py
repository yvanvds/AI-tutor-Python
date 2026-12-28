"""Tests for `update_texts.py`: which texts count as changed, and what it
writes and leaves alone. Standard library only:

    python -m unittest discover -s tooling/curriculum/tests

No test touches the live account: a fake `cosmos` stands in.
"""

from __future__ import annotations

import io
import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import update_texts  # noqa: E402

NOW = "2026-12-28T10:00:00.000000Z"
OLD_MD = "# quiz\n\n## 00 Start\n\nYou: tutor.\n\n## 05 Variety\n\n### VARIETY\n\nold\n\n# hint\n\n## 05 Variety\n\nold\n"
NEW_MD = OLD_MD.replace("### VARIETY\n\nold", "### VARIETY\n\nnew\n\nmore")


def goal_file(*tips: str) -> dict:
    return {"goal": {"id": "g"}, "subgoals": [{"id": "print", "teachingTips": list(tips)}]}


TIP = update_texts.tip_changes(goal_file("a", "old tip", "c"), goal_file("a", "new tip", "c"))
SECTION = update_texts.section_changes(OLD_MD, NEW_MD)


class FakeCosmos:
    class Conflict(Exception):
        pass

    def __init__(self, tip="old tip"):
        self.docs = {
            ("goals", "print"): {
                "id": "print", "type": "goal", "title": "Print", "teachingTips": ["a", tip, "edited in the app"], "_etag": "g1",
            },
            ("instructions", "quiz"): {
                "id": "quiz", "type": "instruction", "sections": {"00 Start": "You: tutor.", "05 Variety": "### VARIETY\n\nold"},
                "updatedAt": "2026-10-08T08:00:00Z", "_etag": "i1",
            },
        }
        self.writes: list[tuple[str, str]] = []
        self.changed_meanwhile = False

    def read(self, coll, doc_id, pk):
        d = self.docs.get((coll, doc_id))
        return json.loads(json.dumps(d)) if d and d["type"] == pk else None

    def upsert(self, coll, doc, pk, etag=None):
        if self.changed_meanwhile or etag != self.docs[(coll, doc["id"])]["_etag"]:
            raise self.Conflict(doc["id"])
        self.docs[(coll, doc["id"])] = {**doc, "_etag": etag + "+"}
        self.writes.append((coll, doc["id"]))


class UpdateTextsTest(unittest.TestCase):
    def run_it(self, cosmos, changes, apply):
        out = io.StringIO()
        with tempfile.TemporaryDirectory() as tmp:
            code = update_texts.run(cosmos, changes, apply, out=out, backups=Path(tmp), now=NOW)
            saved = [json.loads(p.read_text(encoding="utf-8")) for p in Path(tmp).iterdir()]
        return code, out.getvalue(), saved

    def test_only_rewritten_texts_are_changes(self):
        self.assertEqual(TIP, [("goals", "print", 1, "old tip", "new tip")])
        self.assertEqual(
            SECTION, [("instructions", "quiz", "05 Variety", "### VARIETY\n\nold", "### VARIETY\n\nnew\n\nmore")]
        )

    def test_an_added_tip_stops_the_run(self):
        with self.assertRaises(ValueError):
            update_texts.tip_changes(goal_file("a"), goal_file("a", "b"))

    def test_a_header_in_a_code_fence_is_text(self):
        parsed = update_texts.parse_instructions("# d\n\n## 01 A\n\n```\n# not a doc\n## nor a section\n```\nend\n")
        self.assertEqual(parsed, {"d": {"01 A": "```\n# not a doc\n## nor a section\n```\nend"}})

    def test_the_dry_run_shows_both_texts_and_writes_nothing(self):
        cosmos = FakeCosmos()
        code, out, saved = self.run_it(cosmos, TIP + SECTION, apply=False)
        self.assertEqual((code, cosmos.writes, saved), (0, [], []))
        for text in ("old tip", "new tip", "2 docs would change, nothing written"):
            self.assertIn(text, out)

    def test_apply_writes_only_the_rewritten_texts_after_a_backup(self):
        cosmos = FakeCosmos()
        code, out, saved = self.run_it(cosmos, TIP + SECTION, apply=True)
        self.assertEqual(code, 0, out)
        goal = cosmos.docs[("goals", "print")]
        self.assertEqual(goal["teachingTips"], ["a", "new tip", "edited in the app"])
        self.assertEqual(goal["title"], "Print")
        self.assertNotIn("updatedAt", goal)
        quiz = cosmos.docs[("instructions", "quiz")]
        self.assertEqual(quiz["sections"], {"00 Start": "You: tutor.", "05 Variety": "### VARIETY\n\nnew\n\nmore"})
        self.assertEqual(quiz["updatedAt"], NOW)
        self.assertEqual([e["doc"].get("teachingTips") for e in saved[0]], [["a", "old tip", "edited in the app"], None])
        self.assertIn("2/2 docs", out)

        again, out, saved = self.run_it(cosmos, TIP + SECTION, apply=True)
        self.assertEqual((again, len(cosmos.writes), saved), (0, 2, []))
        self.assertIn("already new", out)

    def test_a_text_edited_in_the_app_leaves_the_doc_alone(self):
        cosmos = FakeCosmos(tip="the teacher's own")
        code, out, _ = self.run_it(cosmos, TIP, apply=True)
        self.assertEqual((code, cosmos.writes), (1, []))
        self.assertIn("OTHER TEXT", out)

    def test_a_doc_saved_in_between_is_not_overwritten(self):
        cosmos = FakeCosmos()
        cosmos.changed_meanwhile = True
        code, out, _ = self.run_it(cosmos, TIP, apply=True)
        self.assertEqual((code, cosmos.writes), (1, []))
        self.assertIn("412 CONFLICT", out)

    def test_a_doc_that_is_not_live_is_reported(self):
        cosmos = FakeCosmos()
        del cosmos.docs[("goals", "print")]
        code, out, _ = self.run_it(cosmos, TIP, apply=True)
        self.assertEqual((code, cosmos.writes), (1, []))
        self.assertIn("MISSING", out)


if __name__ == "__main__":
    unittest.main()
