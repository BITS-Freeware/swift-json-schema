# Status

- **Current milestone:** M4 — Remote references and vocabularies
- **Last done:** M3 done (2026-12-01): `unevaluatedItems` 71/71, `unevaluatedProperties` 129/129, `dynamicRef` 44/44 for 2020-12. Added `$dynamicRef`/`$dynamicAnchor` with dynamic-scope tracking (outermost-first, per-subschema `$id` base) and the bookend rule. Total 3482/3528.
- **Next step:** M4: pluggable schema loader (suite `remotes/` from disk), `$vocabulary`, meta-schema validation.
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
