# Contributing

## Workflow

Work lands on feature branches branched from `dev`; merges to `main`
happen only via reviewed pull request. One PR per change; squash on
merge. CI (`pre-commit`, `build`, `prove`, `test`, `sast`) must pass.

## Bars

- SPARK Silver: `./scripts/prove.sh` is clean (bounded run: address-space
  cap, explicit steps and timeout). No new warnings from `alr -n build`.
- Tests: `alr -n --chdir=tests build && ./bin/test_all` is green. The
  suite covers unit checks, all 39 entry fixtures (parsed, validated,
  compared with the generated expectation table), and the byte-exact
  pattern dumps under `tests/expected/`. AUnit is a test-only crate;
  it must never appear in the root solution (`alr -n show --solve`).
- Docs sync: behavior changes update `SPECIFICATION.md`, `DESIGN.md`,
  `CHANGELOG.md`, `ROADMAP.md`, and `README.md` in the same change.
- Public API changes require a `SPECIFICATION.md` delta plus a
  `CHANGELOG.md` entry.

## AI use disclosure

Contributions produced with AI assistance name the model family in the
commit trailer (`Assisted-by:`). AI-authored code is held to the same
Silver bar; the prover is the verifier, not the author.

## Style

Ada 2022, `Pascal_Case` types, `Camel_Case` subprograms, explicit
contracts on public specs. First name only in shared artifacts.
