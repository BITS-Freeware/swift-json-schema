# 0001 — CI Swift toolchain on Linux

## Context

`scripts/check.sh` runs `swift build` and `swift test`. GitHub's
`ubuntu-latest` runners do not ship a Swift toolchain; `macos-latest`
runners do (via Xcode).

## Decision

The CI workflow installs Swift 6.0 on the Linux leg with the
`swift-actions/setup-swift@v2` action (well-known, maintained, MIT). The
macOS leg uses the preinstalled toolchain.

## Consequences

- CI is a CI-only concern; the package itself stays dependency-free.
- The Linux leg is pinned to `ubuntu-24.04`, not `ubuntu-latest`: the
  `setup-swift` action does not support the newer `ubuntu-latest` image
  (26.04). Bump the pin only when the action supports a newer image.
- The pinned Swift version (6.0) is the oldest that supports
  `swift-tools-version: 5.10` manifests comfortably; bump it in the
  workflow only, never in the package manifest, until the package
  itself needs a newer toolchain.
