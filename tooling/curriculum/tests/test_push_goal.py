"""Tests for `push_goal.py`: the docs it writes, their order, create-only
pushing, the read-back, and the traject a new root goal goes into (#356).
Standard library only:

    python -m unittest discover -s tooling/curriculum/tests

No test touches the live account: a fake `cosmos` takes the place of
`tooling/evaluation/cosmos.py`, which would read `.env` on import.
"""

from __future__ import annotations

import io
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import push_goal  # noqa: E402

# What `GoalsService._docMap` and `Content.toMap` write.
GOAL_FIELDS = ["id", "type", "title", "description", "parentId", "order", "optional",
               "teachingTips", "allowChains", "objectives", "contentId"]
CONTENT_FIELDS = ["id", "type", "title", "body", "updatedAt"]

ENTRY = {
    "goal": {"id": "functies", "type": "goal", "moduleId": "python-basics", "title": "Functies",
             "description": "Je kan functies schrijven.", "order": 5000, "optional": False, "parentId": None},
    "subgoals": [
        {"id": "tweede", "type": "goal", "parentId": "functies", "title": "Tweede", "description": "d2",
         "order": 2000, "optional": False, "contentId": None, "teachingTips": ["tip"], "allowChains": True,
         "objectives": [{"id": "lo_b", "statement": "Je kan b.", "kind": "reason", "weight": 1.0, "optional": True}]},
        {"id": "eerste", "type": "goal", "parentId": "functies", "title": "Eerste", "description": "d1",
         "order": 1000, "optional": False, "contentId": None, "teachingTips": [], "allowChains": False,
         "objectives": [{"id": "lo_a", "statement": "Je kan a.", "kind": "apply", "weight": 1.0, "optional": False}]},
    ],
}
LESSONS = {
    "eerste": {"title": "Eerste", "body": "<p>een</p>"},
    "tweede": {"title": "Tweede", "body": "<p>twee</p>"},
}


class FakeCosmos:
    """`tooling/evaluation/cosmos.py` over dicts, with an `_etag` per doc
    that every write changes, and `If-Match` on [upsert] as Cosmos checks
    it."""

    class Exists(Exception):
        pass

    class Conflict(Exception):
        pass

    def __init__(self, goals=(), content=(), config=()):
        self.store = {
            "goals": {d["id"]: d for d in goals},
            "content": {d["id"]: d for d in content},
            "config": {d["id"]: dict(d) for d in config},
        }
        self.created: list[str] = []
        self.upserts: list[tuple[str, dict, str | None]] = []
        self._writes = 0
        for d in self.store["config"].values():
            self._stamp(d)
        # Runs between a read and the next upsert: another app's write.
        self.before_upsert = None

    def _stamp(self, d):
        self._writes += 1
        d["_etag"] = f'"etag-{self._writes}"'

    def query(self, coll, sql, params=None, pk=None, cross=True):
        return list(self.store[coll].values())

    def read(self, coll, doc_id, pk):
        d = self.store[coll].get(doc_id)
        return None if d is None else json.loads(json.dumps(d))

    def create(self, coll, doc, pk):
        if doc["id"] in self.store[coll]:
            raise self.Exists(doc["id"])
        self.store[coll][doc["id"]] = dict(doc)
        self.created.append(f"{coll}/{doc['id']}")

    def upsert(self, coll, doc, pk, etag=None):
        if self.before_upsert:
            self.before_upsert(self)
            self.before_upsert = None
        stored = self.store[coll].get(doc["id"])
        if etag and (stored is None or stored.get("_etag") != etag):
            raise self.Conflict(doc["id"])
        self.upserts.append((coll, doc, etag))
        new = {k: v for k, v in doc.items() if not k.startswith("_")}
        self._stamp(new)
        self.store[coll][doc["id"]] = new
        return new


def _trajecten(**roots):
    """`config/trajecten` with the trajecten [roots] names, in that order,
    the first one the default; plus a field this build does not know."""
    return {
        "id": "trajecten",
        "type": "config",
        "defaultTrajectId": next(iter(roots)),
        "note": "kept",
        "trajecten": [{"id": tid, "name": tid.capitalize(), "rootGoalIds": list(ids)} for tid, ids in roots.items()],
    }


def _roots_of(cosmos, tid):
    doc = cosmos.store["config"]["trajecten"]
    return next(t for t in doc["trajecten"] if t["id"] == tid)["rootGoalIds"]


