# API Guide

`swift-json-schema` is a dependency-free JSON Schema validator for Swift. It
supports draft-07, 2019-09 and 2020-12, selected by the schema's `$schema`
keyword or by an explicit dialect.

## Types

- **`JSONValue`** — the JSON value type. Parse with `JSONValue.parse(_:)` and
  serialize with `JSONSerializer.serialize(_:pretty:)`.
- **`SchemaDialect`** — `.draft07`, `.v2019_09`, `.v2020_12`.
- **`SchemaResolver`** — resolves `$ref`/`$id`/anchors. Build one per root
  schema, optionally with external documents.
- **`Validator`** — the validator. Three output modes (below).
- **`ValidationError`** — one error: `instancePath` (JSON pointer), `keyword`,
  `message`.
- **`ValidationResult`** — detailed output: `valid`, `errors`, `children`
  (applicator tree), and `allErrors` (flattened).

## Basic usage

```swift
import JSONSchema

let schema = try JSONValue.parse(#"""
{
  "type": "object",
  "required": ["name"],
  "properties": { "name": { "type": "string", "minLength": 2 } }
}
"""#)

let resolver = SchemaResolver(root: schema, dialect: .v2020_12)
let validator = Validator(resolver: resolver, dialect: .v2020_12)

let instance = try JSONValue.parse(#"{"name": "alice"}"#)
let ok = validator.validate(instance, schema: schema, base: "http://localhost:1234/")
// true
```

`base` is the base URI the root schema is resolved against. Use any stable
URI; it only matters for resolving relative `$id` and `$ref` values.

## Output modes

All three are on `Validator` and share the same `resolver`/`dialect`/
`validateFormats` configuration.

### Flag

```swift
let ok: Bool = validator.validate(instance, schema: schema, base: base)
```

Returns `true`/`false`. Short-circuits on the first failure.

### Basic

```swift
let errors: [ValidationError] = validator.validateBasic(instance, schema: schema, base: base)
// empty when valid; otherwise one entry per failing keyword
```

A flat list of every error, each with a JSON-pointer `instancePath`, the
failing `keyword`, and a human-readable `message`.

### Detailed

```swift
let result: ValidationResult = validator.validateDetailed(instance, schema: schema, base: base)
result.valid          // Bool
result.allErrors      // [ValidationError], flattened from the whole tree
result.children       // applicator tree (properties, items, then/else, ...)
```

The detailed result mirrors the schema's applicators: each child carries the
keyword, a label (e.g. the property name), the `instancePath`, and its own
`ValidationResult`.

## Formats

`format` is an annotation by default (it never fails validation). To make it
an assertion, pass `validateFormats: true`:

```swift
let validator = Validator(resolver: resolver, dialect: .v2020_12, validateFormats: true)
```

The choice is yours, whatever the schema's `$vocabulary` says. To follow the
metaschema instead, pass `resolver.formatAssertionEnabled(root: schema)`.
Unknown formats never fail. Supported formats: date-time, date, time,
duration, email, idn-email, hostname, idn-hostname, ipv4, ipv6,
uri, uri-reference, iri, iri-reference, uri-template, json-pointer,
relative-json-pointer, uuid, regex, and the older color, host-name, and
ip-address.

## Broken schemas and limits

`validate` returns `false` when it could not finish. `validateChecked` throws
a `ValidationLimitError` instead: `.unresolvedReference` when a `$ref`,
`$dynamicRef`, or `$recursiveRef` names a schema the resolver does not know,
`.unusablePattern` when a pattern is not a valid ECMA-262 regular expression,
and `.depthExceeded`, `.regexTimedOut`, or `.regexInputTooLong` when a limit of
`ValidationLimits` was reached. The basic and detailed outputs list the same
failures as errors.

## External documents

Nothing is ever fetched. Pass additional documents to the resolver, keyed by
their base URI:

```swift
let external: [String: JSONValue] = [
    "http://localhost:1234/other.json": otherSchema
]
let resolver = SchemaResolver(root: schema, external: external, dialect: .v2020_12)
```

## Conformance

The package vendors the official JSON Schema Test Suite under
`Tests/JSONSchemaTests/Conformance`. `scripts/check.sh` builds the package and
runs the conformance runner plus the unit tests; CI runs the same thing.
