# Status

- **Current milestone:** M1 — Core and applicators (2020-12)
- **Last done:** M0 complete (2026-11-30): package, JSON value type (keeps number text + key order), scalar-based parser, serializer, validator skeleton, vendored suite, conformance runner, check.sh, CI. Runner prints per-draft/per-file counts; check.sh exits 0.
- **Next step:** M1: implement 2020-12 core keywords and applicators (type, enum, const, required, properties, additionalProperties, patternProperties, items, prefixItems, min/maxLength, min/maxProperties, min/maxItems, min/maxLength, multipleOf, minimum, maximum, exclusiveMinimum, exclusiveMaximum, not, allOf, anyOf, oneOf, if/then/else, contains, minProperties, maxProperties, uniqueItems).
- **Blocked on:** nothing.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-11-30: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-11-30: M0 done — JSON value type, scalar-based parser (fixes combining-mark desync), serializer, validator skeleton, conformance runner (1477/3528 pass), check.sh + CI. Pushed e127127.
