# 0004 — `$dynamicRef` bookend rule

## Context

`$dynamicRef` (2020-12) resolves to the outermost matching `$dynamicAnchor`
in the dynamic scope (the ordered list of schema resources navigated during
evaluation). The spec says: "If no matching `$dynamicAnchor` is found, see
failed-refs." However, the test suite includes cases where a matching
`$dynamicAnchor` exists in the dynamic scope but the `$dynamicRef`'s own
resource does **not** contain a matching `$dynamicAnchor`. In those cases the
expected behavior is to fall back to a normal `$ref` to the `$anchor` in the
`$dynamicRef`'s own resource, not to use the dynamic-scope match.

The test suite comments call this the "bookending requirement": the
`$dynamicRef`'s own resource must "bookend" the dynamic-scope match by
defining the same `$dynamicAnchor`.

## Decision

In `resolveDynamic`, when the fragment is a plain name (not a JSON Pointer),
first check whether the `docBase` resource (the resource the `$dynamicRef`
lives in) defines a matching `$dynamicAnchor`. If it does, search the dynamic
scope outermost-first for the outermost match. If it does not, skip the
dynamic-scope search entirely and fall back to the `$anchor` in the `docBase`
resource.

## Consequences

- The 3 "without a matching `$dynamicAnchor` in the same schema resource"
  test cases now pass (they fall back to `$anchor` instead of matching a
  never-bookended `$dynamicAnchor` in an outer resource).
- The "multiple dynamic paths" and "avoids the root of each schema" cases
  continue to pass because the `$dynamicRef`'s own resource does define the
  matching `$dynamicAnchor` (the bookend is present).
- The dynamic scope is still tracked correctly (outermost-first, per-subschema
  `$id` base), so genuine dynamic resolution works.
