# ROADMAP — fluent-ftl-speaker

## Done

- **M0 (0.1.0)** — SPARK Silver contracts for all units, VSS boundary,
  repo floor, CI shape, M0 executable tests, hello example.
- **M1a** — entry-level parser (`Fluent.Syntax` + `Parse_Resource`):
  message/term/comment/blank/junk lines, identifiers, attributes, source
  spans, brace-depth-aware raw value spans. Fixture driver asserts
  entry-kind + identifier sequences for 21 all-valid fixtures; 18
  pattern-semantic fixtures deferred with reasons (their entry validity
  needs pattern validation; covered end-to-end by the M1b differential).
- **M1b** — pattern parsing (text elements, placeables, expressions,
  select/variant structure) with full structural AST-vs-JSON fixture
  comparison (39/39 byte-identical); invalid patterns become Junk with
  entry-level recovery; discontinued variant-list syntax explicitly
  rejected; zero build warnings; Silver proof green.

## Planned

- **M2a (done)** — resolver core: literals, variables, message/term
  references, attributes, term parameter scopes, selects and plural
  categories, isolation, runtime functions, transforms, bounded
  expansion and cycle detection. Parity is tracked case-by-case in
  `tests/parity/MATRIX.md`: 170 of 244 upstream cases green; 34 need
  DATETIME, 14 need the `NUMBER` option surface, 12 are locale-bound,
  13 are Ada-equivalent host assertions, 1 is a documented parser
  divergence.
- **M2b** — `NUMBER` option surface (`useGrouping`,
  min/max fraction and significant digits, unit/currency displays) and
  the `functions_builtin` cases.
- **M2c** — `DATETIME` with Temporal-shaped values and vendored IANA
  zone rules; `temporal_test` and the date cases of the argument,
  isolation, and runtime-function suites.
- **M3** — CLDR plural subset per locale behind
  `Fluent.Locale.Plural_Of`, validated against `Intl.*` goldens;
  langneg/prefix locale fallback (`fr-CA → fr → en-US`, lookup,
  filtering, matching with vendored likely-subtags); resource loading.

## Explicitly not being built

- ICU4C or any host internationalization FFI (pure-Ada requirement).
- `localize` extraction tooling and WebAssembly interface-type bindings (revisit after M3).
- Container image, hosted service, or runtime to probe (Nyx stays
  skipped with reason; Trivy stays skipped with reason).
- SDK or cross-language bindings (unapproved; see `MAINTAINERS.md`).
- End-user application or UI around the library.

This file is updated as part of the change that shifts direction.
