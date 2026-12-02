# Status

- **Current milestone:** M6 — Formats and output (DONE)
- **Last done:** M6 done — format assertions behind a `validateFormats` option (default off) and flag/basic/detailed output formats. `format` is checked in the main `validate` (gated on `validateFormats`, not `validationEnabled`) so it fires even when the validation vocabulary is off; `SchemaResolver.formatAssertionEnabled(root:)` detects the format-assertion vocabulary. Output formats: `Validator.validate` (flag, `Bool`), `validateBasic` (flat `[ValidationError]` with JSON-pointer path + keyword + message), `validateDetailed` (`ValidationResult` tree mirroring applicators, `allErrors` flattens). Implemented in `DetailedValidation.swift` (separate `DetailedValidator`, flag path untouched). 10 output-format tests pass. Optional format files: format-regex 12/12, format-time (leap seconds, not recommended) 10/14, format-assertion 4/4. Total 5783/6325.
- **Next step:** M7 — performance benchmark (`docs/PERF.md`), API guide, `CHANGELOG.md`, tag `v0.1.0`.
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
- 2026-12-01: M6 format-assertion vocabulary detection — `format` checked in main `validate` (gated on `validateFormats`), `SchemaResolver.formatAssertionEnabled(root:)` reads the metaschema's `$vocabulary`. format-assertion 4/4. Total 5783/6325. Pushed (pending).
- 2026-12-02: M6 done — flag/basic/detailed output formats (`validateBasic` flat list, `validateDetailed` tree) in `DetailedValidation.swift`, 10 output-format tests. Total 5783/6325. Pushed (pending).
