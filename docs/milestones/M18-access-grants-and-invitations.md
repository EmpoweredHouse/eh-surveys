# M18 — Access, Grant and invitations

Phase: 3 · Estimate: 3d · Status: in-progress · Depends on: M17

## Goal

Make access an explicit host decision with a deny-by-default integration and
capability invitations that own no identity or delivery mechanism.

## Read first

`docs/design.md` §3 and §2.4; current Config, Draft, Submission and Policy;
M16/M17 decisions; `CLAUDE.md` authorization and identity invariants.

## Scope

In: Access behaviour, validated Grant, Deny/Public/Invitation adapters,
invitation hashing/expiry/uses and deduplication guarantees. Out: host login,
sessions, token delivery and the Runner/HTTP integration of M19.

## Definition of done

- [ ] Define action tuples and treat context as an opaque term; test with unrelated opaque context values.
- [ ] Default to Deny when Access is absent. Public access must be an explicit configuration; malformed adapter returns fail closed.
- [ ] Validate grant attribution, identity method, scope and one_per settings. Resolve map-shaped scope against the five-JSONB invariant before extending persistence.
- [ ] Authorize correction separately from completion and keep immutable predecessors; permissions never authorize arbitrary sealed-row updates.
- [ ] Enforce anonymous versus signed-assurance constraints using the actual existing assurance rules; document any design mismatch.
- [ ] Mint unpredictable invitation tokens, persist only hashes, enforce expiry and remaining uses atomically, and test concurrent redemption. Never log raw tokens or deliver them.
- [ ] Enforce one_per subject or opaque key with transactional database guarantees, including anonymous and concurrent cases.
- [ ] Extend the optional schema through versioned migrations as needed, without host identity foreign keys or a core dependency on persistence.
- [ ] Test absent configuration, denied and malformed grants, expired/exhausted invitations, unauthorized correction and cross-scope access.

## Verify

Run the core gates and optional persistence tests. Use concurrent database
transactions to verify invitation limits and one-response constraints.

The closing gates and review in `CLAUDE.md` apply. Record actual commands and
results here at closure.

## Decisions taken

None yet. This work order was created at the phase-3 boundary; implementation
has not started.
