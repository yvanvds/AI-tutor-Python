"""Brings the live lessons of one goal in line with the lesson files, when a
lesson that is already live got a figure (#364).

`push_goal.py` only creates. This script changes: for every subgoal of the
goal it compares the live Dutch lesson (container `content`) with the file
in `lessons/NN-<goal-id>/`, and where they differ it writes the file — and
with it the English translation (`translations`, doc `content_<id>`), which
carries the `sourceHash` of the Dutch text and would otherwise go stale.

    python tooling/curriculum/update_lessons.py plan 07-grafieken   # dry run
    python tooling/curriculum/update_lessons.py push 07-grafieken   # write, then verify

It only writes a lesson whose live text equals the file once the figures
(`<svg>…</svg>`) are taken out of the file: then the figure is all that is
new. A lesson that differs in any other way was edited, in the app or in
the file, and is left alone and reported; decide by hand which side is
right (the Lesinhoud editor, or `--also-text` to let the file win).

Every write carries `If-Match` on the doc's `_etag`: a lesson saved in the
app between the read and the write is not overwritten. Subgoals, learning
objectives and beliefs are not touched.

Standard library only; the Cosmos client is `tooling/evaluation/cosmos.py`.
"""

from __future__ import annotations

import argparse
import datetime as dt
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tooling" / "translations"))
sys.path.insert(0, str(ROOT / "tooling" / "curriculum"))
from translations import LANGUAGE, lessons, norm, source_hash  # noqa: E402

import push_goal  # noqa: E402

_SVG = re.compile(r"\s*<svg\b[\s\S]*?</svg>\s*")


def without_figures(body: str) -> str:
    """[body] with every figure taken out, whitespace around it collapsed."""
    return re.sub(r"\n{2,}", "\n\n", _SVG.sub("\n\n", norm(body))).strip()


def _now() -> str:
    return dt.datetime.now(dt.timezone.utc).isoformat(timespec="microseconds").replace("+00:00", "Z")


def changes(cosmos, name: str, nl_lessons: dict, en_lessons: dict, also_text: bool = False, goals_dir: Path | None = None):
    """Per subgoal of goal [name]: `(id, state, live content doc, live
    translation doc)`, with state `same`, `figure` (only figures are new),
    `text` (the text differs too), `missing` (no live lesson) or `no file`."""
    out = []
    for sg in sorted(push_goal.load(name, goals_dir).get("subgoals") or [], key=lambda s: s.get("order") or 0):
        sid = sg["id"]
        live = cosmos.read("content", sid, push_goal.CONTENT_PK)
        tr = cosmos.read("translations", f"content_{sid}", LANGUAGE)
        nl = nl_lessons.get(sid)
        if nl is None:
            state = "no file"
        elif live is None:
            state = "missing"
        elif norm(live.get("body") or "").strip() == nl["body"] and norm(live.get("title") or "").strip() == nl["title"]:
            en = en_lessons.get(sid)
            current = tr is not None and en is not None and tr.get("body") == en["body"] and tr.get("sourceHash") == source_hash(live.get("title") or "", live.get("body") or "")
            state = "same" if current or en is None else "translation"
        elif without_figures(live.get("body") or "") == without_figures(nl["body"]) and norm(live.get("title") or "").strip() == nl["title"]:
            state = "figure"
        else:
            state = "text"
        out.append((sid, state, live, tr))
    return out


def plan(cosmos, name: str, out=sys.stdout, nl_lessons=None, en_lessons=None, also_text=False, goals_dir=None):
    nl_lessons = lessons("nl") if nl_lessons is None else nl_lessons
    en_lessons = lessons(LANGUAGE) if en_lessons is None else en_lessons
    rows = changes(cosmos, name, nl_lessons, en_lessons, also_text, goals_dir)
    says = {
        "same": "equal to the file",
        "translation": "Dutch equal; the English translation differs from its file",
        "figure": "the file adds figures; the text is equal",
        "text": "the TEXT differs from the file" + ("; the file wins (--also-text)" if also_text else "; left alone"),
        "missing": "not live; use push_goal.py",
        "no file": "no lesson file",
    }
    for sid, state, live, _ in rows:
        n = len(_SVG.findall(nl_lessons[sid]["body"])) if sid in nl_lessons else 0
        print(f"{state:12} {sid:28} {says[state]}" + (f" ({n} figure{'s' if n != 1 else ''})" if state == "figure" else ""), file=out)
    return rows


def push(cosmos, name: str, out=sys.stdout, nl_lessons=None, en_lessons=None, also_text=False, goals_dir=None, now=None) -> dict:
    nl_lessons = lessons("nl") if nl_lessons is None else nl_lessons
    en_lessons = lessons(LANGUAGE) if en_lessons is None else en_lessons
    rows = plan(cosmos, name, out, nl_lessons, en_lessons, also_text, goals_dir)
    now = now or _now()
    written, conflicts, skipped = [], [], []
    for sid, state, live, tr in rows:
        if state in ("same", "missing", "no file") or (state == "text" and not also_text):
            if state == "text":
                skipped.append(sid)
            continue
        nl, en = nl_lessons[sid], en_lessons.get(sid)
        try:
            if state != "translation":
                cosmos.upsert(
                    "content",
                    {"id": sid, "type": push_goal.CONTENT_PK, "title": nl["title"], "body": nl["body"], "updatedAt": now},
                    pk=push_goal.CONTENT_PK,
                    etag=live["_etag"],
                )
                written.append(f"content/{sid}")
            if en is not None:
                doc = {
                    "id": f"content_{sid}",
                    "language": LANGUAGE,
                    "kind": "content",
                    "refId": sid,
                    "title": en["title"],
                    "body": en["body"],
                    "sourceHash": source_hash(nl["title"], nl["body"]),
                    "updatedAt": now,
                }
                if tr is None:
                    cosmos.create("translations", doc, pk=LANGUAGE)
                else:
                    cosmos.upsert("translations", doc, pk=LANGUAGE, etag=tr["_etag"])
                written.append(f"translations/content_{sid}")
        except cosmos.Conflict:
            conflicts.append(sid)
    print(f"\nwritten {len(written)} docs", file=out)
    for sid in conflicts:
        print(f"412 CONFLICT {sid}: changed meanwhile; not overwritten. Plan again.", file=out)
    for sid in skipped:
        print(f"SKIPPED   {sid}: its text differs from the file", file=out)
    after = changes(cosmos, name, nl_lessons, en_lessons, also_text, goals_dir)
    left = [sid for sid, state, _, _ in after if state != "same"]
    print(f"read back: {len(after) - len(left)}/{len(after)} lessons equal to the files, translation included", file=out)
    for sid in left:
        print(f"DIFFERS   {sid}", file=out)
    return {"written": written, "conflicts": conflicts, "skipped": skipped, "differs": left}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("command", choices=["plan", "push"])
    ap.add_argument("goal", help="the goal file's name without .json, e.g. 07-grafieken")
    ap.add_argument("--also-text", action="store_true", help="also write a lesson whose text differs from the live one: the file wins")
    args = ap.parse_args(argv)
    cosmos = push_goal._cosmos()
    if args.command == "plan":
        plan(cosmos, args.goal, also_text=args.also_text)
        return 0
    r = push(cosmos, args.goal, also_text=args.also_text)
    return 1 if r["differs"] or r["conflicts"] else 0


if __name__ == "__main__":
    sys.exit(main())
