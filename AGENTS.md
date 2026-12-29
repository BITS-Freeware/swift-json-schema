# Working in This Repository

This guide is for anyone, human or agent, changing this repository. Read `ROADMAP.md` and `STATUS.md` first.

## Working With a Small Context Window

The agent that builds this runs on a model that reads about 65,000 tokens at a time. Work so that never matters:

- Do one milestone at a time, and inside it one small step at a time. Read only the files that step needs.
- Keep every source file under about 400 lines; split before it grows past that.
- Never print a whole large file, log or test output. Use `head`, `tail`, `grep` and `sed -n` to read just the part you need, and pipe long command output through `tail -40`.
- Keep `STATUS.md` short (under 60 lines): current milestone, last done, next step, blocked on, and a dated log of one line per push. Move older log lines to `docs/LOG.md`.
- Write down anything you will need later in `STATUS.md` or `docs/`, not in your head: the next conversation starts from those files.

## Rules

- Run `scripts/check.sh` before every push. It must pass. CI runs the same thing.
- Every change in behavior comes with tests. Every bug fix starts with a test that fails without the fix.
- Never skip, disable or loosen a test or check to get green. Never edit the vendored conformance data except to update it from upstream, and say so in the commit.
- Commit in small steps with clear messages. Never force-push or rewrite pushed history, and never delete `main`.
- Add a dependency only when the gain is clear, from a well-known, maintained project with a permissive license, and record it in `docs/decisions/`.
- Encrypt, sign, and agree keys only with published protocols, through the platform's or a widely used library's implementation, and ask the maintainer before adding any of it.
- Release only by merging a new version into `CHANGELOG.md`, in its own pull request: `.github/workflows/release.yml` then tags and publishes it. Never push a version tag or create a release by hand.
- When a release publishes, or anything the pages describe changes, bring every page under "Web Pages" in `README.md` up to date the same day, with the release notes from `CHANGELOG.md`.
- Record each significant decision in `docs/decisions/NNNN-<slug>.md` (Context, Decision, Consequences).
- When something needs a person (an account, a key, a judgment call), list it under "Needs the Maintainer" in `STATUS.md` and keep going with the next thing you can do. Never stop to ask.

## Public Repository

Everything here is public. Never commit secrets of any kind, email addresses, hostnames, IP addresses, local paths outside the repository, or anything about the machines or services used to develop it. Test data uses obviously fake values (`alice`, `example.com`). Commit messages describe the code only.
