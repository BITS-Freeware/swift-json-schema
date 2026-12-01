# Status

- **Current milestone:** M1 — Core and applicators (2020-12)
- **Last done:** M1 core implemented (2026-11-30): applicators, $ref/$id/$anchor, nested validation keywords. Fixed base-URI registration so nested `$id` nodes resolve to the node that establishes the base (cfed96d).
- **Next step:** M1: get the remaining 2020-12 M1 keyword files fully passing — anchor 17/18, contains 50/68, id 33/52, not 39/40, ref 47/52.
- **Blocked on:** nothing.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-11-30: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-11-30: M0 done — JSON value type, scalar-based parser (fixes combining-mark desync), serializer, validator skeleton, conformance runner (1477/3528 pass), check.sh + CI. Pushed e127127.
- 2026-11-30: M1 core implemented — applicators, $ref/$id/$anchor, nested validation keywords (3147/3528). Pushed 50c3fe5.
- 2026-12-01: Fixed base-URI registration (nested $id nodes now resolve to the establishing node); check green. Pushed cfed96d.
