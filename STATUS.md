# Status

- **Current milestone:** M5 — Drafts 2019-09 and 07
- **Last done:** M4 done — ref and remote files all pass: `ref.json` 18/18 (d07), 50/50 (2019-09), 52/52 (2020-12); `ref-legacy.json` 33/33 (d07), 2/2 (2019-09). `$vocabulary` support (validation-vocabulary keywords gated by active vocabularies). draft-07 tuple (array) `items` now supported. Total 3504/3528.
- **Next step:** M5 — make all required files pass for draft-07 and 2019-09. Remaining failures: `anchor-legacy.json` d07 7/14, `id-legacy.json` d07 36/38, `dependentSchemas.json` d07 18/20, `recursiveRef.json` 2019-09 25/36, `unevaluatedItems.json` 2019-09 55/56, `unevaluatedProperties.json` 2019-09 128/129.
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
