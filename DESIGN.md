# DESIGN — fluent-ftl-speaker

## Choices

- Strings: VSS `Virtual_String` (`vss_text ^26.2.0`). Core logic stays in
  SPARK-compatible fixed `String` buffers; all VSS conversions are isolated
  in `Fluent.Unicode` (`SPARK_Mode => Off` by design) so Silver covers the
  rest. `vss ^25.0.0` was rejected: it fails to build on GNAT 16.1
  (`vss-strings-cursors-iterators-characters.adb:76:43: actual for aliased
  formal "Position" has wrong accessibility`).
- SPARK Silver everywhere except the Unicode edge adapter. Proof project
  `prove_fluent.gpr` excludes `fluent-unicode.*` because GNATprove 16.1
  crashes generating representations for VSS UCD
  (`Storage_Error` at `vss-implementation-ucd_core.ads:771`); adapter is
  verified by build + review. Revisit when the prover handles VSS 26.
- Reference posture: Pony port
  (`ftl-fluent-runtime-in-pony-rg`) informed lenient entry recovery and
  errors-as-values only; no code ported.
- Runtime shape mirrors `fluent-rs` (`fluent-syntax` / `fluent-bundle` /
  `fluent-resource` + `langneg`/`fallback`) and upstream EBNF.
- `Make_Tag` uses a bounded `1 .. Len` copy loop with a `Text'First`
  precondition so the `Text'First + K - 1` indexing is provably
  overflow-free.
- `Count_Entries` is an M0 entry-candidate heuristic (non-indented,
  non-blank lines); `Parse_Resource` (M1a) is the real entry parser.
- Patterns are stored as source spans, not copied text: entry nodes stay
  small on the stack and M1b parses pattern contents from the spans.
  Removing the copied `Value : Pattern_Text` is a public API change
  recorded here and in `CHANGELOG.md`.
