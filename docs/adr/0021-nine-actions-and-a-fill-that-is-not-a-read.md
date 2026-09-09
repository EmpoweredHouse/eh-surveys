# 0021 — Nine actions, and authoring is three of them

Date: 2026-09-09 · Status: accepted · Amends `docs/design.md` §3
· Concerns `M19` and `M35`

## Context

`docs/design.md` §3 names six actions — `{:open_draft, slug}`,
`{:continue_draft, id}`, `{:complete, id}`, `{:correct, id}`, `{:read, id}` and
`{:export_evidence, id}` — and every one of them is about a fill or a record.

`M19` puts creating, editing and publishing a **definition** behind the same
door, because it is the milestone where those stop being pure functions a host
calls and become operations against a store. Six actions have nothing to say
about them, and `EhSurveys.Access` refuses an action it does not know before the
adapter is asked — so without a decision here, authoring would either be
unguarded or would have to borrow an action that means something else.

## The decision

**Three new actions, and they are three rather than one.**

```
{:create_definition, slug}
{:edit_definition, slug}
{:publish_definition, slug}
```

Separate for the reason `{:correct, id}` is separate from `{:complete, id}`:
creating a form, changing a draft of one, and freezing a version everybody will
answer are three authorities, and every organisation that authors forms has
already decided they are three. Folding them into one would force each host into
whichever answer is wrong for it, and the wrong answer here is silent — a host
that meant "an editor may fix a typo" gets "an editor may publish", and finds
out when a half-finished form is in front of a respondent.

They carry a **slug** rather than a slug and a version. The authority to edit a
form does not usually change between its versions, and a host for which it does
can read the version out of its own context — which the library never inspects.

The vocabulary is nine, and it is still closed: an action outside it is refused
before the adapter is asked, so a typo in a caller cannot become a question the
host answers by accident.

`EhSurveys.Access.Public` and `EhSurveys.Access.Invitation` refuse all three,
and they do so **by allow-list**: each grants three filling actions and refuses
everything else, so an action added to the vocabulary in a later release is
refused by both on the day it is added rather than on the day somebody
remembers to edit them. A test asserts that, because the property is what makes
adding an action safe.

## Reading a definition back is not one of them

There is deliberately no `{:read_definition, slug}`, and no route that would
need one. `M35` owns reads, and with them the filters, the paging, the
superseded-record rule and the cross-scope isolation `M18` could not enforce
because there was no query to constrain. A read added here would have none of
that and would be the shortcut every later read went through.

The consequence is small and worth stating: `create_definition/2`,
`update_definition/4` and `publish_definition/3` each return the definition as
the store read it back, so a builder that just wrote one holds it. A builder
reloading a page after a restart waits for `M35`.

The same line decides what a completion answers with over HTTP. `POST
/fills/:id/complete` returns the record's identity, its version, its level, its
moments and its digest — and not its answers, because reading those is
`{:read, id}`, a different authority from `{:complete, id}` and a different
milestone. A completion echoing the record would be a read nobody authorised,
through the one route certain to be called.

## Where the grant goes

`publish_definition/3` records the grant's actor as `published_by`: the
operator when the grant names one, otherwise the subject. A grant naming
neither publishes with no attribution, which is legal and is exactly what an
unattributed automated publication is. An explicit `:published_by` wins, for
the host whose publisher is not the actor it authorised.

Nothing else about authoring reaches a record. A definition's `published_by` is
the only place a grant's identity lands, and `identity_method` — required with
no default from `:signed` up — is about a respondent rather than an author.

## Consequences

`docs/design.md` §3 lists nine actions instead of six. Every host that
implements `EhSurveys.Access` with a catch-all refusal is unaffected; a host
that wrote a deny-list is not, and that is the second reason the shipped
adapters allow-list.

`M22` keeps `{:export_evidence, id}`, `M35` keeps `{:read, id}`, and neither is
touched here.
