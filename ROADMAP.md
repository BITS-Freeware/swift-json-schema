# Roadmap

Goal: `swift-json-schema` 0.1.0, a dependency-free Swift validator (5.10+, macOS 13+, iOS 16+, Linux) for JSON Schema draft 2020-12, 2019-09 and draft-07, passing every required case of the [JSON Schema Test Suite](https://github.com/json-schema-org/JSON-Schema-Test-Suite) for those drafts, with the standard output formats.

Fixed choices: Swift Package Manager only; Foundation only; MIT license; `scripts/check.sh` runs exactly what CI runs (`ubuntu-latest` and `macos-latest`, free on public repositories). Vendor the Test Suite under `Tests/Conformance/` with `SOURCE.md` naming its upstream commit.

## M0: Skeleton and CI
Package `JSONSchema`, a JSON value type that keeps number precision and key order, `scripts/check.sh`, CI, vendored suite, and a test runner that reports pass/fail counts per draft and keyword file.
Done when: check passes and the runner prints counts (everything failing is fine).

## M1: Core and applicators (2020-12)
`$schema`, `$id`, `$ref`, `$defs`, `$anchor`, `allOf`, `anyOf`, `oneOf`, `not`, `if`/`then`/`else`, `dependentSchemas`, `prefixItems`, `items`, `contains`, `properties`, `patternProperties`, `additionalProperties`, `propertyNames`.
Done when: those keyword files pass for 2020-12.

## M2: Validation keywords
Type, enum, const, numeric, string (length counts Unicode code points), array and object keywords.
Done when: those keyword files pass for 2020-12.

## M3: Unevaluated and dynamic references
`unevaluatedItems`, `unevaluatedProperties`, `$dynamicRef`, `$dynamicAnchor`, annotation collection.
Done when: all required 2020-12 files pass. Record the count in `STATUS.md`.

## M4: Remote references and vocabularies
A pluggable schema loader (the suite's `remotes/` served from disk, no network), `$vocabulary`, and meta-schema validation.
Done when: the ref and remote files pass.

## M5: Drafts 2019-09 and 07
Draft-specific behavior selected by `$schema` or an option.
Done when: all required files pass for both drafts.

## M6: Formats and output
The optional `format` assertions (date-time, email, ipv4/6, uri, uuid and the rest) behind an option, and the flag, basic and detailed output formats.
Done when: the optional format files pass with the option on, and output-format tests pass.

## M7: Performance, documentation and 0.1.0
A benchmark recorded in `docs/PERF.md`, an API guide, `CHANGELOG.md`, tag `v0.1.0`.
Done when: the tag is pushed with CI green. Then list "Move to BITS-Freeware" under Needs the Maintainer.
