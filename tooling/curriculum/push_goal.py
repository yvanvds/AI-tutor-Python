"""Writes one authored goal to the live curriculum: the Dutch lesson of every
subgoal (container `content`), the subgoals and the root goal (`goals`).

The goal lives in the repo as `goals/NN-<goal-id>.json`, its lessons in
`lessons/NN-<goal-id>/`. The result is what importing the goal file in the
app (Add) and uploading each lesson in Lesinhoud gives, without the clicking.

    python tooling/curriculum/push_goal.py plan 05-functies     # dry run
    python tooling/curriculum/push_goal.py push 05-functies     # create only, then verify
    python tooling/curriculum/push_goal.py verify 05-functies   # read back, compare
    python tooling/curriculum/push_goal.py push 05-functies --traject <id>

`push` uses create, never upsert: a doc that is already there is kept and
listed. It is for a *new* goal. Changing a live goal goes through the app's
import (Replace) — student belief is keyed on the subgoal and LO ids, so an
edit there is a decision, not a sync.

Lessons are written first, then the subgoals, the root goal last: a root
without subgoals is never visible, so students get the goal in one piece.

The traject (#356): a class sees the root goals of its traject
(`config/trajecten`). Once that doc is stored, a root goal in no traject
reaches no class. So after the docs, `push` puts the root goal at the end
of a traject — `--traject <id>`, by default the default traject — when it
is in no traject yet: a read-modify-write of `config/trajecten` with
`If-Match`, as the app writes it (unknown fields kept). A root goal that is
in a traject already is left where it is. Without the doc nothing is
written: every root goal then follows in `order`. `plan` says what it would
add; a `--traject` that is not there stops `push` before it writes
anything.

The English texts follow with `tooling/translations/translations.py push`,
which only accepts a translation once the live Dutch text equals the files.

Standard library only; the Cosmos client is `tooling/evaluation/cosmos.py`.
"""

from __future__ import annotations

import argparse
import copy
import datetime as dt
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tooling" / "translations"))
from translations import GENERATOR, lessons  # noqa: E402

GOALS = GENERATOR / "goals"

GOAL_PK = "goal"
CONTENT_PK = "content"
CONFIG_PK = "config"
TRAJECTEN_ID = "trajecten"

# `kDefaultTrajectId`: the default traject when the doc does not name one.
DEFAULT_TRAJECT_ID = "standaard"


class UnknownTraject(Exception):
    """`--traject` names a traject that is not in `config/trajecten`."""


def _cosmos():
    """The REST client. Imported late: it reads `.env` on import."""
    sys.path.insert(0, str(ROOT / "tooling" / "evaluation"))
    import cosmos

    return cosmos


def _now() -> str:
    """As Dart's `DateTime.now().toUtc().toIso8601String()`."""
    return dt.datetime.now(dt.timezone.utc).isoformat(timespec="microseconds").replace("+00:00", "Z")


def load(name: str, goals_dir: Path | None = None) -> dict:
    """The `{goal, subgoals}` entry of `goals/<name>.json`."""
    return json.loads(((goals_dir or GOALS) / f"{name}.json").read_text(encoding="utf-8"))


# ---- the docs ------------------------------------------------------------------


def _goal_doc(node: dict, parent_id: str | None, content_id: str | None) -> dict:
    """Field for field `GoalsService._docMap`. No `moduleId` since #356: the
    trajecten took the place of the modules."""
    return {
        "id": node["id"],
        "type": GOAL_PK,
        "title": node.get("title") or "",
        "description": node.get("description"),
        "parentId": parent_id,
        "order": int(node.get("order") or 0),
        "optional": bool(node.get("optional", False)),
        "teachingTips": list(node.get("teachingTips") or []),
        "allowChains": bool(node.get("allowChains", False)),
        "objectives": [
            {
                "id": o["id"],
                "statement": o["statement"],
                "kind": o["kind"],
                "weight": float(o.get("weight", 1.0)),
                "optional": bool(o.get("optional", False)),
            }
            for o in node.get("objectives") or []
        ],
        "contentId": content_id,
    }


