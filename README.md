# swift-json-schema

A JSON Schema validator for Swift (draft 2020-12, plus draft-07 and 2019-09). Works on macOS, iOS, and Linux with Swift 5.10 or later.

Conformance: every required test of the vendored official JSON Schema Test Suite passes in all three dialects (3,177 of 3,177). Tests in the `optional/` directory and the top-level `format-*` files (which also hold some annotation-only cases) count as optional: 3,144 of 3,148 pass. The four that fail are draft-07 cases that treat `contentMediaType` and `contentEncoding` as assertions, which that draft leaves to the implementation; here they are annotations. The conformance test fails if a required case fails or the optional count drops.

Patterns are ECMA-262 regular expressions, as the specification asks: `^` and `$` match only at the ends, `\d` and `\w` are ASCII, and syntax that only ICU has is refused.

## Installation

```swift
.package(url: "https://github.com/BITS-Freeware/swift-json-schema.git", from: "0.2.0"),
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
stops it (see below) or a `$ref` leads nowhere; `validateChecked` throws
`ValidationLimitError` instead, which tells a broken schema from an invalid
instance.

## Untrusted input

Schemas and instances may be hostile. `JSONParser(maxDepth:)` (default 512)
throws on deeper nesting. `ValidationLimits` bounds schema depth (256),
`pattern` length (1,000), the string length a regular expression runs on
(no limit by default; set `maxRegexInputLength` for untrusted input) and the time one regular expression match may take (0.5 s, so
catastrophic backtracking such as `(a+)+` or `(a|aa)+` ends in an error
instead of a hang; once one match times out, the rest of that call skips
regular expressions). Compiled expressions are cached.

The limits are sized for release builds, which run the defaults on a 512 KB
thread stack. Debug builds use far larger frames (about 1.5 MB for parser depth
512, 2 to 4 MB for validation depth 256), so on a small secondary-thread stack
in debug, lower `maxDepth`.

Three output modes are available: flag (`validate -> Bool`), basic
(`validateBasic -> [ValidationError]`) and detailed
(`validateDetailed -> ValidationResult`). See `docs/API.md`.

## Documentation

- `docs/API.md` — API guide.
- `docs/PERF.md` — performance notes and how to run the benchmark.
- `CHANGELOG.md` — release notes.

Status: v0.2.0. See `ROADMAP.md` and `STATUS.md`. License: MIT.

## Web Pages

- [swift-json-schema on bristleconeit.com](https://bristleconeit.com/freeware/swift-json-schema/): what it does, how to install it, and the release notes
