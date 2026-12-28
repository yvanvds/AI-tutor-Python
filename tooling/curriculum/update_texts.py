"""Brings live teaching tips and prompt sections in line with the repo, when
a text that is already live was rewritten there (#399).

The tips of a subgoal live in the `goals` container, the prompt sections in
`instructions`; the repo keeps them in `goals/NN-<goal-id>.json` and
`instructions-export.md`. The app's import replaces a whole goal or every
prompt. This script writes only what the repo changed since a commit:

    python tooling/curriculum/update_texts.py --base <commit>            # dry run
    python tooling/curriculum/update_texts.py --base <commit> --apply    # write, then read back

`--base` is the commit whose texts are live now: the last one before the
rewrite. Every tip and section that differs between that commit and the
files on disk is a change. The dry run prints the old and the new text of
each and writes nothing.

A change is applied only where the live text is exactly the old one. When
one text of a doc is neither the old nor the new one — edited in the app
meanwhile — that doc is left alone and reported. Everything else in a doc
stays as it is, `updatedAt` of an instruction doc excepted.

What is written is live for every student at once. `--apply` first saves the
docs to `~/ai-tutor-backups/` and writes with `If-Match` on the `_etag`, so
a doc saved in the app in between is not overwritten.

Standard library only; the Cosmos client is `tooling/evaluation/cosmos.py`.
"""

from __future__ import annotations

import argparse
import copy
import datetime as dt
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
GOALS = "Goal Generator Cowork Project/AI Tutor for Python Goals Generator/goals"
INSTRUCTIONS = "instructions-export.md"
BACKUPS = Path.home() / "ai-tutor-backups"

GOAL_PK = "goal"
INSTRUCTION_PK = "instruction"

# One rewritten text: the doc it is in, where in the doc (the index of a tip,
# the key of a section), and the text before and after.
Change = tuple[str, str, object, str, str]


def _cosmos():
    """The REST client. Imported late: it reads `.env` on import."""
    sys.path.insert(0, str(ROOT / "tooling" / "evaluation"))
    import cosmos

    return cosmos


def _at(base: str, path: str) -> str:
    """The text of [path] in commit [base]."""
    return subprocess.run(
        ["git", "show", f"{base}:{path}"], cwd=ROOT, check=True, capture_output=True
    ).stdout.decode("utf-8")


def parse_instructions(md: str) -> dict[str, dict[str, str]]:
    """The sections per prompt, as the app's import reads them
    (`_MarkdownImportParser` in `instructions_editor_page.dart`): headers
    inside a code fence are text."""
    out: dict[str, dict[str, str]] = {}
    doc = section = None
    body: list[str] = []
    fence = False

    def flush():
        if doc is not None and section is not None:
            out[doc][section] = "\n".join(body).lstrip("\n").rstrip()
        body.clear()

    for line in md.replace("\r\n", "\n").split("\n"):
        if re.match(r"\s*(```|~~~)", line):
            fence = not fence
        elif not fence and (m := re.match(r"(##?)\s+(.+?)\s*$", line)):
            flush()
            if m[1] == "#":
                doc, section = m[2], None
                out.setdefault(doc, {})
            else:
                section = m[2]
            continue
        if section is not None:
            body.append(line)
    flush()
    return out


def tip_changes(old: dict, new: dict) -> list[Change]:
    """The tips that differ between two versions of a goal file. A tip added
    or taken away is no rewrite, and stops the run: import the goal then."""
    before = {s["id"]: s.get("teachingTips") or [] for s in old.get("subgoals") or []}
    out: list[Change] = []
    for s in new.get("subgoals") or []:
        tips = s.get("teachingTips") or []
        was = before.get(s["id"])
        if was is None or was == tips:
            continue
        if len(was) != len(tips):
            raise ValueError(f"{s['id']}: {len(was)} tips became {len(tips)}; only rewritten tips can be updated")
        out += [("goals", s["id"], i, a, b) for i, (a, b) in enumerate(zip(was, tips)) if a != b]
    return out


def section_changes(old: str, new: str) -> list[Change]:
    """The sections that differ between two versions of the instructions
    export, for sections that are in both."""
    a, b = parse_instructions(old), parse_instructions(new)
    return [
        ("instructions", doc, key, a[doc][key], text)
        for doc, sections in b.items()
        for key, text in sections.items()
        if key in a.get(doc, {}) and a[doc][key] != text
    ]


