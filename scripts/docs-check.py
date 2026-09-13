#!/usr/bin/env python3
"""Check the two things about this repository's prose that a script can check.

Run through ``scripts/docs.sh``, which says why these two and not others.

**Paths.** Every repository path a Markdown file names has to exist. This is the
largest real class: ``M31`` found three documents naming things that did not
exist, and two of them had been wrong since the day they were written. A path is
recognised by shape rather than by a marker — ``guides/x.md``, ``examples/kiosk``,
``docs/adr/0016``, ``spec/canon-v1.md``, ``scripts/tsa.sh`` — so nothing has to be
annotated and nothing can be forgotten.

**Counts.** A fixed, explicit set of numbers the repository can compute, compared
against what the documents write. ``CLAUDE.md`` has said "nineteen" and "ten" and
"five" for several milestones, and every one of those was true when somebody
typed it. Written-out numbers are read as well as digits, because this project's
prose spells them.

Four of them are not numbers about the tree: ``docs/traps.md`` states how many
traps it holds and how many carry each of its three tags, and those are compared
with the file itself. They catch an entry appended, or retagged, without
touching the sentence that counts it and nothing else, which is said here
because a set that mixes the two without saying so is a set nobody can reason
about.

What is deliberately **not** here: anything needing a convention inside the
prose, and anything about whether a sentence is true. The first is a thing to
forget; the second is what the reviews are for, and each document says which of
the two holds it up.
"""

from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# A path is recognised by its first segment being a directory this repository
# has, or by being one of the few top-level files documents point at. Anything
# else — a URL, a module name, an English phrase with a slash in it, a path in a
# reader's own project — is not this repository's and is not checked.
ROOTS = ("docs/", "spec/", "guides/", "examples/", "packages/", "scripts/", ".github/")

TOP_LEVEL = (
    "README.md",
    "CLAUDE.md",
    "IMPLEMENTATION.md",
    "LEGAL.md",
    "CONTRIBUTING.md",
    "LICENSE",
)

# Trailing punctuation is not part of a path: prose ends a sentence with one.
PATH = re.compile(r"[A-Za-z0-9_.\-/]*[A-Za-z0-9_\-]")

WORDS = {
    "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7,
    "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13,
    "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17,
    "eighteen": 18, "nineteen": 19, "twenty": 20, "thirty": 30,
    "thirty-two": 32, "fifty-three": 53, "fifty-six": 56, "eighty-three": 83,
    "eighty-six": 86,
}

NUMBER = r"(?<![A-Za-z0-9])(\d+|[a-z]+(?:-[a-z]+)?)"

# Two document sets, and the line between them is a rule this project already
# holds rather than a convenience.
#
# **A closed record keeps its text.** An ADR says what was decided *when*, so
# `docs/adr/0006` saying "83 vectors" is correct and must stay: the corpus grew
# afterwards. An ADR also names what was **rejected** — `eh_surveys_liveview`
# is a package ADR 0032 exists to refuse — so a path checker reading it would
# demand that the repository contain the thing the decision declined to build.
#
# **A plan names what has not been built.** `docs/milestones/` and
# `IMPLEMENTATION.md` point forward on purpose.
#
# Everything else is addressed to a reader who will act on it, and is checked.
UNCHECKED = ("docs/adr/", "docs/milestones/", "IMPLEMENTATION.md")

# Each claim is a phrase the documents actually use, with `{}` where the number
# goes. A phrase that appears nowhere is itself a failure: a claim this gate
# stopped finding is a claim it stopped checking, and a number quietly reworded
# out of a sentence is how the checking stops.
CLAIMS = {
    "canon vectors": [r"{} canon vectors?"],
    "flow vectors": [r"{} flow vectors?", r"{} flow ones"],
    # Hyphenated only. `{} vector corpus` with a space also matches "one vector
    # corpus" — the English word rather than a count — which `CHANGELOG.md`
    # wrote on its first day and this gate read as a claim that there is one.
    "vectors": [r"{}-vector corpus", r"corpus of {} immutable vectors", r"all {} vectors"],
    "examples": [r"{} runnable examples"],
    "guides": [r"{} guides"],
    "optional packages": [r"{} optional packages"],
    "assurance levels": [r"{} levels, declared", r"ladder of {} levels"],
    "field types": [r"{} specified types", r"{} built-in types"],
    # `docs/traps.md` asserts these four about the tree. Every one of them has
    # changed at least once, and a trap that has quietly stopped being true
    # sends a reader somewhere that is no longer there.
    "store callbacks": [r"store` has {} callbacks"],
    "store mocks": [r"{} mocks implement"],
    "access actions": [r"access` has {} actions"],
    "schema version": [r"schema is at version {}"],
    # The four claims here that compare a document with itself rather than with
    # the tree. They catch the entry appended, or retagged, without touching the
    # sentence that counts it, and prove nothing about the code.
    "traps": [r"has {} traps"],
    "traps about software this repository does not own": [
        r"{} of them are facts about software"
    ],
    "traps this tree no longer has": [r"{} are defects this tree"],
    "live traps": [r"{} are live"],
    # What this one counts is diagrams nobody renders. `docs/adr/0041` decided
    # not to gate that, so the count exists to keep the sentence **admitting**
    # it from going stale: a sixth diagram added without touching the admission
    # would leave `README.md` saying five are unchecked while six are.
    "mermaid diagrams": [r"{} diagrams in this file"],
}

