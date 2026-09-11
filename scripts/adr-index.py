#!/usr/bin/env python3
"""Regenerate ``docs/adr/README.md`` from the decision records themselves.

``--check`` fails when it is stale, which is the whole reason it is generated.
An index of thirty-odd files that somebody maintains by hand goes out of date on
the next one, and nobody notices until they go looking for a decision by its
title and do not find it. ``spec/vectors/coverage.md`` answered the same
question the same way.

Every field comes out of the record's own first three lines, which every ADR in
this repository already writes the same way:

    # 0023 — A tenth action, and two sweeps that ask nothing

    Date: 2026-09-10 · Status: accepted · Extends ADR 0021 · ...

A record whose header this cannot read is an error rather than a row that goes
quietly missing.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ADR = ROOT / "docs/adr"
INDEX = ADR / "README.md"

TITLE = re.compile(r"^# (\d{4}) — (.+)$")
DATE = re.compile(r"Date: (\d{4}-\d{2}-\d{2})")
STATUS = re.compile(r"Status: \*{0,2}([a-z]+)\*{0,2}")

PREAMBLE = """# ADRs

One file per decision: `NNNN-short-title.md`. The rejected alternatives carried
in from prior research get one each, so their reasons outlive the person who
made them.

**A closed record keeps its text.** A superseded sentence inside an accepted ADR
is corrected *elsewhere* — in `docs/design.md`, or in the ADR that supersedes
it — and never edited in place, because a record says what was decided *when*.
`docs/adr/0021` and `docs/adr/0027` carry sentences that are no longer true
about `identity_method`, deliberately.

This index is **generated** by `scripts/adr-index.py` from the records' own
headers, and `--check` fails when it is stale. Edit a record, not this file.
"""


def records() -> list[tuple[str, str, str, str, str, Path]]:
    """Every record, read from the header paragraph each one already writes.

    The paragraph rather than the third line, and a tolerant status rather than
    a strict one, because **a closed record keeps its text**: `docs/adr/0030`
    writes its status in bold and runs its header over four lines, and the way
    to make a parser agree with it is to widen the parser. Editing the record to
    suit the tool would be the tool deciding what a decision said.
    """
    found = []

    for path in sorted(ADR.glob("*.md")):
        if path.name == "README.md":
            continue

        lines = path.read_text().splitlines()
        title = TITLE.match(lines[0]) if lines else None

        # The header is everything between the title and the first blank line
        # after it — one paragraph, however many lines the record spent on it.
        header: list[str] = []
        for line in lines[1:]:
            if not line.strip():
                if header:
                    break
                continue
            header.append(line.strip())

        paragraph = " ".join(header)
        date = DATE.search(paragraph)
        status = STATUS.search(paragraph)

        if not title or not date or not status:
            raise SystemExit(
                f"ADR-INDEX: {path.relative_to(ROOT)} does not open the way every other "
                f"record does: a title line, then a paragraph carrying Date and Status."
            )

        # Everything else in the header is the record's own account of what it
        # touches — retires, amends, supersedes, extends, concerns. It is quoted
        # rather than parsed, because inventing a vocabulary for it here would
        # be a second place for it to be wrong.
        rest = paragraph[status.end():].strip(" ·—-")
        found.append((title.group(1), title.group(2), date.group(1), status.group(1), rest, path))

    return found


def render() -> str:
    # "What else the header says" and not "Touches": the column is everything
    # after the status, and a record is free to put something there that is not
    # a touch — `docs/adr/0030` explains its own ratification in it.
    rows = [
        "| # | Decision | Date | Status | What else the header says |",
        "|---|---|---|---|---|",
    ]

    for number, title, date, status, rest, path in records():
        link = f"[{number}]({path.name})"
        touches = rest.replace("|", "\\|") if rest else "—"
        rows.append(f"| {link} | {title} | {date} | {status} | {touches} |")

    return PREAMBLE + "\n" + "\n".join(rows) + "\n"


def main() -> int:
    wanted = render()

    if "--check" in sys.argv:
        current = INDEX.read_text() if INDEX.exists() else ""
        if current != wanted:
            print("ADR-INDEX: docs/adr/README.md is stale. Run scripts/adr-index.py.")
            return 1
        print(f"ADR-INDEX: {len(records())} records, and the index agrees with all of them.")
        return 0

    INDEX.write_text(wanted)
    print(f"ADR-INDEX: wrote docs/adr/README.md from {len(records())} records.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
