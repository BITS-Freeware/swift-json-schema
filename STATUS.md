# Status

- **Current milestone:** M2 — Validation keywords
- **Last done:** M1 core implemented (2026-12-01): all M1 keyword files pass for 2020-12. Fixed $ref resolution (non-exclusive in 2019-09/2020-12, percent-decode pointer tokens, root $id refines base), external doc registration under fetch URI, and draft-07 $id acceptance. Pushed eb89e3b.
- **Next step:** M2: get the remaining 2020-12 M2 keyword files fully passing — const 52/54, enum 54/55, multipleOf 12/13, required 11/18, uniqueItems 63/65.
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
