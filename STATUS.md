# Status

- **Current milestone:** maintenance after 0.2.0 (all milestones of the roadmap are done).
- **Last done:** full review against the specifications: one evaluation for all outputs, ECMA-262 patterns, and all format tests (3,177 of 3,177 required, 3,144 of 3,148 optional).
- **Next step:** none open.
- **Blocked on:** nothing.

## Needs the Maintainer

- Decide on renaming the public `JSONValue`, `JSONParser`, `JSONSerializer`, `JSONParseError`, and `JSONNumber` (they clash with swift-json-pointer-patch), and on sharing one JSON package across the libraries (breaking).
- Decide on Swift 6 language mode (not enabled).
- `JSONValue.object` is an array of pairs (O(n) lookup from outside); a change would be breaking.

## Log

Older entries are in `docs/LOG.md`.

- 2026-12-23: review against the specifications (see the changelog): one evaluation for flag, basic, and detailed; ECMA-262 patterns; formats; reference resolution; crash and quadratic-time fixes; CI pinned.
- 2026-12-04: audit fixes (limits, ReDoS guard, exact numbers, code-point lengths, hostile-input tests, conformance test now asserts; README states the true result).
- 2026-12-02: moved to BITS-Freeware/swift-json-schema.
- 2026-11-30: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-12-23: version 0.2.0.
- 2026-12-24: releases come from a workflow once CI passes on `main`.
- 2026-12-25: the README lists the web pages to keep current with each release.
- 2026-12-29: the working guide says which cryptography may be added.
