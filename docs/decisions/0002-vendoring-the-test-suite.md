# 0002 — Vendoring the Test Suite

## Context

M0 requires the official JSON Schema Test Suite under
`Tests/Conformance/` with a runner that reports pass/fail counts per
draft and keyword file. The upstream repository changed layout between
releases: the copy vendored here (commit
`e2a68a15cd490750fd6b95e604e4054d7d978d1f`) has a single flat
`validation/tests/` directory, per-test-case `compatibility` markers
selecting dialects, and inline `externalSchemas` objects replacing the
old `remotes/` directory.

## Decision

Vendor `validation/tests/*.json` and `validation/tests/optional/*.json`
verbatim under `Tests/JSONSchemaTests/Conformance/tests/` (with
`SOURCE.md` naming the upstream commit). The runner implements the
suite's compatibility-matching pseudocode, skips test cases tagged
`format-assertion`/`format-annotation` until M6, and loads
`externalSchemas` per test case (scoped to the case, per the suite's
rules). `proposals/` is not vendored.

## Consequences

- Updates are a copy-and-update-commit-hash operation, documented in
  `SOURCE.md`.
- Remote-reference tests (M4) work without any network or disk-served
  remotes: the runner registers each test case's `externalSchemas` in
  the validator's schema loader before validating that case.
- The flat layout means one file set serves all three dialects; the
  per-dialect counts come from the compatibility markers.
