# Status

- **Current milestone:** M4 — Remote references and vocabularies
- **Last done:** M4 (in progress): `$vocabulary` support — validation-vocabulary keywords gated by the active vocabularies in the document's metaschema (2019-09/2020-12); draft-07 always validates. `vocabulary.json` 5/5 both drafts. `ref.json` 52/52 (remote schemas via inline `externalSchemas`). Total 3484/3528.
- **Next step:** M4: fix `ref-legacy.json` draft-07 "relative pointer ref to array" (JSON pointer into an array, `#/items/0`); then meta-schema validation.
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
