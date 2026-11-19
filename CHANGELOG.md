# Changelog

## Unreleased (M1b — pattern parsing)

- Added `Fluent.Pattern`: recursive-descent pattern parser
  (`Parse_Pattern`, `Validate_Resource`) producing a structural AST
  (text elements, placeables, string/number literals, variable/message/
  term references, function calls with positional/named args, select
  expressions with variants) under SPARK Silver; invalid patterns
  invalidate their entry (Junk) with entry-level recovery.
- Added `tests/test_m1b.adb` differential driver: full AST-vs-JSON dump
  compared byte-for-byte against `dump_expected.py` over all 39 pinned
  upstream fixtures (39/39 identical); CI runs the diff.
- Vendored upstream JSON fixtures pinned at `projectfluent/fluent`
  `3dbb402` (`tests/fixtures/upstream/` + `PIN.md` + `SHA256SUMS`).
- Pattern dedent matches the reference per-value common-indent rule
  exactly (pre-scan with placeable-line votes, string-aware brace
  tracking), verified input-by-input against `fluent.js`.
- M1a entry-boundary follow-ups: column-0 attribute lines attach to the
  entry; column-0 lines inside open placeables continue only with a
  continuation reason; attached comments detach when the entry's
  pattern is invalid.

## Unreleased (M1a — entry-level parser)

- Added `Fluent.Syntax.Parse_Resource`: recursive-descent entry parser
  (messages, terms, attributes, `#`/`##`/`###` comments, Junk recovery)
  with source spans and brace-depth-aware raw value spans.
- Changed `Fluent.Syntax.Entry_Node`: pattern text replaced by `Text_Span`
  source indices; attributes, attached comments, and `Group_Comment` /
  `Resource_Comment` kinds added (public API change per design notes).
- Added `tests/test_m1a.adb` fixture driver: 21 all-valid upstream
  fixtures asserted (entry-kind + identifier sequences); 18
  pattern-semantic fixtures deferred with reasons to M1b.
- Added `examples/parse` and `examples/fallback` (three-example floor).
- Fixed CI: verified action tags, `pre-commit` gate job, Alire env in
  `prove`/`test` jobs (M0 CI never passed).
- Fixed CI toolchain: exact release pins (`gnat_native`/`gprbuild`/
  `gnatprove`/`vss_text`) — the solver previously preferred system
  gprbuild 2024.1 over the selected 26.0.1, leaving runners without an
  Ada compiler; fail-fast `Verify pinned toolchain` step in
  `build`/`prove`/`test`; duplicate runs cancelled via `concurrency`.
- Changed pre-commit secret scan from Gitleaks to Betterleaks per §8.
- Added required repo files: `MAINTAINERS.md`, `ROADMAP.md`, `SECURITY.md`,
  `AGENTS.md`, `THIRD_PARTY_NOTICES.md`, `CONTRIBUTING.md`,
  `CODE_OF_CONDUCT.md`, `marketing.md`; shields.io README rework.

## 0.1.0 — 2026-10-17 (M0 bootstrap)

- SPARK Silver contracts for `Fluent(.Errors/.Syntax/.Locale/.Bundle/.Resource/.Unicode)`; 37 checks proved, zero build warnings.
- VSS boundary (`vss_text ^26.2.0`); pure-Ada core, no ICU4C.
- Repo floor: README, SPECIFICATION, DESIGN, pre-commit, CI (build/prove/test/sast), Renovate, M0 tests, hello example.
