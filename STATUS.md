# Status

- **Current milestone:** maintenance after 0.1.0 (all milestones of the roadmap are done).
- **Last done:** full review against the specifications: one evaluation for all outputs, ECMA-262 patterns, and all format tests (3,177 of 3,177 required, 3,144 of 3,148 optional).
- **Next step:** release 0.2.0.
- **Blocked on:** nothing.

## Needs the Maintainer

- Release 0.2.0 (tag `v0.2.0` on a green commit; the Unreleased section of the changelog is the text).
- Decide on renaming the public `JSONValue`, `JSONParser`, `JSONSerializer`, `JSONParseError`, and `JSONNumber` (they clash with swift-json-pointer-patch), and on sharing one JSON package across the libraries (breaking).
- Decide on Swift 6 language mode (not enabled).
- `JSONValue.object` is an array of pairs (O(n) lookup from outside); a change would be breaking.

## Log

Older entries are in `docs/LOG.md`.

- 2026-12-23: review against the specifications (see the changelog): one evaluation for flag, basic, and detailed; ECMA-262 patterns; formats; reference resolution; crash and quadratic-time fixes; CI pinned.
- 2026-12-04: audit fixes (limits, ReDoS guard, exact numbers, code-point lengths, hostile-input tests, conformance test now asserts; README states the true result).
- 2026-12-02: moved to BITS-Freeware/swift-json-schema.
- 2026-11-30: repository set up with README, AGENTS, ROADMAP and STATUS.
