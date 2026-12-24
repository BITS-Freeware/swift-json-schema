# 0009 — Releases Come From a Workflow

## Context

Releases were made by hand: someone pushed a tag, then wrote the release. That
depends on one person's machine, and nothing ties the tag to a commit that
passed continuous integration.

## Decision

`.github/workflows/release.yml` publishes releases. When `CI` passes on a push to
`main`, it reads the newest version in `CHANGELOG.md`. If that version has no tag,
it creates the tag `vA.B.C` and a GitHub release on the commit that was tested,
with that version's section as the notes. Nobody pushes a version tag or creates
a release by hand.

## Consequences

- Merging a new version into `CHANGELOG.md` releases it, so a version gets its own
  pull request, and approving that merge approves the release.
- Only the commit that added the version can publish it, so a later merge can't
  slip into the release. If that commit's checks never passed, run them again.
- A version heading that the script can't read fails the release job.
- Published tags can't be moved or deleted. A mistake is fixed by the next version.
- The job has `contents: write` and uses only the repository's own token. All
  other workflow permissions stay read-only.
