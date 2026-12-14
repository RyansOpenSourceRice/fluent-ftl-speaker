# fluent-ftl-speaker

[![License](https://img.shields.io/badge/license-Apache--2.0-blue?style=flat-square)](LICENSE)
[![SPARK](https://img.shields.io/badge/SPARK-Silver-blueviolet?style=flat-square)](prove_fluent.gpr)
[![Ada](https://img.shields.io/badge/Ada-2022-green?style=flat-square)](fluent_ftl_speaker.gpr)
[![Status](https://img.shields.io/badge/status-pre--1.0-orange?style=flat-square)](ROADMAP.md)
[![CI](https://img.shields.io/badge/CI-build%20%7C%20prove%20%7C%20test%20%7C%20sast-orange?style=flat-square)](.github/workflows/ci.yml)

Project Fluent (FTL) translation library in Ada — pure Ada, SPARK Silver,
no host internationalization libraries.

> **Status: pre-1.0, not production ready.** The FTL parser, pattern
> AST, and the resolver core are complete: message formatting with
> variables, references, attributes, terms, selects, isolation, runtime
> functions, and the `NUMBER` option surface (fraction digits, integer
> padding, grouping) matches `@fluent/bundle@0.19.1` for 174 of its 245
> cases, with 17 JavaScript-host assertions recorded as Ada-equivalent
> (`tests/parity/MATRIX.md`). `DATETIME` is the next increment; locale
> services cover English only, and `Fluent.Resource` is still an
> exact-match placeholder. The crate is not on the Alire index yet, so
> treat the public API as unstable until 1.0.

## Install

Requires Alire with GNAT 16. The crate is not published to the Alire
index yet, so use a path dependency to a checkout:

```toml
[[depends-on]]
fluent_ftl_speaker = { path = "../fluent-ftl-speaker" }
```

Then build with `alr -n build`. The only runtime dependency is
`vss_text` (Unicode strings at the boundary; see `Fluent.Unicode`).

## Smallest useful example

```ada
with Ada.Text_IO;
with Fluent.Syntax;

procedure Parse is
   Source  : constant String := "hello = Hello, world!" & ASCII.LF;
   Entries : Fluent.Syntax.Entry_Array (1 .. 16);
   Count   : Natural;
   Junks   : Natural;
begin
   Fluent.Syntax.Parse_Resource (Source, Entries, Count, Junks);
   Ada.Text_IO.Put_Line ("entries:" & Count'Image);  -- entries: 1
end Parse;
```

Malformed input never raises: it becomes `Junk` entries and parsing
resumes at the next entry. See `examples/` for runnable programs
(`hello`, `parse`, `fallback`).

## API surface

- `Fluent.Syntax` — entry AST (`Message`, `Term`, `Comment`,
  `Group_Comment`, `Resource_Comment`, `Junk`), identifiers, attributes,
  source spans, and `Parse_Resource`. Patterns keep source spans in the
  entry nodes; `Fluent.Pattern` parses them on demand. Complete for the
  M1 scope.
- `Fluent.Pattern` — pattern AST and recursive-descent parser
  (`Parse_Pattern`, `Validate_Resource`): text elements, placeables,
  literals, variable/message/term references, function calls, and select
  expressions with variants; invalid patterns turn their entry into
  `Junk`. Complete for the M1 scope.
- `Fluent.Bundle` — single-locale bundle and resolver (`Create`,
  `Format`, `Format_Attribute`, `Has_Message`, `Add_Function`,
  `Set_Isolating`, `Set_Transform`): literals, variables, message/term
  references, attributes, selects, isolation, and runtime functions
  into a caller buffer with bounded, non-raising errors. `NUMBER`
  options and `DATETIME` land in M2b/M2c.
- `Fluent.Resource` — M0 placeholder: multi-bundle fallback chain
  (`Best_Match`, exact tag equality only). Locale negotiation semantics
  land in M3.
- `Fluent.Locale` — BCP-47 tags and plural categories (English-only
  fallback until the CLDR tables land in M3).
- `Fluent.Unicode` — VSS `Virtual_String` conversions
  (`SPARK_Mode => Off` by design; everything else is Silver).
- `Fluent.Errors` — error kinds as values, never raised.

## Reference

- `SPECIFICATION.md` — behavior contracts, public API, milestones.
- `DESIGN.md` — design decisions, trade-offs, CI skip reasons.
- `ROADMAP.md` — what is planned and what is explicitly not built.
- `MAINTAINERS.md`, `SECURITY.md`, `CONTRIBUTING.md` — ownership,
  disclosure policy, workflow.
- `THIRD_PARTY_NOTICES.md` — open-source license attributions
  (VSS, GNAT runtime, upstream test fixtures).

## Build, prove, test

```sh
alr -n build
./scripts/prove.sh        # bounded Silver run (ulimit, steps, timeout)
alr -n --chdir=tests build && ./bin/test_all
```

The AUnit suite lives in a test-only Alire crate (`tests/alire.toml`);
AUnit never becomes a dependency of the library. Pattern dumps under
`tests/expected/` and the fixture expectation table are generated from
the upstream fixtures:

```sh
python3 tests/generate_expectations.py tests/fixtures/upstream tests/src
python3 tests/dump_expected.py tests/fixtures/upstream --out-dir tests/expected
```

## Notice

This project is independently developed and is not affiliated with, endorsed by, or sponsored by AdaCore, Fluent/Mozilla, or the W3C. Ada and SPARK are trademarks of their respective owners, used descriptively to indicate the implementation language only.

## License

License: Apache-2.0.