class GoalFile:
    """`load` reads `goals/<name>.json`; the tests hand the entry over directly."""

    def __init__(self, entry):
        self.entry = entry

    def __enter__(self):
        self._load = push_goal.load
        push_goal.load = lambda name, goals_dir=None: self.entry
        return self

    def __exit__(self, *exc):
        push_goal.load = self._load


class BuildDocs(unittest.TestCase):
    def test_docs_have_exactly_the_fields_the_app_writes(self):
        docs, notes = push_goal.build_docs(ENTRY, LESSONS, now="2026-10-05T18:00:00.000000Z")
        self.assertEqual(notes, [])
        for coll, pk, d in docs:
            self.assertEqual(list(d), CONTENT_FIELDS if coll == "content" else GOAL_FIELDS)
            self.assertEqual(d["type"], pk)

    def test_lessons_first_then_subgoals_in_order_and_the_root_last(self):
        docs, _ = push_goal.build_docs(ENTRY, LESSONS)
        self.assertEqual(
            [(coll, d["id"]) for coll, _, d in docs],
            [("content", "eerste"), ("content", "tweede"), ("goals", "eerste"), ("goals", "tweede"), ("goals", "functies")],
        )

    def test_a_subgoal_points_at_the_lesson_with_its_own_id_and_carries_no_module(self):
        docs, _ = push_goal.build_docs(ENTRY, LESSONS)
        sub = next(d for coll, _, d in docs if coll == "goals" and d["id"] == "tweede")
        self.assertEqual((sub["contentId"], sub["parentId"]), ("tweede", "functies"))
        # The trajecten took the place of the modules (#356).
        self.assertNotIn("moduleId", sub)
        self.assertEqual(sub["objectives"], [{"id": "lo_b", "statement": "Je kan b.", "kind": "reason", "weight": 1.0, "optional": True}])
        root = docs[-1][2]
        self.assertEqual((root["parentId"], root["contentId"], root["objectives"], root["order"]), (None, None, [], 5000))

    def test_a_subgoal_without_a_lesson_is_written_unlinked_and_reported(self):
        docs, notes = push_goal.build_docs(ENTRY, {"eerste": LESSONS["eerste"]})
        sub = next(d for coll, _, d in docs if coll == "goals" and d["id"] == "tweede")
        self.assertIsNone(sub["contentId"])
        self.assertEqual([coll for coll, _, _ in docs].count("content"), 1)
        self.assertTrue(any("tweede" in n and "no Dutch lesson" in n for n in notes))


class Commands(unittest.TestCase):
    def test_plan_writes_nothing_and_names_a_root_with_the_same_order(self):
        cosmos = FakeCosmos(goals=[{"id": "lijsten", "parentId": None, "order": 5000}])
        out = io.StringIO()
        with GoalFile(ENTRY):
            _, notes = push_goal.plan(cosmos, "05-functies", out, nl_lessons=LESSONS)
        self.assertEqual(cosmos.created, [])
        self.assertTrue(any("lijsten" in n and "5000" in n for n in notes))

    def test_push_creates_everything_and_reads_it_back_equal(self):
        cosmos = FakeCosmos()
        with GoalFile(ENTRY):
            r = push_goal.push(cosmos, "05-functies", io.StringIO(), nl_lessons=LESSONS)
        self.assertEqual(cosmos.created[-1], "goals/functies")
        self.assertEqual((len(r["created"]), r["exists"], r["different"]), (5, [], {}))

    def test_push_keeps_a_doc_that_is_already_there(self):
        mine = {"id": "eerste", "type": "content", "title": "Eerste", "body": "<p>typed in the app</p>"}
        cosmos = FakeCosmos(content=[mine])
        out = io.StringIO()
        with GoalFile(ENTRY):
            r = push_goal.push(cosmos, "05-functies", out, nl_lessons=LESSONS)
        self.assertEqual(cosmos.store["content"]["eerste"]["body"], "<p>typed in the app</p>")
        self.assertEqual(r["exists"], ["content/eerste"])
        self.assertEqual(r["different"], {"content/eerste": ["body"]})
        self.assertIn("409 KEPT  content/eerste", out.getvalue())

    def test_verify_before_a_push_finds_everything_missing(self):
        with GoalFile(ENTRY):
            r = push_goal.verify(FakeCosmos(), "05-functies", io.StringIO(), nl_lessons=LESSONS)
        self.assertEqual(r["same"], [])
        self.assertEqual(len(r["different"]), 5)
        self.assertTrue(all(diff == ["missing"] for diff in r["different"].values()))


