# Vendored JSON Schema Test Suite

The files in `tests/` are a verbatim copy of the `validation/tests/`
directory (including `optional/`) of the [JSON Schema Test Suite](https://github.com/json-schema-org/JSON-Schema-Test-Suite),
upstream commit `e2a68a15cd490750fd6b95e604e4054d7d978d1f`.

Upstream license: MIT (Copyright (c) 2012 Julian Berman); the notice is in `LICENSE` next to this file.

To update: clone the upstream repository at a new commit, copy
`validation/tests/*.json` and `validation/tests/optional/*.json` over the
files here, and update the commit hash above. Do not edit the test files
otherwise.

Notes on the vendored format (as of this commit):

- The suite is a single flat `tests/` directory; each test case carries a
  `compatibility` property that selects the dialects it applies to
  (e.g. `"7"`, `"=2020"`, `"6,<=2019"`).
- Remote schemas are declared inline per test case in an
  `externalSchemas` object (URI → schema), replacing the old `remotes/`
  directory.
- Test cases may carry a `tags` property (`format-assertion`,
  `format-annotation`) describing required behavior.
