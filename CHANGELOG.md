# Changelog

## 0.3.0 (M2b — NUMBER option surface)

- `NUMBER()` now implements the reference's allowed option list:
  `minimumFractionDigits`, `maximumFractionDigits`,
  `minimumIntegerDigits`, and `useGrouping`. Caller options merge over
  the argument's own options (the reference's
  `{...arg.opts, ...opts}`), and an unusable option value reports
  `Invalid_Option` and renders the raw decimal fallback — the same
  place where the reference reports the `Intl` `RangeError` and falls
  back to `String(value)`.
- Options the reference's `NUMBER_ALLOWED` list does not contain
  (`style`, `currency`, `currencyDisplay`, `unitDisplay`, the
  significant-digit options, unknown names) are ignored, as in the
  reference. Currency/unit styles are a caller-side host-text concern;
  a date or datetime argument is an epoch-millisecond number in the
  Ada API.
- `Fluent.Locale.Format_Number` is now a decimal formatter rather than
  a three-fraction-digit one: up to 18 fraction digits, configurable
  grouping, minimum integer digits, half-away-from-zero rounding, and
  a 10^18 magnitude bound. `Number_Options` gains
  `Minimum_Integer_Digits` and widens the fraction fields to 18.
  `Value` carries the number options (`Max_Fraction`,
  `Max_Fraction_Set`, `Use_Grouping`, `Min_Integer`, `Options_Ok`) so
  literals, caller values, and `NUMBER()` results all format through
  one path; `Make_Number` gains a `Number_Options` overload.
- Literal precision is no longer capped at three fraction digits:
  `1.2345` renders as `1.2345` and `1.0300` keeps its trailing zero.
  Values are rounded from their binary double; Intl rounds the
  shortest decimal representation, so a value whose shortest decimal
  differs from its binary expansion near the requested digit (for
  example `1.005` at two digits, or `999999999999999.9`) can differ.
  No upstream case exercises that edge; the model is documented in
  `DESIGN.md` and `SPECIFICATION.md`.
- Parity: `tests/parity/MATRIX.md` now inventories 245 cases — the
  old regeneration command only matched double-quoted test names and
  missed `functions_builtin_test.js`'s single-quoted currency case.
  Of the 8 NUMBER cases, 4 are green and 4 are Ada-equivalent (the
  date/datetime argument shape, the caller-side currency option bag,
  and the unsupported-object argument); the 7 DATETIME cases in the
  same file are M2c. Totals: 174 green, 41 DATETIME, 2 locale-bound,
  10 resource-loading, 17 Ada-equivalent, 1 documented divergence.
- Version moved to 0.3.0.

## 0.2.0 (M2a — resolver core)

- Added `Fluent.Bundle` as a real resolver: `Create` copies a parsed
  resource into bounded storage; `Format`/`Format_Attribute` render
  text, number literals (with literal precision), `$variables`,
  message and attribute references, terms with fresh parameter scopes,
  select expressions (value match, then plural category), nested
  placeables, and runtime functions registered with `Add_Function`.
  Isolation (`Set_Isolating`) and a text transform (`Set_Transform`)
  match the reference behaviour; errors are values appended to an
  `Error_State`, never raised.
- Expansion is bounded: more than 100 placeables or eight reference
  levels report `Too_Large` and collapse the result to `{???}`, the
  reference's fatal `RangeError`; cycles are detected per pattern span
  and degrade only the offending reference.
- Added `Fluent.Locale.Format_Number` (en-US default shape, up to
  three fraction digits, `NaN`/infinity and higher precision refused)
  and `Plural_Of_Number`; added
  `Fluent.Errors.Error_State` with `Clear`/`Report`; renamed the
  unknown-variable kind and added function/type/range kinds.
- Parity: `tests/parity/MATRIX.md` records 170 of 244
  `@fluent/bundle@0.19.1` cases green, 34 scheduled for DATETIME, 14
  for the `NUMBER` option surface, 12 locale-bound, 13 Ada-equivalent,
  1 documented parser divergence (message attribute as selector,
  E0018).
- `Fluent.Pattern` accepts attributed term calls as selectors
  (`-term.attr(arg: …) ->`), matching the fixtures.
- `Value` is a flat record (`Kind`, `Text`/`Len`, `Number`,
  `Min_Fraction`) rather than a variant; a none value carries its
  fallback image in `Text`. Code that read `V.Fallback` /
  `V.Fallback_Len` reads `V.Text` / `V.Len`.
- `Fluent.Bundle.Function_Handler` is a procedure
  `(Args : Call; Result : out Value)` instead of a function returning
  `Value`. SPARK cannot prove the feasibility of a function type whose
  result is a record with an array component, and the procedure form
  has no such obligation; handlers registered with `Add_Function` now
  write their result.
- Values fail closed at the documented bounds instead of raising: a
  source span outside the parsed source, an identifier longer than
  `Max_Identifier_Length`, a diagnostic image longer than
  `Max_Argument_Text` (truncated), and a `\U` escape above `16#10FFFF#`
  (becomes U+FFFD, like a lone surrogate) all resolve to the same
  behaviour as the reference's own error paths or to a replacement
  character, never to a constraint error.
- Version moved to 0.2.0.

## Unreleased (test harness — AUnit)

- Tests moved to AUnit 26.0.0 in a separate test-only Alire crate
  (`tests/alire.toml`, `alr -n --chdir=tests build`), so AUnit never
  enters the published crate's dependency graph. The runner maps
  failed assertions to a non-zero exit status.
- Three suites replace the standalone drivers: `units` (former M0),
  `entries` (former M1a, now parsing and validating all 39 fixtures
  instead of skipping the 18 pattern-dependent ones), and `patterns`
  (former M1b differential, now compared in-process against
  `tests/expected/<fixture>.dump`).
- `tests/dump_expected.py` gains `--out-dir` to write the expected
  dumps as files and keeps its stdout mode; the pattern suite no longer
  pipes a binary through `diff`.
- Removed the fixture deferral mechanism: with validation in the entry
  suite, no fixture is skipped.

## Unreleased (crate identity — fluent_ftl_speaker)

- Renamed the crate and GNAT project from `fluent_translation_in_ada` to
  `fluent_ftl_speaker` (`Fluent_Ftl_Speaker` project,
  `fluent_ftl_speaker.gpr`, `Library_Name`, Alire manifest). The crate is
  not published to the Alire index; consumers use a path dependency.
- No Ada package renames: the `Fluent.*` namespace is unchanged, and no
  source file moved.
- README now states the pre-1.0 status: parser and pattern AST complete
  and proof-clean, resolver and locale services still M0 placeholders,
  public API unstable until 1.0.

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
- Proof hardening: the pattern cursor carries the source bound in its
  subtype; the tree is reset through its counters instead of a
  whole-record aggregate; redundant range checks on subtype-bounded
  state were dropped. Zero build warnings.
- Changed `Fluent.Pattern.Validate_Resource` precondition: adds
  `Entries'Length < Natural'Last`, an environmental bound the prover
  needs for the in-place tail shift (any allocatable entry table
  satisfies it; no behaviour change).
- Silver proof green: 1384 checks, 0 unproved, with the bounded
  configuration (`--steps=100000 --timeout=120 --no-loop-unrolling`,
  6 GiB address-space cap). CI now runs `scripts/prove.sh` (timestamped
  log, peak-RSS sampling, resumable Why3 session) instead of a bare
  `gnatprove` invocation.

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
