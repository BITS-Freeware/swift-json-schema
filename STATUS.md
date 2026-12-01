# Status

- **Current milestone:** M6 — Formats and output
- **Last done:** M5 done — all required files pass for draft-07, 2019-09 and 2020-12. Fixed fragment-only `$id` anchors (anchor-legacy 14/14), sibling `$id`/`$ref` base-URI rule (id-legacy 38/38, id.json 52/52 all drafts), draft-07 boolean `dependencies` schemas. Total 3528/3528.
- **Next step:** M6 — optional `format` assertions behind an option (date-time, email, ipv4/6, uri, uuid, rest), then flag/basic/detailed output formats.
- **Blocked on:** nothing.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-11-30: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-11-30: M0 done — JSON value type, scalar-based parser (fixes combining-mark desync), serializer, validator skeleton, conformance runner (1477/3528 pass), check.sh + CI. Pushed e127127.
- 2026-11-30: M1 core implemented — applicators, $ref/$id/$anchor, nested validation keywords (3147/3528). Pushed 50c3fe5.
- 2026-12-01: Fixed base-URI registration (nested $id nodes now resolve to the establishing node); check green. Pushed cfed96d.
- 2026-12-01: Fixed $ref resolution (non-exclusive in 2019-09/2020-12, percent-decode pointer tokens, root $id refines base); id.json 52/52 all drafts. Pushed eb89e3b.
- 2026-12-01: M1 done — all M1 keyword files pass for 2020-12. Fixed external doc registration under fetch URI, draft-07 $id acceptance. Pushed (pending).
- 2026-12-01: M2 done — added `dependentRequired` (20/20 all drafts); all M2 keyword files pass for 2020-12. Total 3309/3528. Pushed (pending).
- 2026-12-01: M4 done — `$vocabulary` support (gate validation keywords by active vocabularies); draft-07 tuple (array) `items` supported. ref + ref-legacy all pass. Total 3504/3528. Pushed 6d8783f.
- 2026-12-01: 2019-09 `$recursiveRef`/`$recursiveAnchor` implemented (nearest-anchor dynamic-scope resolution). recursiveRef 36/36, unevaluatedItems 56/56, unevaluatedProperties 129/129. Total 3517/3528. Pushed 14bbb25.
- 2026-12-01: M5 done — draft-07 boolean `dependencies` schemas, fragment-only `$id` anchor registration, sibling `$id`/`$ref` base-URI rule (fragment-only refs resolve against node base, doc-part refs against parent base). Total 3528/3528. Pushed (pending).
