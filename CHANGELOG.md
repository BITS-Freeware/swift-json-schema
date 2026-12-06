# Changelog

All notable changes to `swift-json-schema` are listed here. The format is
based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Fixed

- Out-of-range numeric keywords (`maxLength: 1e999` and similar) no longer
  crash; they are clamped (`JSONNumber.clampedInt`).
- The parser has a nesting limit (`JSONParser(maxDepth:)`, default 512) and
  throws instead of overflowing the stack.
- `pattern` / `patternProperties`: expressions are cached, their length is limited (input
  length can be limited too, off by default), and a match that runs longer than
  `ValidationLimits.maxRegexSeconds` (default 0.5) is abandoned and reported
  as `ValidationLimitError.regexTimedOut`, so catastrophic backtracking cannot
  hang validation.
  An unusable pattern now fails validation for both keywords (previously
  `patternProperties` skipped it).
- An object with a repeated key keeps the last value for lookups, equality and
  hashing (equality was not reflexive for such objects, so `uniqueItems` and
  `enum` could miss them).
- `minLength` / `maxLength` count code points, not grapheme clusters.
- `uniqueItems` is linear (hashing) instead of quadratic.
- Exceeding the validation depth limit is reported by the new
  `Validator.validateChecked` as `ValidationLimitError.depthExceeded`; the
  detailed and basic outputs also stop at the limit instead of recursing forever.
- Numbers compare exactly (`const` / `enum` / `uniqueItems` / ordering) and
  `multipleOf` no longer uses an absolute 1e-9 tolerance. `bignum` optional
  tests now pass.
- Object keys compare by code points, not canonical equivalence.
- Behavior change: a lone surrogate escape (`"\ud800"`) is a parse error
  instead of being silently dropped.
- Removed an unused-variable compiler warning.

### Added

- `ValidationLimits`, `ValidationLimitError`, `Validator.validateChecked`,
  `JSONNumber.clampedInt`; `JSONValue` and `JSONNumber` are `Hashable`;
  `JSONParseError` is `Sendable` and `Equatable`.
- Hostile-input regression tests; the conformance test now fails on any
  required failure or if optional passes drop below the baseline.
- Licence notice for the vendored test suite; a Swift 5.10 CI job.

### Changed

- README: states the measured conformance result, Swift 5.10 or later, an
  install snippet and a quick start that does not use a test host as the base.

## [0.1.0] - 2026-12-02

First release. A dependency-free JSON Schema validator for Swift.

### Added

- JSON value type (`JSONValue`) with a scalar-based parser and serializer.
- Validation for draft-07, 2019-09 and 2020-12, selected by `$schema` or an
  explicit `SchemaDialect`.
- All core keywords: applicators (`allOf`, `anyOf`, `oneOf`, `not`),
  logical (`if`/`then`/`else`), property keywords (`properties`,
  `patternProperties`, `additionalProperties`, `required`, `dependentRequired`,
  `dependentSchemas`, `dependencies`), array keywords (`items`, `prefixItems`,
  `additionalItems`, `contains`, `minItems`, `maxItems`, `uniqueItems`),
  numeric/string keywords, `enum`, `const`, `type`.
- `$ref`, `$id`, `$anchor`, `$dynamicRef`, `$recursiveRef`/`$recursiveAnchor`,
  and external-document resolution via `SchemaResolver`.
- `$vocabulary` support: validation keywords are gated by the active
  vocabularies of the schema's metaschema.
- Optional `format` assertions (date-time, email, ipv4/6, uri, uuid and the
  rest) behind a `validateFormats` option, default off.
- Three output modes on `Validator`: flag (`validate -> Bool`), basic
  (`validateBasic -> [ValidationError]`) and detailed
  (`validateDetailed -> ValidationResult`).
- Conformance runner over the official JSON Schema Test Suite; the required
  files pass for all three drafts.
- Benchmark target (`Benchmark`) and `docs/PERF.md`.
