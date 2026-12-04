# swift-json-schema

A JSON Schema validator for Swift (draft 2020-12, plus draft-07 and 2019-09). Works on macOS, iOS and Linux with Swift 5.10 or later.

Conformance: every required test of the vendored official JSON Schema Test Suite passes in all three dialects (3,177 of 3,177). Optional tests (the `format` assertion files, `ecmascript-regex`, `content` and the like) are only partly covered: 2,648 of 3,148 pass. The conformance test fails if a required case fails or the optional count drops. Regular expressions use ICU, not ECMA-262, so a few `pattern` edge cases differ.

## Installation

```swift
.package(url: "https://github.com/BITS-Freeware/swift-json-schema.git", from: "0.1.0"),
// and in your target:
.product(name: "JSONSchema", package: "swift-json-schema"),
```

## Quick start

```swift
import JSONSchema

let schema = try JSONValue.parse(#"{"type": "object", "required": ["name"], "properties": {"name": {"type": "string", "minLength": 2}}}"#)
let resolver = SchemaResolver(root: schema, dialect: .v2020_12)
let validator = Validator(resolver: resolver, dialect: .v2020_12)

let instance = try JSONValue.parse(#"{"name": "alice"}"#)
// The resolver registers the root schema under `SchemaResolver.defaultBase`,
// a lookup key only (nothing is ever fetched), so pass that as `base`.
let ok = validator.validate(instance, schema: schema, base: SchemaResolver.defaultBase)
// true
```

The schema is given twice: to `SchemaResolver` (which indexes `$id`, `$anchor`
and `$ref` targets) and to `validate`. `validate` returns `false` when a limit
stops it (see below); `validateChecked` throws `ValidationLimitError` instead.

## Untrusted input

Schemas and instances may be hostile. `JSONParser(maxDepth:)` (default 512)
throws on deeper nesting. `ValidationLimits` bounds schema depth (256),
`pattern` length (1,000) and the string length a regular expression runs on
(10,000); patterns that repeat a group containing an unbounded repeat, such as
`(a+)+`, are rejected as catastrophic-backtracking risks, and compiled
expressions are cached. Alternation with overlapping branches inside a repeated
group is not detected, so keep `maxRegexInputLength` low for untrusted schemas.

Three output modes are available: flag (`validate -> Bool`), basic
(`validateBasic -> [ValidationError]`) and detailed
(`validateDetailed -> ValidationResult`). See `docs/API.md`.

## Documentation

- `docs/API.md` — API guide.
- `docs/PERF.md` — performance notes and how to run the benchmark.
- `CHANGELOG.md` — release notes.

Status: v0.1.0. See `ROADMAP.md` and `STATUS.md`. License: MIT.