def build_docs(entry: dict, nl_lessons: dict[str, dict], now: str | None = None) -> tuple[list[tuple[str, str, dict]], list[str]]:
    """The docs to write as `(container, partition key, doc)`, in writing
    order, and what the teacher should know before writing them.

    A lesson is `Content.toMap`: its id mirrors the subgoal id, and the
    subgoal's `contentId` points at it. A subgoal without a lesson file is
    written unlinked.
    """
    now = now or _now()
    root = entry["goal"]
    subgoals = sorted(entry.get("subgoals") or [], key=lambda s: s.get("order") or 0)
    notes: list[str] = []
    content_docs, subgoal_docs = [], []
    for sg in subgoals:
        if sg.get("parentId") != root["id"]:
            notes.append(f"subgoal {sg['id']}: parentId {sg.get('parentId')!r} is not the goal {root['id']!r}; written under the goal")
        if not sg.get("objectives"):
            notes.append(f"subgoal {sg['id']}: no learning objectives — the conductor blocks it")
        lesson = nl_lessons.get(sg["id"])
        if lesson is None:
            notes.append(f"subgoal {sg['id']}: no Dutch lesson file — written without a lesson")
        else:
            if lesson["title"] != sg.get("title"):
                notes.append(f"subgoal {sg['id']}: the lesson is titled {lesson['title']!r}, the subgoal {sg.get('title')!r}")
            content_docs.append(
                (
                    "content",
                    CONTENT_PK,
                    {"id": sg["id"], "type": CONTENT_PK, "title": lesson["title"], "body": lesson["body"], "updatedAt": now},
                )
            )
        subgoal_docs.append(("goals", GOAL_PK, _goal_doc(sg, root["id"], sg["id"] if lesson else None)))
    root_doc = ("goals", GOAL_PK, _goal_doc({**root, "teachingTips": [], "objectives": [], "allowChains": False}, None, None))
    return content_docs + subgoal_docs + [root_doc], notes


def _same(stored: dict | None, doc: dict) -> list[str]:
    """The fields in which [stored] differs from [doc]; `updatedAt` is the
    moment of writing and is not compared."""
    if stored is None:
        return ["missing"]
    return [k for k, v in doc.items() if k != "updatedAt" and stored.get(k) != v]


# ---- the traject -------------------------------------------------------------------


def traject_update(doc: dict | None, root_id: str, traject_id: str | None = None,
                   now: str | None = None) -> tuple[dict | None, str]:
    """What a push of root goal [root_id] does to the stored
    `config/trajecten` [doc] (#356): the doc to write, `None` for nothing,
    and one line that says so. [traject_id] `None` is the default traject
    (`defaultTrajectId`).

    Without the doc: nothing — every root goal follows in `order`. A root
    goal in any traject already: nothing. Else it goes at the end of the
    traject; every other field of the doc stays as it is.

    Raises [UnknownTraject] for a traject that is not in the doc."""
    if doc is None:
        return None, "traject  no config/trajecten: every root goal follows in order; nothing to add"
    trajecten = [t for t in doc.get("trajecten") or [] if isinstance(t, dict)]
    tid = traject_id or doc.get("defaultTrajectId") or DEFAULT_TRAJECT_ID
    target = next((t for t in trajecten if t.get("id") == tid), None)
    if target is None:
        raise UnknownTraject(tid)
    holding = [t.get("name") or t.get("id") for t in trajecten if root_id in (t.get("rootGoalIds") or [])]
    if holding:
        return None, f"traject  {root_id} is in {', '.join(holding)} already; nothing to add"
    new = copy.deepcopy({k: v for k, v in doc.items() if not k.startswith("_")})
    for t in new["trajecten"]:
        if isinstance(t, dict) and t.get("id") == tid:
            t["rootGoalIds"] = [*(t.get("rootGoalIds") or []), root_id]
    new["updatedAt"] = now or _now()
    after = len(target.get("rootGoalIds") or [])
    return new, f"traject  + {root_id} at the end of {target.get('name') or tid} ({tid}), after {after} root goal(s)"


def _read_trajecten(cosmos) -> dict | None:
    return cosmos.read("config", TRAJECTEN_ID, CONFIG_PK)


# ---- the commands ------------------------------------------------------------------


def plan(cosmos, name: str, out=sys.stdout, goals_dir: Path | None = None, nl_lessons: dict | None = None,
         traject: str | None = None):
    entry = load(name, goals_dir)
    docs, notes = build_docs(entry, nl_lessons if nl_lessons is not None else lessons("nl"))
    live_goals = {g["id"]: g for g in cosmos.query("goals", "SELECT * FROM c", pk=GOAL_PK)}
    live_content = {c["id"] for c in cosmos.query("content", "SELECT c.id FROM c", pk=CONTENT_PK)}
    root = entry["goal"]
    for g in live_goals.values():
        if g.get("parentId") is None and g["id"] != root["id"] and g.get("order") == root.get("order"):
            notes.append(f"goal {g['id']} already has order {root.get('order')}: the two would sort arbitrarily")
    for coll, _, d in docs:
        there = d["id"] in (live_content if coll == "content" else live_goals)
        what = "lesson " if coll == "content" else ("goal   " if d["parentId"] is None else "subgoal")
        extra = f"{len(d['body'])} chars" if coll == "content" else (f"{len(d['objectives'])} LOs, lesson: {d['contentId'] or 'none'}" if d["parentId"] else f"order {d['order']}")
        print(f"{'EXISTS' if there else 'create'}  {coll:8} {what} {d['id']:28} {extra}", file=out)
    print(f"\n{len(docs)} docs for goal `{root['id']}` ({root.get('title')})", file=out)
    try:
        _, line = traject_update(_read_trajecten(cosmos), root["id"], traject)
        print(line, file=out)
    except UnknownTraject as e:
        notes.append(f"traject {e.args[0]!r} does not exist: push stops before it writes anything")
    for n in notes:
        print(f"NOTE  {n}", file=out)
    return docs, notes


