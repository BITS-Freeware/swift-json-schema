# 0006: Limits for untrusted input, exact numbers, code-point semantics

## Context
An audit found crashes and hangs reachable from untrusted schemas and
instances (`Int(Double)` traps, unbounded parser recursion, ReDoS, quadratic
`uniqueItems`), a validation depth cap that reported "invalid" instead of an
error, and spec deviations (grapheme-cluster lengths, Double number equality,
canonical-equivalence key comparison, dropped lone surrogates).

## Decision
- `JSONParser(maxDepth:)` (default 512) throws `JSONParseError`; lone
  surrogate escapes throw.
- `ValidationLimits` (depth 256, pattern length 1,000, regex input unlimited by default (opt-in, so long strings with a `pattern` keep validating),
  regex time 0.5 s).
  `Validator.validate` stays `Bool` (false when a limit is hit) and the new
  `validateChecked` throws `ValidationLimitError`. The detailed validator
  reports limit failures as validation errors.
- Regular expressions are compiled once (process-wide cache) and every match
  runs with a deadline (the engine's progress callback), because a syntactic
  check for nested repeats missed `(a|aa)+` and `(a+){20}` and rejected safe
  patterns such as `^([a-z]+\.)+[a-z]+$`. An unusable `pattern` or
  `patternProperties` entry fails validation consistently.
- `JSONNumber` equality, hashing and ordering are exact on the decimal text;
  `multipleOf` is exact when the divisor has at most 18 digits, otherwise it
  uses a relative tolerance. `JSONValue` is `Hashable`; `uniqueItems` uses a set.
- String lengths count code points; keys compare by code points.
- The conformance test now fails on any required failure or when the optional
  pass count falls below a recorded baseline, without an environment variable.

## Consequences
Documents with lone surrogates that used to parse (silently altered) now fail.
A schema with an invalid `patternProperties` entry now fails instead of
skipping it. ICU is still not ECMA-262; alternation-based backtracking inside a
repeated group is bounded by the per-match time limit. Public type names
that clash with sibling libraries are unchanged (maintainer decision).
