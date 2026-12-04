# Status

- **Current milestone:** M7 — Performance, documentation and 0.1.0 (DONE)
- **Last done:** M7 done — benchmark target (`Sources/Benchmark`) recorded in `docs/PERF.md`, API guide (`docs/API.md`), `CHANGELOG.md`, and tag `v0.1.0` pushed with CI green. Also converted the debug ref test into a real `RefTests` (assertions, no prints). Total 5783/6325.
- **Next step:** none — all milestones complete.
- **Blocked on:** nothing.

## Needs the Maintainer

- Decide on renaming the public `JSONValue`, `JSONParser`, `JSONSerializer`, `JSONParseError` and `JSONNumber` (they clash with swift-json-pointer-patch), and on sharing one JSON package across the libraries (breaking).
- Decide on Swift 6 language mode (not enabled).
- `JSONValue.object` is an array of pairs (O(n) lookup); a change would be breaking.
- `pattern` uses ICU, not ECMA-262 (14 optional cases differ); a hand-written ECMA engine is a larger project.
- `Validator.swift`, `DetailedValidation.swift`, `Formats.swift` and `SchemaResolver.swift` are over 400 lines; splitting them is left for a dedicated refactor.
- `DetailedValidator` does not implement `minItems`/`maxItems`/`uniqueItems`.

## Log

- 2026-12-04: audit fixes (limits, ReDoS guard, exact numbers, code-point lengths, hostile-input tests, conformance test now asserts; README states the true result).
- 2026-12-02: moved to BITS-Freeware/swift-json-schema.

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
- 2026-12-02: M7 done — benchmark target + `docs/PERF.md`, `docs/API.md`, `CHANGELOG.md`, debug ref test converted to `RefTests`. Tag `v0.1.0` pushed with CI green. Total 5783/6325.
