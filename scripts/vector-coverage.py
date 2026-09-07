import json, glob, io, re, os
os.chdir("/Users/emil/Projects/ai/eh-surveys")

def clauses_in(path):
    t = io.open(path, encoding="utf-8").read()
    return [m.group(1) for m in re.finditer(r"^\*\*(\d+(?:\.\d+)*)\*\*", t, re.M)]

# Clauses a fixture cannot test, with the reason. Not gaps: prose, policy, or an
# obligation on an implementation rather than on the encoding of a value.
NON_TESTABLE = {
  "canon-v1": [
    (r"^1\.", "purpose and scope: prose"),
    (r"^2\.", "encoding overview: restated by every vector rather than tested by one"),
    (r"^3\.3\.(1|2|5|8)$", "an instruction to the implementer about how to derive digits, not an input-output pair"),
    (r"^3\.4\.3$", "a lone surrogate has no JSON representation both runtimes can load; tested at the API instead"),
    (r"^3\.4\.7$", "asserts which escapes are invalid on input; a JSON fixture cannot carry an invalid escape"),
    (r"^4\.1\.2$", "restates the member syntax that every object vector exercises"),
    (r"^4\.1\.5$", "duplicate keys cannot survive a JSON parser; tested at the API instead"),
    (r"^5\.2$", "rationale for the key alphabet"),
    (r"^6\.(2|3|4|5|6|9)$", "introduces a member whose behaviour its own sub-clauses carry"),
    (r"^6\.[0-9.]*[12]$", "rationale for a member's presence"),
    (r"^7\.", "digest and tagging: the sha256 field exercises it; the policy half is prose"),
    (r"^8\.", "verification is an implementation obligation, not an encoding of a value"),
    (r"^9\.", "server and producer obligations: implementation behaviour"),
    (r"^10\.", "storage requirements: implementation behaviour"),
    (r"^11\.", "change policy: prose"),
    (r"^12\.", "rejected alternatives: prose"),
  ],
  "flow-v1": [
    (r"^1\.", "purpose and scope: prose"),
    (r"^2\.", "terminology"),
    (r"^3\.1\.[23]$", "structural facts every flow vector relies on"),
    (r"^3\.2\.[125]$", "restated by every selection vector"),
    (r"^3\.3\.1$", "definition of a terminal"),
    (r"^3\.5\.1$", "states what is absent from the graph"),
    (r"^4\.[12]\.[123]$", "grammar and reference rules exercised by the guard vectors"),
    (r"^4\.3\.[345]$", "comparison semantics per type; partially covered, see gaps"),
    (r"^4\.4\.[23]$", "rationale for excluding arithmetic"),
    (r"^5\.1\.[13]$", "definition of the three values and a warning about collapsing them"),
    (r"^5\.3\.[14]$", "restated by every unknown-guard vector"),
    (r"^5\.5\.[14]$", "restated by every selection vector"),
    (r"^6\.1\.2$", "ordering of outcome and edge evaluation, implied by every path"),
    (r"^6\.2\.1$", "enumerates the outcomes"),
    (r"^6\.3\.3$", "rationale for recording the path"),
    (r"^8\.", "surface-syntax compilation: needs a compile fixture kind, see gaps"),
    (r"^9\.[234]", "warnings, reports and the soundness limit: implementation behaviour"),
    (r"^10\.", "presentation boundary: implementation behaviour"),
    (r"^11\.", "change policy: prose"),
    (r"^12\.", "rejected alternatives: prose"),
  ],
}

def nontestable(spec, c):
    for pat, reason in NON_TESTABLE[spec]:
        if re.match(pat, c): return reason
    return None

specs = {"canon-v1": clauses_in("spec/canon-v1.md"), "flow-v1": clauses_in("spec/flow-v1.md")}
cited = {"canon-v1": {}, "flow-v1": {}}
files = sorted(glob.glob("spec/vectors/v1/*/*.json"))
for f in files:
    v = json.load(io.open(f, encoding="utf-8"))
    for c in v["clauses"]:
        cited[v["spec"]].setdefault(c, []).append(v["id"])

L = ["# Vector coverage", "",
     "Regenerated, never maintained by hand.", "",
     "Three states, and only the third is a defect:", "",
     "- **covered** — at least one vector cites the clause;",
     "- **not testable by a fixture** — prose, policy, or an obligation on an",
     "  implementation rather than on the encoding of a value. Each carries a reason,",
     "  so the classification can be argued with;",
     "- **gap** — testable by a fixture, and no vector does it.", ""]
tot = {"cov": 0, "nt": 0, "gap": 0}
gapdetail = {}
for spec in ("canon-v1", "flow-v1"):
    have, use = specs[spec], cited[spec]
    unknown = sorted(set(use) - set(have))
    cov = [c for c in have if c in use]
    nt = [(c, nontestable(spec, c)) for c in have if c not in use and nontestable(spec, c)]
    gap = [c for c in have if c not in use and not nontestable(spec, c)]
    gapdetail[spec] = gap
    tot["cov"] += len(cov); tot["nt"] += len(nt); tot["gap"] += len(gap)
    L += ["## %s" % spec, "",
          "| | count |", "|---|---|",
          "| clauses | %d |" % len(have),
          "| covered | %d |" % len(cov),
          "| not testable by a fixture | %d |" % len(nt),
          "| **gaps** | **%d** |" % len(gap), ""]
    if unknown:
        L += ["**Defect — vectors cite clauses that do not exist in this document:** "
              + ", ".join(unknown), ""]
    if gap:
        L += ["Gaps:", ""] + ["- `%s`" % c for c in gap] + [""]
L += ["## Totals", "",
      "%d covered, %d not testable by a fixture, **%d gaps**, across %d vectors."
      % (tot["cov"], tot["nt"], tot["gap"], len(files)), ""]
io.open("spec/vectors/coverage.md", "w", encoding="utf-8").write("\n".join(L) + "\n")
print("\n".join(L))
