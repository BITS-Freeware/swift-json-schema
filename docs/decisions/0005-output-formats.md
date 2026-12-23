# 0005 — Output formats

The separate walker described here was replaced by the single evaluation of
[0007](0007-one-evaluation.md). The three entry points are unchanged.

## Context

M6 requires flag, basic and detailed output formats. The conformance suite has no
output-format tests, so the shape is ours to define. The existing `validate`
returns a `Bool` (flag). We need richer reports without disturbing the
conformance path.

## Decision

Add three public entry points on `Validator`:

- `validate(_:schema:base:) -> Bool` — **flag** (unchanged).
- `validateBasic(_:schema:base:) -> [ValidationError]` — **basic**: a flat list
  of every error, each with a JSON-pointer instance path, the keyword, and a
  message.
- `validateDetailed(_:schema:base:) -> ValidationResult` — **detailed**: a tree
  mirroring the schema applicators, each node carrying `valid`, its own
  `errors`, and `children`.

`ValidationError` is `{ instancePath, keyword, message }`. `ValidationResult`
is `{ valid, errors, children }` with an `allErrors` helper that flattens the
tree.

The detailed/basic validation is implemented in a separate `DetailedValidator`
that reuses the same `SchemaResolver` and dialect but walks the schema and
instance in parallel, recording errors instead of short-circuiting on the first
failure. It does not share state with the flag path, so the conformance suite is
unaffected.

## Consequences

- One more file (`DetailedValidation.swift`); the flag path and conformance
  runner are untouched.
- The detailed walker re-implements keyword checks (it cannot reuse the
  short-circuiting `validate`), so it must be kept in sync with the flag path
  when keywords are added.
- `basic` is derived from `detailed` (flattened), so the two never disagree.
