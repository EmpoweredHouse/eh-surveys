"""Text contrast, computed from the stylesheets rather than remembered.

`M49`'s second review measured white on the dark theme's light-blue accent at
2.52:1 against the 4.5:1 a reader needs, on a control that had shipped that way
since it was written. What holds the fix today is a comment in two files
carrying three numbers nobody recomputes. This computes them.

It is one success criterion — WCAG 2.2 SC 1.4.3, text contrast, at 4.5:1 — and
not an accessibility audit. Focus indicators, non-text contrast, target size and
everything else are out of scope, and saying so here is the point: a reader who
finds this green must not conclude more from it than it checked.

## The model, so it can be argued with rather than inferred

A **style block** is what a `<style>` element in a tracked `.ex`, `.exs` or
`.heex` file contains. There are three in this tree, all under `examples/`.

A **theme** is a rule list. The light theme is the block's top-level rules in
source order. The dark theme is that list with every rule inside
`@media (prefers-color-scheme: dark)` merged over the rule of the same selector,
and appended where there is none. Custom properties are merged the same way, so
a `:root` that redefines `--accent` in the dark block is seen by every `var()`.

A **pair** is a text colour on a background:

  * a rule that declares both is one pair, exactly as written;
  * a rule that declares a background and no colour inherits the body's colour,
    which is what every container in these sheets does;
  * a rule that declares a colour and no background takes the background of the
    nearest earlier rule whose selector is a prefix of its own — which is how
    `button[aria-pressed="true"]:hover` lands on the accent it is painted on
    rather than on the page. With no such rule it is checked against every
    **ground**: the body's background, plus the background of any rule that
    declares no colour of its own. A rule that paints itself a colour is a
    surface with its own pair and is not a ground for anybody else's text.

What it does **not** model: cascade by specificity, `!important`, inline styles,
anything a component renders outside a `<style>` block, `filter`, `opacity`, and
selectors that share a background through something other than a textual prefix.
Each of those is a reason a pair could be missed, never a reason one is checked
against the wrong ground silently — a value this cannot resolve to a colour is a
failure here, not a skip. Trap 8: a tool that produces a proof must not filter
out what would undermine the proof.
"""

import io
import os
import re
import subprocess
import sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

REQUIRED = 4.5
COLOUR_PROPERTIES = ("color", "background", "background-color")
INHERITED = ("inherit", "currentcolor")


def tracked():
    """Every tracked or newly written source file that could hold a style block.

    `--cached --others --exclude-standard` for trap 2: the moment a gate like
    this exists to catch is while somebody is still writing the file, and at
    that moment it is untracked.
    """
    out = subprocess.run(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard",
         "*.ex", "*.exs", "*.heex"],
        capture_output=True, text=True, check=True).stdout
    return sorted(p for p in out.split("\0") if p)


def style_blocks(text):
    """Every `<style>` element's contents, attributes and all.

    `<style>` exactly is what this tree writes today, and a block written
    `<style type="text/css">` or with a nonce would have been **skipped** by a
    pattern that insisted on the bare tag — a gate quietly checking less than it
    did yesterday, which is the failure trap 8 names and the one thing this
    script must not do. Found by CodeRabbit.
    """
    return [
        strip_comments(m)
        for m in re.findall(r"<style\b[^>]*>(.*?)</style\s*>", text, re.S | re.I)
    ]


def strip_comments(css):
    return re.sub(r"/\*.*?\*/", " ", css, flags=re.S)


def blocks_at_rules(css):
    """Split a block into (top-level css, [(condition, inner css)])."""
    top, ats, i = "", [], 0
    while True:
        m = re.compile(r"@media([^{]*)\{").search(css, i)
        if not m:
            return top + css[i:], ats
        top += css[i:m.start()]
        depth, j = 1, m.end()
        while j < len(css) and depth:
            if css[j] == "{":
                depth += 1
            elif css[j] == "}":
                depth -= 1
            j += 1
        ats.append((" ".join(m.group(1).split()), css[m.end():j - 1]))
        i = j