- M1b spans-to-AST (`Fluent.Pattern`): one `Parse_Elements` pass per
  value span (top-level values and each variant value get their own
  pass, matching the reference's per-`getPattern` scope). All node
  kinds live in fixed node pools; parent→child links use contiguous
  index-ref pools (`Element_Refs`, `Variant_Refs`, `Argument_Refs`)
  instead of inline ranges, because nested parsing interleaves appends
  and a shared (First, Count) range would break. Text accumulates in a
  4_096-byte pool; expression/variant/argument depth is capped at 8.
- M1b proof posture: the cursor (`Pos`/`Last`) carries its source
  bound in a subtype, so one-past-the-end arithmetic is in range by
  construction instead of being re-inferred at every use. `Parse_Pattern`
  clears the tree through its counters instead of a whole-record
  aggregate: the aggregate made every proof goal drag a multi-kilobyte
  state and the parser reuses one tree across entries, so a plain
  default-initialized `out` parameter was not enough. `Validate_Resource`
  requires `Entries'Length < Natural'Last` because its junk recovery
  shifts the entry tail in place; the bound is environmental (no
  allocatable table comes close) and is the only public-contract delta.
  Redundant range checks on subtype-bounded state were dropped so the
  build carries zero warnings; proof budget stays bounded
  (`--timeout`/`--steps` under an address-space cap) per the
  proof-safety rules.
  Calibration (2026-12): the unit proves at Silver with
  `--steps=100000 --timeout=120 --no-loop-unrolling` under a 6 GiB
  address-space cap — 1384 checks, 0 unproved. The hardest successful
  check used ~6.6k steps, so the larger budget is headroom for the
  awkward formula shapes, not a routine requirement.
  `--no-loop-unrolling` is a structural proof switch and lives in
  `prove_fluent.gpr`; the budget lives in `scripts/prove.sh`, which CI
  invokes. `--no-inlining` was measured and rejected (48 unproved
  checks versus 6 at the time), consistent with the blow-up order in
  the proof-safety rules.
- M2a proof posture (resolver): the representation states the facts
  the prover would otherwise re-derive at every call site.
  `Value` is a flat record instead of a variant: SPARK cannot prove
  that assigning a value of another variant to an `out` parameter is
  safe, so every producer (`Eval_Message`, `Eval_Term`, `Eval_Call`,
  `Eval_Select`, `Eval_Expression`, `Eval_Variable`) produced
  discriminant-check goals it could never discharge; the flat form also
  has a smaller worst case (one bounded text buffer instead of two).
  `Eval_Term`/`Eval_Call`/`Eval_Select` state the expression kind and
  index they were called for, `Find`, `Find_Function`, `Find_Attribute`,
  `Parse_Decimal`, `Unescape` and `Slice` state the postconditions
  their callers index and size with, and the helpers that touch source
  spans or tree ref pools (`Slice`, `Unescape`, `Copy_Name`,
  `Render_Pattern_Span`, `Render_Elements`, the argument and variant
  loops) test the range they need and fail closed (`Parse_Error`, an
  empty slice, a zero-length name) on a state the parser cannot
  produce. Counters with a cap (`Context.Placeables`, `Path_Len`) are
  typed to it and tested before the increment; `Push`/`Pop` are total.
  Two real fail-closed gaps closed with this: a diagnostic image longer
  than `Max_Argument_Text` and a `\U` escape above `16#10FFFF#` used to
  raise (the image truncates, the code point becomes U+FFFD).
  `Function_Handler` is a procedure with an `out` result for the same
  reason: SPARK's feasibility check on a function type cannot be
  discharged when the result is a record with an array component (it
  fails down to a 64-character buffer, while a bare-array result or a
  scalar-only record is fine), and an `out` parameter has no such
  obligation.
  Measurement note: an unprovable check costs its full timeout and is
  then retried, so ~70 unprovable checks made the unit look like a
  multi-hour job (one CI run reached the 1.5 h mark before being
  cancelled) while the provers themselves were fine.
  Calibration (2026-12, resolver included): 2062 checks, 0 unproved,
  `--steps=100000 --timeout=120 --no-loop-unrolling` under the 6 GiB
  address-space cap; full run ≈16 min from a clean session, peak
  prover-tree RSS 1.3 GiB, hardest successful check 27 267 steps
  (about 3.7× headroom in the step budget). The budget is unchanged
  from M1b: what changed is that every check became provable, not
  that the prover got more room.
- M1b dedent is a pre-scan, not a transform: each `Parse_Elements`
  pass first scans its span for the value's common indent (minimum
  leading-space count over the value's own non-blank lines — first
  line only for a fresh start, placeable-start lines vote, lines
  nested inside placeables are skipped via brace depth with string
  awareness, and a line-start `[`, `*` or `}` at depth zero ends the
  value, mirroring the main loop's range exits). Fresh lines then shed
  up to that many spaces during parsing, so the pool holds dedented
  text directly and `Flush_Text` only strips trailing whitespace.
  This matches the reference exactly, including the counter-intuitive
  cases: a zero-indent placeable line drags the minimum to 0 so
  sibling indented text is kept verbatim (`multiline_values`
  key12/key13), and a single-line fresh value strips its full indent.
  GNAT `Text_IO` transcoding (Latin-1 → UTF-8 under `-gnatW8`) is
  avoided in test byte-dumps by building them with indexed `String`
  assignment (raw bytes) and reading the expected files through
  `Stream_IO`; nothing in the comparison path goes through `Text_IO`.
- Entry-boundary rules that go beyond the EBNF text but match reference
  behavior (verified against upstream fixtures): a `{` line at column 0
  continues/starts a value (multi-line placeables); while brace depth is
  open, every line continues except a column-0 `#` comment; string
  literals with `\` escapes do not affect depth and never span lines.
  Lines starting with `[` or `*` at depth 0 never continue a value
  (variants belong to selects, parsed in M1b). Invalid patterns still
  produce entry-boundary mismatches versus the JSON fixtures unless the
  entry table is validated first, which `Validate_Resource` does; the
  entry suite validates before comparing, so all 39 fixtures are
  checked and none are skipped.
- Single-`#` comment attachment happens only when the following
  message/term parses successfully; otherwise the group stays standalone
  and the entry attempt becomes Junk (matches fixtures).
- Root-directory budget: the tracked root holds 11 files (required
  planning docs, descriptors, configs) against the 8-file soft budget.
  The overflow is structural — §29 mandates the files — so the reason is
  recorded here rather than worked around.

## M2a resolver

- Ownership: `Bundle` copies the resource at `Create` (source bytes plus
  the M1a entry table). No aliasing between the caller's parse buffers
  and the bundle, at the cost of a few hundred KiB per bundle; the
  fixed capacities are the documented contract, and over-capacity input
  fails closed with a status instead of truncating. Measured with
  GNAT 16: one bundle is ≈390 KiB (64 KiB source plus 128 entries of
  ≈2.5 KiB), so an eight-bundle `Fluent.Resource` chain is ≈3 MiB;
  declare chains at library level.
- Resolution is a straight port of the reference structure: patterns
  render into a caller sink, expressions evaluate to text/number/none,
  and referenced patterns are materialised into a scratch sink so a
  select or a function argument can consume them as a value. Each
  pattern render parses into a local tree, so a recursive frame holds
  one tree (≈17 KiB) rather than a tree array; the depth guard bounds
  the stack at ≈8 frames. This follows the M1b rule that a tree is
  never a long-lived object and keeps the public API free of a
  workspace parameter. Declare bundles at library level.
- Cycles are tracked per *pattern span* rather than per entry, because
  the value pattern and an attribute pattern of the same message are
  distinct patterns in the reference; an attribute that references its
  own message value is not a cycle.
- Fatal conditions mirror the reference `RangeError`: more than 100
  placeables or deeper than `Max_Depth` references abort the whole
  format and return `{???}` with exactly one error. Cycles are not
  fatal; they degrade the single reference to `{???}`.
- Terms open a fresh parameter scope per reference and do not restore
  the previous one, matching the reference `Scope.params` handling
  (verified by the upstream nesting cases).
- Number formatting pivoted in M2b. The M2a formatter scaled the whole
  value by a literal 10^3 and refused more than three fraction digits;
  M2b's split-first formatter is described in the next section. The
  en-US shape is unchanged: grouping, half-away-from-zero, trailing
  zeros trimmed, `-0` as `0` (`'Copy_Sign` is avoided because the Why3
  translation lacks it — a prover crash, not a proof failure).
- Parser divergence: `@fluent/bundle@0.19.1` ships its own small parser,
  which accepts a message attribute as a select selector; pinned
  `fluent-syntax` (ours) rejects that with E0018. We follow the syntax
  fixtures; the one affected upstream case is marked `rejected` in
  `tests/parity/MATRIX.md`.

## M2b number formatting

- The formatter splits the magnitude into an integer part and a
  fraction in [0, 1), rounds the fraction once at the requested scale
  (10^maxFractionDigits, up to 10^18), then emits integer digits with
  grouping/minimum padding and fraction digits with trailing-zero
  trimming. Splitting before scaling is what keeps the product inside
  64 bits at 18 digits; the M2a code scaled the whole value and was
  therefore limited to three.
- `Value` carries the option bag rather than the formatter taking a
  call-site record: a literal's precision, a caller's `Make_Number`
  options, and a `NUMBER()` call's named options all have to survive
  until the value is emitted, possibly through a term or a select.
  `Max_Fraction_Set` reproduces Intl's rule that an explicit maximum
  wins while an implicit one is `max(minimum, 3)`. `Options_Ok`
  reproduces the reference's late `RangeError`: an unusable option is a
  property of the value, reported when the value is formatted, and the
  raw no-grouping fallback is `String(value)`.
- Only the reference's `NUMBER_ALLOWED` names are read. `style`,
  `currency`, `currencyDisplay`, `unitDisplay`, and the
  significant-digit options are forwarded to `Intl` there but have no
  decimal counterpart here; they are ignored rather than refused, so a
  translation that passes one still formats its number. A date or
  datetime argument is an epoch-millisecond number in the Ada API.
- Precision model: the formatter rounds the binary double, while V8's
  `Intl.NumberFormat` rounds the shortest round-trip decimal. The
  parity cases agree (their values are exactly representable at the
  asserted precision). The difference is visible for a value whose
  shortest decimal departs from the binary expansion near the requested
  digit, e.g. `1.005` at two digits (`1.01` in Intl, `1.00` here) or
  `999999999999999.9` (`.9` in Intl, `.875` here). The invalid-option
  fallback uses the same formatter with no grouping and an 18-digit
  maximum, so it matches `String(value)` for the integer cases the
  reference tests and for exactly representable decimals, but not for
  every double whose shortest decimal is shorter than 18 digits. A
  shortest-decimal converter is a larger, proof-hostile algorithm; the
  limitation is recorded in SPECIFICATION/CHANGELOG rather than
  hidden.
- Proof: the float-to-integer conversions are isolated in
  `Truncate_To_Integer`, `Rounded_Scale`, and `Power_Of_Ten`, each with
  a bound postcondition, so `Format_Number` itself has no float/int VC
  that must re-derive 10^18 arithmetic. `Format_Number` proves with 57
  checks at the calibrated budget; the three helpers add 13, 18, and 20.
  Calibration (0.3.0, NUMBER surface included): 2107 checks, 0 unproved
  at the unchanged M2a budget (`--steps=100000 --timeout=120
  --no-loop-unrolling`, 6 GiB cap), peak prover-tree RSS 1.24 GiB,
  hardest successful check 21 005 steps.

- Packaging: `gnatprove` is declared in the root manifest so
  `alr exec -- gnatprove` resolves in CI. It is a development tool, not
  a runtime need; before 1.0 it moves to a prove-only manifest so
  consumers do not install it. `aunit` is already confined to the test
  crate.

## Test harness

- Suites live in a separate Alire crate (`tests/alire.toml`) pinned to
  the parent with `[[pins]] fluent_ftl_speaker = { path = ".." }`. That
  is the only way to keep AUnit (GPL-3.0-or-later WITH GCC-exception-3.1)
  out of the published crate's dependency graph: `alr -n show --solve`
  at the root must stay free of `aunit`. The test crate declares
  `project-files = ["tests.gpr"]` so `alr --chdir=tests build` builds the
  library as a dependency and the suite against it.
- Three AUnit cases, split by the layer they check: `units` (former M0
  driver), `entries` (former M1a driver, now parsing + validating all 39
  fixtures), `patterns` (former M1b differential, now in-process). The
  runner uses `Test_Runner_With_Status` and maps `Failure` to a non-zero
  exit status; AUnit's default runner exits 0 on failed assertions, which
  would make a red suite look green in CI.
- Expected pattern dumps are committed as bytes under
  `tests/expected/<fixture>.dump`, generated from the upstream JSON by
  `tests/dump_expected.py --out-dir`. Files rather than generated Ada
  constants because the dumps contain raw UTF-8 and control bytes;
  literals would either transcode or need per-byte encoding. The
  generator keeps its old stdout mode for ad-hoc diffs.
- Fixture expectations are still generated Ada (`fixture_expectations.*`)
  because they are pure identifiers and kinds; the deferral mechanism is
  gone now that validation makes every fixture's entry boundary exact.

## CI shape (§29)

- `pre-commit`: codespell + secret scan (Betterleaks `AikidoSec/betterleaks
  @ v1.1.1`, replacing Gitleaks per §8) + whitespace/yaml hooks. The gate
  runs in CI on every push; it cannot run in this dev environment
  (sandboxed git cannot fetch hook repos), so CI is the enforcement point.
- GitHub Actions `ci`: `pre-commit` gate, `build` (Alire), `prove`
  (Silver level 2, checks-as-errors), `test` (AUnit suite via the
  test-only crate),
  `sast` (OpenGrep via `platform-sec/opengrep-action`). No schedules
  (shared-runner capacity); push + PR only. M0 CI never passed
  (wrong `setup-alire` tag, wrong OpenGrep action, missing Alire env in
  `test`/`prove` jobs); fixed in M1a with verified action tags. M1a
  post-merge: exact toolchain pins in `alire.toml` (`gnat_native`,
  `gprbuild`, `gnatprove`, `vss_text`) after the solver preferred
  system gprbuild 2024.1 over the selected 26.0.1, leaving runners
  without an Ada compiler; `Verify pinned toolchain` fail-fast step in
  `build`/`prove`/`test`; duplicate push+PR runs cancelled via
  `concurrency.cancel-in-progress`.
- Skip reasons: Trivy — no container image or deployed service surface;
  Nyx — no runtime to probe (an FTL parser handles untrusted input but
  there is no running service; OpenGrep + Silver + fixtures are the
  verification surface; revisit if a service appears); Plumbline — no
  LLM/agent code; reliability job not applicable. Revisit when surfaces
  appear.

## Public API policy

Public API changes require a `SPECIFICATION.md` delta + `CHANGELOG.md`
entry (see CHANGELOG 0.1.0).