# An entry's tag, which `check_trap_tags` requires and the three counts above
# then total. The tag sits between the number and the lead sentence so that a
# reader scanning a group down the left margin sees it, and so that the entry
# regex — number first, cited from commits and from code — is untouched.
TRAP = re.compile(r"^\*\*(\d+)\. (?:\[(live|closed|theirs)\] )?", re.M)

# One tag, and `TRAP` above would read the first of two and let the rest pass as
# the lead sentence — an entry counted as `[live]` while it also says `[closed]`
# is worse than an untagged one, because nothing looks wrong.
TAGGED_TWICE = re.compile(r"^\*\*(\d+)\. \[(?:live|closed|theirs)\] \[", re.M)


def tracked_markdown() -> list[Path]:
    """Every Markdown file the repository keeps, plus anything not yet committed.

    ``--others`` as well as ``--cached`` for the reason ``examples.sh`` learned:
    the moment this gate exists to catch is while somebody is still writing the
    file, which is exactly when it is untracked.
    """
    out = subprocess.run(
        ["git", "ls-files", "--cached", "--others", "--exclude-standard", "*.md"],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=True,
    )
    return sorted(
        ROOT / line
        for line in out.stdout.splitlines()
        if line and not line.startswith(UNCHECKED)
    )


def tracked_files() -> list[Path]:
    """Every file the repository keeps, Markdown or not.

    `check_trap_citations` reads code as well as prose, because the citations
    that went stale were in shell comments.
    """
    out = subprocess.run(
        ["git", "ls-files", "--cached", "--others", "--exclude-standard"],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=True,
    )
    return sorted(
        ROOT / line
        for line in out.stdout.splitlines()
        if line and not line.startswith(UNCHECKED)
    )


def check_paths(files: list[Path]) -> list[str]:
    problems: list[str] = []

    for path in files:
        relative = path.relative_to(ROOT)
        for number, line in enumerate(path.read_text().splitlines(), start=1):
            for match in PATH.finditer(line):
                # `./scripts/docs.sh` is how every command block in this
                # repository writes a script, and without stripping the prefix
                # not one of them was being checked — the most-referenced paths
                # in the tree, invisible to the gate written to check them.
                token = match.group(0).removeprefix("./")
                if not (token.startswith(ROOTS) or token in TOP_LEVEL):
                    continue

                target = ROOT / token
                if target.exists():
                    continue
                # `docs/adr/0016` and `spec/canon-v1` are how this repository
                # writes a reference to a file whose extension it omits.
                if list(target.parent.glob(target.name + "*")):
                    continue

                problems.append(f"{relative}:{number}: names {token}, which is not in the tree")

    return problems


