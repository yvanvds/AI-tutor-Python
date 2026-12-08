"""Tests for `update_lessons.py`: which live lessons it writes, which it
leaves alone, and what it does to the translation. Standard library only:

    python -m unittest discover -s tooling/curriculum/tests

No test touches the live account: a fake `cosmos` stands in.
"""

from __future__ import annotations

import io
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import push_goal  # noqa: E402
import update_lessons  # noqa: E402
from translations import source_hash  # noqa: E402

SVG = '<svg viewBox="0 0 10 10" width="100%" role="img">\n<title>t</title>\n</svg>'
OLD = "<p>een</p>\n\n<pre><code>x = 1</code></pre>\n\n<p>twee</p>"
NEW = f"<p>een</p>\n\n<pre><code>x = 1</code></pre>\n\n{SVG}\n\n<p>twee</p>"
ENTRY = {
    "goal": {"id": "g", "title": "G", "order": 1000, "parentId": None},
    "subgoals": [{"id": "les", "parentId": "g", "title": "Les", "order": 1000, "objectives": []}],
}
NL = {"les": {"title": "Les", "body": NEW}}
EN = {"les": {"title": "Lesson", "body": NEW.replace("een", "one").replace("twee", "two")}}


class FakeCosmos:
    class Conflict(Exception):
        pass

    class Exists(Exception):
        pass

    def __init__(self, content_body=OLD, translation=True):
        self.docs = {("content", "les"): {"id": "les", "type": "content", "title": "Les", "body": content_body, "_etag": "c1"}}
        if translation:
            self.docs[("translations", "content_les")] = {
                "id": "content_les", "language": "en", "kind": "content", "refId": "les", "title": "Lesson",
                "body": "<p>one</p>", "sourceHash": source_hash("Les", content_body), "_etag": "t1",
            }
        self.writes: list[tuple] = []
        self.changed_meanwhile = False

    def read(self, coll, doc_id, pk):
        d = self.docs.get((coll, doc_id))
        return dict(d) if d else None

    def upsert(self, coll, doc, pk, etag=None):
        stored = self.docs.get((coll, doc["id"]))
        if self.changed_meanwhile or (stored and etag != stored["_etag"]):
            raise self.Conflict(doc["id"])
        self.docs[(coll, doc["id"])] = {**doc, "_etag": (etag or "") + "+"}
        self.writes.append((coll, doc["id"]))

    def create(self, coll, doc, pk):
        if (coll, doc["id"]) in self.docs:
            raise self.Exists(doc["id"])
        self.docs[(coll, doc["id"])] = {**doc, "_etag": "new"}
        self.writes.append((coll, doc["id"]))


class UpdateLessons(unittest.TestCase):
    def setUp(self):
        self._load = push_goal.load
        push_goal.load = lambda name, goals_dir=None: ENTRY

    def tearDown(self):
        push_goal.load = self._load

    def run_push(self, cosmos, **kw):
        return update_lessons.push(cosmos, "01-g", io.StringIO(), NL, EN, now="2026-12-08T10:00:00.000000Z", **kw)

    def test_without_figures_takes_only_the_figure_out(self):
        self.assertEqual(update_lessons.without_figures(NEW), OLD)

    def test_plan_writes_nothing(self):
        cosmos = FakeCosmos()
        rows = update_lessons.plan(cosmos, "01-g", io.StringIO(), NL, EN)
        self.assertEqual([(sid, state) for sid, state, _, _ in rows], [("les", "figure")])
        self.assertEqual(cosmos.writes, [])

    def test_a_lesson_that_only_gained_a_figure_is_written_with_its_translation(self):
        cosmos = FakeCosmos()
        r = self.run_push(cosmos)
        self.assertEqual(cosmos.writes, [("content", "les"), ("translations", "content_les")])
        self.assertEqual(cosmos.docs[("content", "les")]["body"], NEW)
        tr = cosmos.docs[("translations", "content_les")]
        self.assertEqual((tr["body"], tr["sourceHash"]), (EN["les"]["body"], source_hash("Les", NEW)))
        self.assertEqual(sorted(k for k in tr if k != "_etag"), ["body", "id", "kind", "language", "refId", "sourceHash", "title", "updatedAt"])
        self.assertEqual((r["differs"], r["conflicts"], r["skipped"]), ([], [], []))

    def test_a_second_push_writes_nothing(self):
        cosmos = FakeCosmos()
        self.run_push(cosmos)
        cosmos.writes.clear()
        self.run_push(cosmos)
        self.assertEqual(cosmos.writes, [])

    def test_a_lesson_edited_in_the_app_is_left_alone(self):
        cosmos = FakeCosmos(content_body=OLD.replace("twee", "twee, aangepast in de app"))
        r = self.run_push(cosmos)
        self.assertEqual(cosmos.writes, [])
        self.assertEqual((r["skipped"], r["differs"]), (["les"], ["les"]))

    def test_also_text_lets_the_file_win(self):
        cosmos = FakeCosmos(content_body=OLD.replace("twee", "drie"))
        r = self.run_push(cosmos, also_text=True)
        self.assertEqual(cosmos.docs[("content", "les")]["body"], NEW)
        self.assertEqual(r["differs"], [])

    def test_a_lesson_saved_meanwhile_is_not_overwritten(self):
        cosmos = FakeCosmos()
        cosmos.changed_meanwhile = True
        r = self.run_push(cosmos)
        self.assertEqual(cosmos.docs[("content", "les")]["body"], OLD)
        self.assertEqual(r["conflicts"], ["les"])

    def test_a_missing_translation_is_created(self):
        cosmos = FakeCosmos(translation=False)
        self.run_push(cosmos)
        self.assertEqual(cosmos.docs[("translations", "content_les")]["_etag"], "new")


if __name__ == "__main__":
    unittest.main()
