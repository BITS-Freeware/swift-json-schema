# Changelog

All notable changes to `swift-json-schema` are listed here. The format is
based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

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
