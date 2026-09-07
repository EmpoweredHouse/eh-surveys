# 0002 — Package names, and their availability

Date: 2026-09-07 · Status: accepted

## Decision

Repository `eh-surveys`. Elixir namespace `EhSurveys.*`. Hex packages
`eh_surveys`, `eh_surveys_sign`, `eh_surveys_tsa`, `eh_surveys_ecto`,
`eh_surveys_render`, `eh_surveys_oban`, `eh_surveys_phoenix`. npm package
`@eh-surveys/client`.

## Availability, checked 2026-09-07

All seven Hex names return 404 from `hex.pm/api/packages/<name>`, and the npm
scope `@eh-surveys` returns 404 for `client`. Every name is free.

## Note on the split

`eh_surveys_tsa` is separate from `eh_surveys_sign` deliberately. Signing is
free; qualified timestamping requires a paid third-party service and carries
ASN.1 machinery. A consumer who wants handwritten signatures and no vendor bill
must not acquire an RFC 3161 client in their dependency tree.
