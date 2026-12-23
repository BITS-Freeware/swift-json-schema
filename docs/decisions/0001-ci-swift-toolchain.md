# 0001 — CI Swift Toolchain on Linux

## Context

`scripts/check.sh` runs `swift build` and `swift test`. The first version of
the workflow installed Swift with the third-party `swift-actions/setup-swift`
action, because GitHub's Linux image was thought not to have a toolchain. It
does have one, and the action held the job on an older image.

## Decision

- The `check` jobs use the toolchain that comes with `ubuntu-latest` and
  `macos-latest`.
- The Swift 5.10 floor is tested in the official `swift:5.10` container.
- `actions/checkout` is the only action used, pinned to a full commit SHA,
  and the workflow has read-only permissions.

## Consequences

- No third-party code runs in CI.
- The newest toolchain changes with the image, so a new compiler can turn CI
  red without a change here. The 5.10 job does not move.
