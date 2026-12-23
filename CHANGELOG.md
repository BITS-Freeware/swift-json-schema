# Changelog

All notable changes to `swift-json-schema` are listed here. The format is
based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [0.2.0] - 2026-12-23

### Fixed

- The basic and detailed outputs agree with `validate`. They ignored
  `minItems`, `maxItems`, `uniqueItems`, `maxContains`, `dependentRequired`,
  `unevaluatedItems`, and `unevaluatedProperties`, and listed errors of
  subschemas that may fail, such as the one in `not`.
- Schemas no longer crash validation with a negative array index in a `$ref`
  (`#/prefixItems/-1`) or an identifier without a path (`http://`), and the
  default limits now really fit a 512 KB thread stack in release builds.
- Patterns have their ECMA-262 meaning instead of ICU's: `$` does not match
  before a final line break, `\d`, `\w`, and `\b` are ASCII, `[[a]` and `[a&&b]`
  are plain classes, and ICU-only syntax such as `\A`, `(?i)`, and `a++` is
  refused. An empty pattern matches everything.
- Formats follow their specifications: 496 more optional tests of the official
  suite pass (3,144 of 3,148). New or rewritten checks cover internationalized
  hostnames (IDNA 2008), IRIs, URI templates, durations, leap seconds, and
  e-mail addresses, and no format accepts digits or letters outside ASCII
  where its grammar has none.
- `$ref` is resolved as RFC 3986 says, and an `$id` inside `const`, `enum`, or
  an unknown keyword is no longer taken for an identifier. A subschema with
  its own `$schema` is evaluated in that dialect.
- `$ref` next to `$dynamicRef` or `$recursiveRef`: both apply.
- Draft-07 schemas ignore keywords that came later, such as
  `dependentRequired` and `minContains`.
- The JSON parser refuses unescaped control characters in strings and
  malformed `\u` escapes such as `\u+123`.
- Validating an object with many members takes linear time.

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

- `ValidationLimitError.unresolvedReference`: `validateChecked` throws it when
  a reference names an unknown schema. `validate` returns `false`, as before.
- `ValidationChild.isRequired`: whether a failure of the child counts against
  its parent.

- `ValidationLimits`, `ValidationLimitError`, `Validator.validateChecked`,
  `JSONNumber.clampedInt`; `JSONValue` and `JSONNumber` are `Hashable`;
  `JSONParseError` is `Sendable` and `Equatable`.
- Hostile-input regression tests; the conformance test now fails on any
  required failure or if optional passes drop below the baseline.
- Licence notice for the vendored test suite; a Swift 5.10 CI job.

### Changed

- `ValidationResult.allErrors` is empty for a valid result and leaves out
  branches that did not have to match.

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