class Traject(unittest.TestCase):
    """#356: once `config/trajecten` is stored, a root goal in no traject
    reaches no class; push puts it at the end of one."""

    def push(self, cosmos, traject=None):
        out = io.StringIO()
        with GoalFile(ENTRY):
            r = push_goal.push(cosmos, "05-functies", out, nl_lessons=LESSONS, traject=traject)
        return r, out.getvalue()

    def test_a_new_root_goal_goes_at_the_end_of_the_default_traject(self):
        cosmos = FakeCosmos(config=[_trajecten(standaard=["lussen"], examen=["lussen"])])
        etag = cosmos.store["config"]["trajecten"]["_etag"]
        r, out = self.push(cosmos)
        self.assertEqual(r["traject"], "added")
        self.assertEqual(_roots_of(cosmos, "standaard"), ["lussen", "functies"])
        self.assertEqual(_roots_of(cosmos, "examen"), ["lussen"])
        # A read-modify-write with If-Match on what was read; the rest stays.
        (coll, written, used) = cosmos.upserts[-1]
        self.assertEqual((coll, used), ("config", etag))
        self.assertEqual(cosmos.store["config"]["trajecten"]["note"], "kept")
        self.assertNotIn("_etag", written)
        self.assertIn("+ functies at the end of Standaard (standaard), after 1 root goal(s)", out)
        # After the goal docs: the root goal is there before a class sees it.
        self.assertEqual(cosmos.created[-1], "goals/functies")

    def test_traject_names_another_one(self):
        cosmos = FakeCosmos(config=[_trajecten(standaard=["lussen"], examen=[])])
        r, _ = self.push(cosmos, traject="examen")
        self.assertEqual(r["traject"], "added")
        self.assertEqual(_roots_of(cosmos, "examen"), ["functies"])
        self.assertEqual(_roots_of(cosmos, "standaard"), ["lussen"])

    def test_a_root_goal_in_a_traject_already_is_left_where_it_is(self):
        cosmos = FakeCosmos(config=[_trajecten(standaard=["functies", "lussen"], examen=[])])
        r, out = self.push(cosmos, traject="examen")
        self.assertEqual(r["traject"], "nothing")
        self.assertEqual(cosmos.upserts, [])
        self.assertIn("functies is in Standaard already", out)

    def test_without_the_doc_nothing_is_written(self):
        cosmos = FakeCosmos()
        r, out = self.push(cosmos)
        self.assertEqual(r["traject"], "nothing")
        self.assertEqual(cosmos.upserts, [])
        self.assertNotIn("trajecten", cosmos.store["config"])
        self.assertIn("every root goal follows in order", out)

    def test_an_unknown_traject_stops_push_before_it_writes_anything(self):
        cosmos = FakeCosmos(config=[_trajecten(standaard=["lussen"])])
        with self.assertRaises(push_goal.UnknownTraject):
            self.push(cosmos, traject="examne")
        self.assertEqual((cosmos.created, cosmos.upserts), ([], []))

    def test_a_change_between_read_and_write_is_a_conflict_and_writes_nothing(self):
        cosmos = FakeCosmos(config=[_trajecten(standaard=["lussen"])])

        def teacher(c):
            # The teacher reorders in the app meanwhile.
            doc = c.store["config"]["trajecten"]
            doc["trajecten"][0]["rootGoalIds"] = ["lussen", "lijsten"]
            c._stamp(doc)

        cosmos.before_upsert = teacher
        r, out = self.push(cosmos)
        self.assertEqual(r["traject"], "conflict")
        self.assertEqual(_roots_of(cosmos, "standaard"), ["lussen", "lijsten"])
        self.assertIn("412 CONFLICT", out)

    def test_plan_says_what_it_would_add_and_writes_nothing(self):
        cosmos = FakeCosmos(config=[_trajecten(standaard=["lussen"], examen=[])])
        out = io.StringIO()
        with GoalFile(ENTRY):
            push_goal.plan(cosmos, "05-functies", out, nl_lessons=LESSONS, traject="examen")
        self.assertIn("+ functies at the end of Examen (examen), after 0 root goal(s)", out.getvalue())
        self.assertEqual((cosmos.created, cosmos.upserts), ([], []))

        out = io.StringIO()
        with GoalFile(ENTRY):
            _, notes = push_goal.plan(cosmos, "05-functies", out, nl_lessons=LESSONS, traject="weg")
        self.assertTrue(any("'weg' does not exist" in n for n in notes))


if __name__ == "__main__":
    unittest.main()