def rules(css):
    """[(selector, {property: value})], one entry per comma-separated selector."""
    out = []
    for selectors, body in re.findall(r"([^{}]+)\{([^{}]*)\}", css):
        declarations = {}
        for declaration in body.split(";"):
            if ":" in declaration:
                name, value = declaration.split(":", 1)
                declarations[name.strip().lower()] = value.strip()
        for selector in selectors.split(","):
            selector = " ".join(selector.split())
            if selector:
                out.append((selector, dict(declarations)))
    return out


def merge(base, overlay):
    """`overlay`'s rules over `base`'s, by selector, keeping source order.

    Over **every** occurrence, not the first: a selector written twice in one
    block is two rules here and one cascade in a browser, and a dark rule wins
    over both. Merging into one of them would leave the other stating a colour
    the dark theme never shows.
    """
    merged = [(selector, dict(declarations)) for selector, declarations in base]
    for selector, declarations in overlay:
        positions = [i for i, (s, _d) in enumerate(merged) if s == selector]
        if positions:
            for position in positions:
                merged[position][1].update(declarations)
        else:
            merged.append((selector, dict(declarations)))
    return merged


def tokens(theme):
    out = {}
    for selector, declarations in theme:
        if selector == ":root":
            out.update({k: v for k, v in declarations.items() if k.startswith("--")})
    return out


def resolve(value, tokens, inherited, seen=()):
    """A declared value as `#rrggbb`, or `None` with the reason it is not one."""
    if value is None:
        return None, "nothing declares it"
    value = value.strip()
    if value.lower() in INHERITED:
        return (inherited, None) if inherited else (None, "inherited from a body that declares no colour")
    variable = re.fullmatch(r"var\((--[\w-]+)(?:\s*,.*)?\)", value)
    if variable:
        name = variable.group(1)
        if name in seen:
            return None, "%s refers to itself" % name
        if name not in tokens:
            return None, "%s is not declared by any :root" % name
        return resolve(tokens[name], tokens, inherited, seen + (name,))
    if re.fullmatch(r"#[0-9a-fA-F]{3}", value) or re.fullmatch(r"#[0-9a-fA-F]{6}", value):
        return normalise(value), None
    return None, "%r is not a colour this gate can read" % value


def normalise(value):
    digits = value.lstrip("#").lower()
    if len(digits) == 3:
        digits = "".join(c * 2 for c in digits)
    return "#" + digits


