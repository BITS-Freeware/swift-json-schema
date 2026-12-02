# swift-json-schema

A JSON Schema validator for Swift (draft 2020-12, plus draft-07 and 2019-09) that passes the official JSON Schema Test Suite. Works on macOS, iOS and Linux.

## Quick start

```swift
import JSONSchema

let schema = try JSONValue.parse(#"{"type": "object", "required": ["name"], "properties": {"name": {"type": "string", "minLength": 2}}}"#)
let resolver = SchemaResolver(root: schema, dialect: .v2020_12)
let validator = Validator(resolver: resolver, dialect: .v2020_12)

let instance = try JSONValue.parse(#"{"name": "alice"}"#)
let ok = validator.validate(instance, schema: schema, base: "http://localhost:1234/")
// true
```

Three output modes are available: flag (`validate -> Bool`), basic
(`validateBasic -> [ValidationError]`) and detailed
(`validateDetailed -> ValidationResult`). See `docs/API.md`.

## Documentation

- `docs/API.md` — API guide.
- `docs/PERF.md` — performance notes and how to run the benchmark.
- `CHANGELOG.md` — release notes.

Status: v0.1.0. See `ROADMAP.md` and `STATUS.md`. License: MIT.