def repo_changes(base: str) -> list[Change]:
    out: list[Change] = []
    names = subprocess.run(
        ["git", "diff", "--name-only", "-z", base, "--", GOALS, INSTRUCTIONS],
        cwd=ROOT, check=True, capture_output=True,
    ).stdout.decode("utf-8").split("\0")
    for name in filter(None, names):
        path = ROOT / name
        if not path.exists():
            continue
        text = path.read_text(encoding="utf-8")
        if name == INSTRUCTIONS:
            out += section_changes(_at(base, name), text)
        elif subprocess.run(["git", "cat-file", "-e", f"{base}:{name}"], cwd=ROOT, capture_output=True).returncode == 0:
            out += tip_changes(json.loads(_at(base, name)), json.loads(text))
    return out


def _now() -> str:
    return dt.datetime.now(dt.timezone.utc).isoformat(timespec="microseconds").replace("+00:00", "Z")


def updated(coll: str, live: dict, changes: list[Change], now: str) -> tuple[dict, list[object], list[object]]:
    """[live] with its [changes], the places written, and the places whose
    live text is neither the old nor the new one."""
    doc = copy.deepcopy(live)
    texts = doc.get("teachingTips" if coll == "goals" else "sections") or ([] if coll == "goals" else {})
    written, foreign = [], []
    for _, _, where, old, new in changes:
        there = where < len(texts) if coll == "goals" else where in texts
        current = texts[where].replace("\r\n", "\n").strip() if there else None
        if current == new.strip():
            continue
        if current != old.strip():
            foreign.append(where)
            continue
        texts[where] = new
        written.append(where)
    if written and coll == "instructions":
        doc["updatedAt"] = now
    return doc, written, foreign


def run(cosmos, changes: list[Change], apply: bool, out=sys.stdout, backups: Path = BACKUPS, now: str | None = None) -> int:
    """Prints every change and, with [apply], writes it. Returns 0 when each
    text is, or could be made, the one in the repo."""
    now = now or _now()
    if not changes:
        print("no tip or prompt section differs from the base commit", file=out)
        return 0
    docs: dict[tuple[str, str], list[Change]] = {}
    for c in changes:
        docs.setdefault((c[0], c[1]), []).append(c)
    shown: set[tuple[str, str]] = set()
    todo, problems = [], 0
    for (coll, doc_id), own in docs.items():
        live = cosmos.read(coll, doc_id, GOAL_PK if coll == "goals" else INSTRUCTION_PK)
        if live is None:
            print(f"MISSING   {coll}/{doc_id}: not live", file=out)
            problems += 1
            continue
        doc, written, foreign = updated(coll, live, own, now)
        for _, _, where, old, new in own:
            state = "OTHER TEXT" if where in foreign else "change" if where in written else "already new"
            print(f"{state:10} {coll}/{doc_id} [{where}]", file=out)
            if (old, new) in shown:
                print("  the same change as above", file=out)
                continue
            shown.add((old, new))
            print("  old:\n" + _indent(old) + "\n  new:\n" + _indent(new), file=out)
        if foreign:
            print(f"  left alone: the live text of {foreign} is not the one of the base commit", file=out)
            problems += 1
        elif written:
            todo.append((coll, doc_id, live, doc))
    if not apply:
        print(f"\ndry run: {len(todo)} docs would change, nothing written", file=out)
        return 1 if problems else 0

    if todo:
        backups.mkdir(parents=True, exist_ok=True)
        path = backups / f"backup_texts_{re.sub(r'[-:]|[.][0-9]+', '', now)}.json"
        path.write_text(
            json.dumps([{"container": c, "doc": live} for c, _, live, _ in todo], ensure_ascii=False, indent=1),
            encoding="utf-8",
        )
        print(f"\nbackup: {path}", file=out)
    done = 0
    for coll, doc_id, live, doc in todo:
        pk = GOAL_PK if coll == "goals" else INSTRUCTION_PK
        try:
            cosmos.upsert(coll, doc, pk, etag=live["_etag"])
        except cosmos.Conflict:
            print(f"412 CONFLICT {coll}/{doc_id}: changed meanwhile; not overwritten. Run again.", file=out)
            problems += 1
            continue
        if _plain(cosmos.read(coll, doc_id, pk)) == _plain(doc):
            done += 1
        else:
            print(f"DIFFERS   {coll}/{doc_id}: read back another doc than was written", file=out)
            problems += 1
    print(f"written and read back: {done}/{len(todo)} docs", file=out)
    return 1 if problems else 0


def _plain(doc: dict | None) -> dict:
    return {k: v for k, v in (doc or {}).items() if not k.startswith("_")}


def _indent(text: str) -> str:
    return "\n".join(f"    {line}".rstrip() for line in text.split("\n"))


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--base", required=True, help="the commit whose texts are live now")
    ap.add_argument("--apply", action="store_true", help="write; without it nothing is written")
    args = ap.parse_args(argv)
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    return run(_cosmos(), repo_changes(args.base), args.apply)


if __name__ == "__main__":
    raise SystemExit(main())