def counted() -> dict[str, int]:
    """The numbers the repository can compute about itself."""
    assurance = (ROOT / "packages/eh_surveys/lib/eh_surveys/assurance.ex").read_text()
    levels = re.search(r"@levels \[(.*?)\]", assurance, re.S)

    canon = len(list((ROOT / "spec/vectors/v1/canon").rglob("*.json")))
    flow = len(list((ROOT / "spec/vectors/v1/flow").rglob("*.json")))

    store = (ROOT / "packages/eh_surveys/lib/eh_surveys/store.ex").read_text()
    access = (ROOT / "packages/eh_surveys/lib/eh_surveys/access.ex").read_text()
    actions = re.search(r"@type action ::(.*?)\n\n", access, re.S)
    schema = (
        ROOT / "packages/eh_surveys_postgres/lib/eh_surveys/postgres/schema.ex"
    ).read_text()
    versions = re.search(r"@versions %\{(.*?)\n  \}", schema, re.S)

    # A mock is anything under a package's tests that takes the behaviour on, and
    # `docs/traps.md` 40 names all four. Occurrences rather than files: three of
    # the four are defined inside a test file that could hold another, and a
    # count that read files would call five of them "four" and stay green.
    mocks = sum(
        path.read_text().count("@behaviour EhSurveys.Store")
        for path in ROOT.glob("packages/*/test/**/*.ex*")
    )

    tags = [tag for _, tag in TRAP.findall((ROOT / "docs/traps.md").read_text())]

    readme = (ROOT / "README.md").read_text()

    # `config.ex`, `loader.ex` and `option.ex` are the protocol's plumbing
    # rather than types a definition may declare.
    plumbing = {"config.ex", "loader.ex", "option.ex"}
    types = [
        path
        for path in (ROOT / "packages/eh_surveys/lib/eh_surveys/field_type").glob("*.ex")
        if path.name not in plumbing
    ]

    return {
        "canon vectors": canon,
        "flow vectors": flow,
        "vectors": canon + flow,
        "examples": len([p for p in (ROOT / "examples").iterdir() if p.is_dir()]),
        # `README.md` is not a guide, here or in `docs/adr`: an index added to
        # the directory would otherwise make the gate demand that every document
        # say "five guides", and the obvious fix would be to write something
        # false.
        "guides": len([p for p in (ROOT / "guides").glob("*.md") if p.name != "README.md"]),
        "optional packages": len([p for p in (ROOT / "packages").iterdir() if p.is_dir()]) - 1,
        "assurance levels": len(re.findall(r":[a-z_]+", levels.group(1))) if levels else 0,
        "field types": len(types),
        "store callbacks": len(re.findall(r"^\s+@callback ", store, re.M)),
        "store mocks": mocks,
        "access actions": len(re.findall(r"\{:[a-z_]+,", actions.group(1))) if actions else 0,
        # `default=0` rather than a bare `max`: a `@versions` this cannot read
        # has to fail the way every other claim here fails — as a number that
        # disagrees with the prose — and not as a traceback.
        "schema version": (
            max(
                (int(v) for v in re.findall(r"^\s+(\d+) => %\{", versions.group(1), re.M)),
                default=0,
            )
            if versions
            else 0
        ),
        "traps": len(tags),
        "traps about software this repository does not own": tags.count("theirs"),
        "traps this tree no longer has": tags.count("closed"),
        "live traps": tags.count("live"),
        "mermaid diagrams": readme.count("```mermaid"),
    }


def value_of(token: str) -> int | None:
    if token.isdigit():
        return int(token)
    return WORDS.get(token)


def check_counts(files: list[Path]) -> list[str]:
    problems: list[str] = []
    truth = counted()
    lines = [
        (path.relative_to(ROOT), number, line.lower())
        for path in files
        for number, line in enumerate(path.read_text().splitlines(), start=1)
    ]

    for name, patterns in CLAIMS.items():
        actual = truth[name]
        stated = False

        for pattern in patterns:
            expression = re.compile(pattern.format(NUMBER))

            for relative, number, line in lines:
                for token in expression.findall(line):
                    said = value_of(token)
                    if said is None:
                        continue
                    if said == actual:
                        stated = True
                    else:
                        problems.append(
                            f"{relative}:{number}: says {token} {name}, "
                            f"and the repository has {actual}"
                        )

        if not stated:
            problems.append(
                f"no document states the number of {name} ({actual}) in a phrase this gate "
                f"looks for; a claim it stopped finding is a claim it stopped checking"
            )

    return problems


# One database, and exactly one way to start it. `M38` replaced five `docker
# run` blocks that described a single service under two container names on one
# port — so they could not both run, and a reader following two documents in
# sequence was told the port was allocated at the moment they were least
# equipped to read that.
#
# A prohibition rather than a count, and that is the whole argument: the
# failure is a sixth block appearing, and a sixth place to keep five copies
# consistent is the defect rather than the fix. `docker-compose.yml` is the one
# way, so adding another has to be a deliberate edit to this line.
CONTAINER_BY_HAND = re.compile(r"\bdocker\s+run\b")


def check_containers(files: list[Path]) -> list[str]:
    """No document starts a container by hand.

    `docs/adr/` and `docs/milestones/` are already out of `tracked_markdown`,
    which is what lets `M38`'s own file keep quoting the five blocks it
    removed: a closed record keeps its text, and a plan names what was there.
    """
    problems: list[str] = []

    for path in files:
        relative = path.relative_to(ROOT)
        for number, line in enumerate(path.read_text().splitlines(), start=1):
            if CONTAINER_BY_HAND.search(line):
                problems.append(
                    f"{relative}:{number}: starts a container by hand; "
                    "`docker compose up -d` is the one way, and M38 says why"
                )

    return problems