def push(cosmos, name: str, out=sys.stdout, goals_dir: Path | None = None, nl_lessons: dict | None = None,
         traject: str | None = None) -> dict:
    """Creates every doc of [plan], in order; one that exists is kept and
    listed. Then puts the root goal at the end of [traject] (the default one
    when `None`) if it is in no traject yet ([traject_update]).

    Raises [UnknownTraject], before it writes anything, for a traject that
    is not in `config/trajecten`."""
    docs, notes = plan(cosmos, name, out, goals_dir, nl_lessons, traject)
    root_id = docs[-1][2]["id"]
    # Checked before the first write: a typo in --traject writes nothing.
    traject_update(_read_trajecten(cosmos), root_id, traject)
    created, exists = [], []
    for coll, pk, d in docs:
        try:
            cosmos.create(coll, d, pk=pk)
            created.append(f"{coll}/{d['id']}")
        except cosmos.Exists:
            exists.append(f"{coll}/{d['id']}")
    print(f"\ncreated {len(created)}/{len(docs)}", file=out)
    for i in exists:
        print(f"409 KEPT  {i}: already there; not overwritten", file=out)
    added = _add_to_traject(cosmos, root_id, traject, out)
    return {"created": created, "exists": exists, "notes": notes, "traject": added,
            **verify(cosmos, name, out, goals_dir, nl_lessons)}


def _add_to_traject(cosmos, root_id: str, traject: str | None, out) -> str:
    """The traject step of [push], read fresh and written with `If-Match`:
    `added`, `nothing` or `conflict` (the doc changed between the read and
    the write; nothing written — push again)."""
    doc = _read_trajecten(cosmos)
    new, line = traject_update(doc, root_id, traject)
    if new is None:
        print(f"\n{line}", file=out)
        return "nothing"
    try:
        cosmos.upsert("config", new, pk=CONFIG_PK, etag=doc.get("_etag"))
    except cosmos.Conflict:
        print("\n412 CONFLICT config/trajecten changed meanwhile; nothing written. Push again.", file=out)
        return "conflict"
    print(f"\n{line}", file=out)
    return "added"


def verify(cosmos, name: str, out=sys.stdout, goals_dir: Path | None = None, nl_lessons: dict | None = None) -> dict:
    """Reads every doc back and compares it with the files."""
    docs, _ = build_docs(load(name, goals_dir), nl_lessons if nl_lessons is not None else lessons("nl"))
    same, different = [], {}
    for coll, pk, d in docs:
        diff = _same(cosmos.read(coll, d["id"], pk), d)
        if diff:
            different[f"{coll}/{d['id']}"] = diff
        else:
            same.append(f"{coll}/{d['id']}")
    print(f"\nread back: {len(same)}/{len(docs)} docs equal to the files", file=out)
    for i, diff in different.items():
        print(f"DIFFERS   {i}: {', '.join(diff)}", file=out)
    return {"same": same, "different": different}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("command", choices=["plan", "push", "verify"])
    ap.add_argument("goal", help="the goal file's name without .json, e.g. 05-functies")
    ap.add_argument("--traject", help="the traject the root goal goes into when it is in none (#356); "
                                      "by default the default traject")
    args = ap.parse_args(argv)
    cosmos = _cosmos()
    try:
        if args.command == "plan":
            plan(cosmos, args.goal, traject=args.traject)
            return 0
        r = push(cosmos, args.goal, traject=args.traject) if args.command == "push" else verify(cosmos, args.goal)
    except UnknownTraject as e:
        print(f"stopped, nothing written: no traject {e.args[0]!r} in config/trajecten", file=sys.stderr)
        return 2
    return 1 if r["different"] or r.get("traject") == "conflict" else 0


if __name__ == "__main__":
    sys.exit(main())
