# 0007 — One Evaluation for Every Output

## Context

The flag, basic, and detailed outputs came from two walkers that each checked
every keyword (see 0005). They had drifted apart: the detailed one ignored
`minItems`, `maxItems`, `uniqueItems`, `maxContains`, `dependentRequired`,
`unevaluatedItems`, and `unevaluatedProperties`, so it called invalid
instances valid, and it listed errors of subschemas that are allowed to fail,
such as those in `not`.

## Decision

One internal class, `Evaluation`, checks each keyword once. It runs in a mode
that stops at the first failure and records nothing (flag), or in a mode that
collects a `ValidationResult` tree (detailed, and basic by flattening it).

An unresolved `$ref`, `$dynamicRef`, or `$recursiveRef` is a
`ValidationLimitError.unresolvedReference`: the instance was not judged, which
is not the same as being invalid.

Only the subschemas a specification names are searched for `$id` and anchors,
so an `$id` inside `const`, `enum`, or an unknown keyword is plain data.

## Consequences

- A test runs the whole conformance suite in both modes and compares them.
- A keyword is added in one place.
- `validate` still returns `false` for an unresolved reference. Callers that
  want to tell a broken schema from an invalid instance use `validateChecked`.