def check_trap_tags() -> list[str]:
    """Every entry in `docs/traps.md` carries exactly one tag.

    Which tag is right is a judgement and this cannot have one — the same limit
    the document states about its own entries. What it does catch is the entry
    written without a tag, or with two, which the three counts above would
    otherwise absorb in silence: an untagged trap is one this file never asked
    the question of, and a twice-tagged one is counted as whichever came first.
    """
    traps = (ROOT / "docs/traps.md").read_text()

    return [
        f"docs/traps.md: trap {number} carries no [live], [closed] or [theirs] tag"
        for number, tag in TRAP.findall(traps)
        if not tag
    ] + [
        f"docs/traps.md: trap {number} carries more than one tag"
        for number in TAGGED_TWICE.findall(traps)
    ]


# The two shapes a citation takes in this tree: `trap 58` in a sentence, and
# `docs/traps.md` 108 after the path. A sentence may cite several — "traps 5 and
# 8" — and all of them are read, because checking the first number of a list and
# calling that "every citation" is the claim this gate exists to stop somebody
# making.
#
# Bare numbers inside `docs/traps.md` itself — "see 90", "the gates in 4 and 93"
# — are not matched and not checked: a pattern loose enough to catch them
# matches every number in the prose, and a gate with false positives is a gate
# somebody switches off.
# Case-insensitive, and a list is a list however it is punctuated: "traps 5 and
# 8", "traps 5, 8", "traps 5, 8, and 99". Both of those were gaps in the first
# version of this — a sentence starting "Traps 3 and 4" went unchecked entirely,
# which is this gate making the claim it exists to stop somebody making.
CITATION = re.compile(
    r"traps\.md`?\s+(\d+)|\btraps?\s+(\d+(?:(?:,\s*(?:and\s+)?|\s+and\s+)\d+)*)",
    re.I,
)

# `trap` is also a shell builtin, and `trap 2` is how a script names a signal.
# No script here does it today; `adopt.sh` builds a temporary directory that
# will one day want a cleanup trap. A builtin sits at the start of a statement
# and a citation sits inside a sentence, so a line of shell beginning with the
# word is not read as prose.
BUILTIN = re.compile(r"^\s*trap\b")


def check_trap_citations(files: list[Path]) -> list[str]:
    """Every trap number cited anywhere resolves to an entry.

    `docs/traps.md` 105 is this one's own reason: four comments in
    `scripts/examples.sh` and `scripts/guides.sh` cited a numbering with no
    successor, and two of them landed on unrelated entries rather than on
    nothing — which is the worse half, because a citation that resolves is not
    read twice.

    `docs/milestones/` and `docs/adr/` are already out of `tracked_files`, and
    that is the same exemption for the same reason: `M29`'s file cites trap 57
    under the numbering of its day, and a closed record keeps its text.
    """
    entries = {
        int(number)
        for number, _tag in TRAP.findall((ROOT / "docs/traps.md").read_text())
    }
    problems: list[str] = []

    for path in files:
        try:
            text = path.read_text()
        except (UnicodeDecodeError, OSError):
            continue

        relative = path.relative_to(ROOT)

        prose = path.suffix == ".md"

        for number, line in enumerate(text.splitlines(), start=1):
            if not prose and BUILTIN.match(line):
                continue

            for after_path, in_prose in CITATION.findall(line):
                for cited in re.findall(r"\d+", after_path or in_prose):
                    if int(cited) not in entries:
                        problems.append(
                            f"{relative}:{number}: cites trap {cited}, "
                            "and `docs/traps.md` has no such entry"
                        )

    return problems


def main() -> int:
    files = tracked_markdown()

    if not files:
        print("DOCS: no Markdown was found, so nothing was checked", file=sys.stderr)
        return 1

    problems = (
        check_paths(files)
        + check_counts(files)
        + check_containers(files)
        + check_trap_tags()
        + check_trap_citations(tracked_files())
    )

    for problem in problems:
        print(f"DOCS: {problem}")

    if problems:
        print(f"DOCS: {len(problems)} problem(s) across {len(files)} documents.")
        return 1

    print(
        f"DOCS: {len(files)} documents; every path resolves, every counted claim holds, "
        "every trap carries one tag, every cited trap number resolves, and no "
        "document starts a container by hand."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