def luminance(colour):
    channels = [int(colour[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    linear = [c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4 for c in channels]
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]


def ratio(foreground, background):
    a, b = luminance(foreground), luminance(background)
    lighter, darker = max(a, b), min(a, b)
    return (lighter + 0.05) / (darker + 0.05)


def background_of(declarations):
    for name in ("background", "background-color"):
        if name in declarations:
            return declarations[name]
    return None


def extends(selector, earlier):
    """Is `selector` `earlier` plus a state, an attribute or a descendant?

    A textual prefix is not enough: `code` is a prefix of `codeblock`, and
    taking the first one's background for the second would check real text
    against a ground it never sits on — quietly, which is the one thing this
    gate must not do. The next character has to start a new part of the
    selector.
    """
    if len(selector) <= len(earlier) or not selector.startswith(earlier):
        return False
    return selector[len(earlier)] in ":[.#>+~ "


def declares_colour(declarations):
    value = declarations.get("color")
    return value is not None and value.strip().lower() not in INHERITED


def pairs(theme, tokens):
    """Every (selector, foreground, background, where) this theme puts text on."""
    # Every `body` rule, merged in source order. `dict(theme)` would have kept
    # only the last, so a sheet that sets the page colour in one `body` rule and
    # its margins in another would lose the colour every container inherits and
    # report each of them unresolvable. Found by CodeRabbit; it is the same
    # first-versus-last confusion the local review found in `merge/2`.
    body = {}
    for selector, declarations in theme:
        if selector == "body":
            body.update(declarations)
    inherited = body.get("color")
    inherited_colour, _reason = resolve(inherited, tokens, None) if inherited else (None, None)

    grounds = []
    body_background = background_of(body)
    if body_background is not None:
        grounds.append(("body", body_background))
    for selector, declarations in theme:
        if selector == ":root" or declares_colour(declarations):
            continue
        background = background_of(declarations)
        if background is not None and (selector, background) not in grounds:
            grounds.append((selector, background))

    out = []
    for position, (selector, declarations) in enumerate(theme):
        if selector == ":root":
            continue
        foreground = declarations.get("color")
        background = background_of(declarations)
        if foreground is None and background is None:
            continue
        stated = foreground if foreground is not None else "inherit"
        if background is not None:
            out.append((selector, stated, background, selector))
            continue
        painted = [
            (earlier, background_of(earlier_declarations))
            for earlier, earlier_declarations in theme[:position]
            if earlier != selector
            and extends(selector, earlier)
            and background_of(earlier_declarations) is not None
        ]
        if painted:
            where, background = painted[-1]
            out.append((selector, stated, background, where))
        else:
            for where, ground in grounds:
                out.append((selector, stated, ground, where))
    return out, inherited_colour


def main():
    problems, files, blocks = [], 0, 0
    # One pair is one (file, theme, selector, colours) — a rule reached through
    # several grounds or several selectors is one check per distinct pair, so
    # the count at the end is pairs and not visits.
    seen = set()
    unreadable = set()
    for path in tracked():
        try:
            text = io.open(path, encoding="utf-8").read()
        except (OSError, UnicodeDecodeError):
            continue
        if "<style" not in text:
            continue
        files += 1
        for block in style_blocks(text):
            blocks += 1
            top, at_rules = blocks_at_rules(block)
            base = rules(top)
            dark = []
            for condition, inner in at_rules:
                if "prefers-color-scheme: dark" in condition:
                    dark += rules(inner)
                else:
                    # An @media this gate does not theme on still carries text.
                    base += rules(inner)
            themes = [("light", base), ("dark", merge(base, dark))]
            for name, theme in themes:
                declared = tokens(theme)
                found, inherited = pairs(theme, declared)
                for selector, foreground, background, where in found:
                    fg, fg_reason = resolve(foreground, declared, inherited)
                    bg, bg_reason = resolve(background, declared, inherited)
                    if fg is None or bg is None:
                        reason = fg_reason or bg_reason
                        if (path, name, selector, reason) not in unreadable:
                            unreadable.add((path, name, selector, reason))
                            problems.append(
                                "%s: %s theme, rule `%s`: %s"
                                % (path, name, selector, reason))
                        continue
                    if (path, name, selector, fg, bg) in seen:
                        continue
                    seen.add((path, name, selector, fg, bg))
                    measured = ratio(fg, bg)
                    if measured < REQUIRED:
                        problems.append(
                            "%s: %s theme, rule `%s`\n"
                            "    text %s on %s (from `%s`) is %.2f:1, and a reader needs %.1f:1\n"
                            "    WCAG 2.2 SC 1.4.3. Change one of the two colours, or the token\n"
                            "    behind it, and run this again: python3 scripts/contrast-check.py"
                            % (path, name, selector, fg, bg, where, measured, REQUIRED))

    for problem in problems:
        print("CONTRAST: %s" % problem, file=sys.stderr)

    if problems:
        print("CONTRAST: %d unreadable or unresolvable pair(s) in %d file(s)."
              % (len(problems), files), file=sys.stderr)
        return 1

    print("CONTRAST: %d text pairs in %d style blocks across %d files, both themes,"
          " all at or above %.1f:1." % (len(seen), blocks, files, REQUIRED))
    return 0


if __name__ == "__main__":
    sys.exit(main())
