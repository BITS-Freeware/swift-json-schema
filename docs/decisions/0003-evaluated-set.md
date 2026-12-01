# 0003 — Threading an evaluated set for `unevaluated*`

## Context

`unevaluatedProperties` and `unevaluatedItems` (2019-09 and 2020-12) require
knowing which property keys / item indices were already "evaluated" by other
applicators at the same instance node. The validator was stateless (returned a
plain `Bool`), so it had no way to accumulate that information.

Per the spec, a property is "evaluated" if it was validated by any of
`properties`, `patternProperties`, `additionalProperties` (schema form),
`allOf`, `anyOf`, `oneOf`, `if`/`then`/`else`, `$ref`, or `dependentSchemas`
applied to the *same* instance. `not` explicitly does **not** contribute.
Composition keywords (`allOf`/`anyOf`/`oneOf`/`if`/`then`/`else`/`$ref`) apply
their subschemas to the same instance, so the subschema's applicators mark the
same keys/indices. Applicators that descend to a child instance
(`properties` values, array items, `contains`) operate on a fresh node.

## Decision

Introduce an `Evaluated` value type (a `Set<String>` of property keys and a
`Set<Int>` of item indices) threaded through validation as an `inout`
parameter. Each applicator marks the keys/indices it covers on the current
node. Composition keywords pass the same `inout` state to their subschemas so
their applicators merge into it; `not` validates against a throwaway copy and
discards the result. Applicators that descend to a child instance pass a fresh
`Evaluated`.

For `anyOf`/`oneOf` the evaluated set is the union of the subschemas that
matched (valid), computed by validating each against a copy and merging the
valid ones.

## Consequences

- The validator is no longer stateless; recursion now threads mutable state.
- `unevaluatedProperties`/`unevaluatedItems` become implementable and correct.
- The `not` annotation test ("annotations are still collected inside a `not`")
  passes because `not` still runs its subschema (collecting evaluated state
  internally) even though it discards the validity result.
