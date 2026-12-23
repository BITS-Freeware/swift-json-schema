# 0008 — Translating ECMA-262 Patterns to ICU

## Context

JSON Schema patterns are ECMA-262 regular expressions, and the package used to
hand them to `NSRegularExpression`, which is ICU. The two give the same text
different meanings: ICU's `$` matches before a final line break, `\d` and `\w`
match digits and letters of every script, `[[a]` opens a nested set, and `\A`
or `(?i)` are accepted although ECMA-262 has neither.

## Decision

`ECMAPattern` rewrites a pattern to ICU syntax with the ECMA-262 meaning (with
the `u` flag), and refuses what ECMA-262 does not have. `NSRegularExpression`
still does the matching, so the time limit of 0006 still applies.

A hand-written engine would remove the dependence on ICU's version, but it
would be a second regular expression engine to keep correct, for no known case
that the translation gets wrong.

Two constructs are more lenient than the `u` flag asks for, because schemas in
use contain them: a lone `{`, `}`, or `]` is a literal, and so is an escaped
punctuation character that needs no escape.

## Consequences

- Every pattern test of the official suite passes, optional ones included.
- Patterns that relied on ICU-only syntax are now reported as unusable.
