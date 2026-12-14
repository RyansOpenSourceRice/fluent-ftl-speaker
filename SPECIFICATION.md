# SPECIFICATION — fluent-ftl-speaker

## 0. Scope

Ada 2022 library implementing Project Fluent: FTL resource syntax, message
resolution with locale fallback, and ECMA-402-shaped locale services in pure
Ada (no ICU4C/host FFI). SPARK Silver throughout except `Fluent.Unicode`.

Upstream conformance: `https://github.com/projectfluent/fluent`
(`spec/fluent.ebnf`, `test/fixtures/*.ftl` + `*.json`).

## 1. Public API (M0–M2b contracts)

- `Fluent` — version constants (`Version_Major/Minor/Patch` = 0.3.0).
- `Fluent.Errors` — `Error_Kind` (`None`, `Unknown_Message`,
  `Unknown_Attribute`, `Unknown_Term`, `Unknown_Function`,
  `Unknown_Variable`, `Missing_Value`, `Unsupported_Type`,
  `Invalid_Option`, `Cyclic_Reference`, `Too_Large`, `Parse_Error`,
  `Unsupported_Construct`); kinds mirror the reference error classes
  (reference, type, range). `Format_Error` (Kind/Line/Column),
  `Max_Errors = 32`, `Error_List`; `Error_State` is the bounded sink
  (`Clear`, `Report`, `Has_Errors`), and `Report` drops overflow beyond
  32 diagnostics.
- `Fluent.Syntax` — `Max_Identifier_Length = 128`,
  `Max_Attributes_Per_Entry = 16`, `Max_Entries = 512`,
  `Max_Source_Length = 1_000_000`; `Entry_Kind`
  (Message/Term/Comment/Group_Comment/Resource_Comment/Blank/Junk);
  `Entry_Node` discriminated record with `Source_Span` and, for
  messages/terms, identifier text, raw pattern `Text_Span`
  (`First`/`Last` source indices, `0` = absent), an optional attached
  `#`-comment span, and up to 16 attributes (identifier plus value
  span); `Message_Kind`/`Comment_Kind` subtypes;
  `Count_Entries(Source) return Natural`
  (Pre `Source'Length <= 1_000_000`, Post `Result <= Max_Entries`);
  `Has_Cr_At_End_Of_Line(Source, Pos) return Boolean`;
  `Parse_Resource(Source, Entries, Count, Junk_Count)`
  (Pre source length bound, `Source'First = 1`, non-empty caller-sized
  `Entries`; Post `Count <= Entries'Length`, `Junk_Count <= Count`).
  Identifiers over 128 characters, a missing `=`, a missing value
  (terms always require one; messages require a value or at least one
  valid attribute), or an invalid attribute turns the entry into Junk.
  A single-`#` comment group directly preceding a successfully parsed
  message/term attaches to its `Attached_Comment` span. Patterns are
  raw spans in M1a: a value starts on the `=` line or on following
  lines; indented continuation lines join unless they start an
  attribute, start with `.`, `[`, or `*`, or are blank; a `{` line at
  column 0 joins the span; while brace depth is open every line joins
  except a column-0 `#` comment; string literals (with `\` escapes) do
  not affect depth and never span lines. Callers size `Entries` for the
  input; parsing stops when full.
- `Fluent.Locale` — `Max_Locale_Tag_Length = 32`; `Locale_Tag`;
  `Make_Tag(Text)` (Pre `Text'Length <= 32` and `Text'First` bounded);
  `Plural_Category` (Zero/One/Two/Few/Many/Other); `Plural_Of(Tag, N)`
  (English-only `One` iff `N = ±1` else `Other`); `Plural_Of_Number`
  (same rule for a real value: `1.0` is One, `1.5` is Other);
  `Tags_Equal`. `Number_Options` (grouping, minimum integer digits,
  minimum/maximum fraction digits; fraction fields 0 .. 18,
  `Max_Fraction_Digits = 18`, `Max_Integer_Digits = 21`) and
  `Format_Number(Tag, Value, Options, Into, Length, Ok)`: en-US shape
  (grouping every three digits, half-away-from-zero rounding, trailing
  zeros trimmed to the minimum, `-0` formats as `0`,
  `NaN`/`Infinity` refused). The formatter writes up to 18 fraction
  digits and magnitudes up to 10^18; beyond that `Ok` is False. It
  rounds the binary double, while `Intl.NumberFormat` rounds the
  value's shortest decimal representation: the parity cases agree, but
  a value whose shortest decimal differs from its binary expansion
  near the requested digit (for example `1.005` at two digits, or
  `999999999999999.9`) can differ. That is a documented precision
  limit, not a silent truncation.
- `Fluent.Bundle` (M2b) — fixed capacities (`Max_Source = 65_536`,
  `Max_Entries = 128`, `Max_Arguments = 32`, `Max_Argument_Text = 4_096`,
  `Max_Output = 4_096`, `Max_Depth = 8`, `Max_Functions = 8`,
  `Max_Call_Arguments = 4`). `Value` is a flat record: `Kind`, a
  bounded `Text`/`Len` image, `Number`, and the number options
  (`Min_Fraction`, `Max_Fraction`/`Max_Fraction_Set`, `Use_Grouping`,
  `Min_Integer`, `Options_Ok`). A literal's `Min_Fraction` is its
  precision; `Max_Fraction_Set` distinguishes an explicit maximum from
  the `Intl` default `max(minimum, 3)`. Text values render
  `Text (1 .. Len)`; none values (the reference resolver's "no correct
  value") render the same field inside braces as the fallback, e.g.
  `{$name}`. The flat form is deliberate: a variant cannot be
  reassigned through an `out` parameter in SPARK, and one shared text
  buffer is a smaller worst case than two.
  `Argument` / `Argument_Array` are the caller's `$name` bindings. `Bundle` owns a copy of the source and the entry table
  (`Source`, `Source_Len`, `Entries`, `Count`), the locale tag, the
  function registry, the isolation switch, and an optional text
  transform. `Create(Tag, Source, Entries, Count, Into, Status)` copies
  the resource (`Ok`, `Source_Too_Long`, `Too_Many_Entries`; no
  truncation). `Format` / `Format_Attribute` render into a caller
  buffer and append diagnostics to an `Error_State`
  (Pre `Into'First = 1`, `Args'Length <= Max_Arguments`;
  Post `Length <= Into'Length`). `Has_Message` /
  `Has_Attribute`; `Add_Function` (bounded registry, later
  registration with the same name replaces, `Ok` False for a null
  handler or a name over 128 characters). A handler is a procedure
  `(Args : Call; Result : out Value)`: it writes the value it is
  handed, which keeps the resolver's result free of a function-type
  feasibility obligation SPARK cannot discharge for a record result
  with an array component. `Set_Isolating`;
  `Set_Transform`. `Fluent.Resource` remains the exact-match fallback
  chain over bundles.
- `Fluent.Resource` — `Max_Bundles = 8`; `Fallback_Chain`;
  `Empty_Chain`; `Best_Match(Chain, Tag)` (Post `Result <= Chain.Count`;
  exact tag match else first bundle else `0`).
- `Fluent.Unicode` (SPARK_Mode Off) — `To_Virtual(String)` /
  `From_Virtual(Virtual_String)` via `VSS.Strings.Conversions`.
- `Fluent.Pattern` (M1b) — `Max_Elements = 64`,
  `Max_Expressions = 128`, `Max_Variants = 32`, `Max_Arguments = 32`,
  `Max_Pooled_Text = 4_096`, `Max_Parse_Depth = 8`; `Pattern_Tree`
  (element/expression/variant/argument nodes plus a text pool and
  contiguous index-ref pools); `Parse_Pattern(Source, Span, Tree,
  Valid)` (Pre `Source'Length <= Max_Source_Length`, span present and
  in range); `Validate_Resource(Source, Entries, Count)` re-parses
  every message/term value and attribute value, converting entries
  with invalid patterns to `Junk` (Post `Count` unchanged in length —
  entries are rewritten in place, never added or removed; Pre also
  requires `Entries'Length < Natural'Last`, the environmental bound
  behind the in-place tail shift).

## 2. Behavior

- Lenient entries: malformed entries become `Junk` nodes; parsing resumes at
  the next column-0 line (mirrors `fluent-rs` `fluent-syntax` posture).
- Pattern validation (M1b, matches `fluent.js` `parser.ts` semantics
  verified input-by-input against the reference): string literals keep
  escapes raw (no decode); function names are uppercase-led; term
  attributes are invalid in placeables (selector-only); plain message
  references are invalid as selectors; term selectors are valid only
  with an attribute (`.attr`/`.attr(...)`, arguments allowed); trailing commas
  are accepted in calls; named arguments cannot duplicate or follow a
  positional; line breaks are allowed before `(` and before `:` in
  named args; a lone CR is content, not a line break (LF or CRLF only).
- Pattern dedent (M1b, matches reference `getPattern`/`dedent`): the
  per-value common indent is the minimum over the value's own
  non-blank lines — including a fresh-start first line and
  placeable-start lines, excluding a mid-line start — computed by
  pre-scan (lines nested inside placeables do not vote; a line-start
  `[`, `*` or `}` at depth zero ends the value); every fresh line
  sheds up to that many spaces while parsing. Trailing whitespace
  (breaks, spaces, tabs) is stripped at value end. A stray `}` at
  pattern top level is invalid; blank-line whitespace is dropped.
- Resolution never raises (M2a, reference semantics): expressions
  evaluate to text, a number, or `None`; `None` renders `{fallback}`
  (`{$var}`, `{id}`, `{id.attr}`, `{-term}`, `{FUNC()}`, `{???}` for a
  lost selector). Unknown message/term/attribute/function/variable
  report their reference kind; a message with no value reports
  `Missing_Value`; unsupported function arguments or builtin types
  report `Unsupported_Type`; no default variant reports
  `Invalid_Option` and yields `{???}`; cycles report
  `Cyclic_Reference` (tracked per pattern span, so an attribute that
  references its own message value is not a cycle); expansion beyond
  100 placeables or `Max_Depth` references reports `Too_Large` and
  collapses the whole result to `{???}` (the reference's fatal
  `RangeError`). Errors accumulate in the caller's sink and are never
  cleared by the formatter.
- Isolation (M2a): with `Set_Isolating (True)` (the default), every
  placeable is wrapped in FSI/PDI when its pattern has more than one
  element, including nested referenced patterns; a single-placeable
  pattern is not isolated.
- Terms (M2a): every term reference opens a fresh parameter scope.
  Named arguments of the call bind `$name` inside the term; positional
  arguments are evaluated and discarded; unbound `$name` inside a term
  is `None` without an error; the previous term scope is not restored
  after the reference (reference behaviour).
- Selects (M2a): a text selector matches identifier keys by equality;
  a number selector matches numeric keys by value and identifier keys
  by the locale's plural category; otherwise the `*` variant wins;
  with no `*`, `Invalid_Option` and `{???}`.
- Number formatting (M2b): number literals keep their literal
  precision as minimum fraction digits, and the default maximum is
  three (raised to the minimum when it is larger); variables use the
  caller's precision and the same default. `NUMBER()` merges
  `minimumFractionDigits`, `maximumFractionDigits`,
  `minimumIntegerDigits`, and `useGrouping` over the argument's
  options; an unusable value reports `Invalid_Option` and the number
  renders raw (no grouping, no padding), the reference's
  `String(value)` fallback. The en-US shape is grouping,
  half-away-from-zero rounding, and trailing-zero trimming.
- Parser scope (M2a): selection is judged by the pinned
  `fluent-syntax` fixtures. The upstream bundle's own parser is laxer
  (it accepts a message attribute as a selector, E0018 in
  `fluent-syntax`); that single upstream case is recorded as a
  documented divergence in `tests/parity/MATRIX.md`, and the entry is
  Junk here.
- Fallback M0: exact BCP-47 equality; M3 adds prefix fallback
  (`fr-CA → fr → en-US`) and resource loading.

## 3. Milestones

- M0: this file + contracts + Silver proof (37 checks) + repo floor.
- M1a: entry-level parser; entry/attribute/comment structure against the
  upstream fixtures (entry-kind + identifier sequences). The suite now
  validates patterns before comparing, so all 39 fixtures are checked
  rather than the 21 that need no validation.
- M1b (done): full EBNF patterns; entry/pattern/placeable coverage with full
  structural AST-vs-JSON comparison (39/39 upstream fixtures byte-identical);
  invalid patterns become Junk; discontinued variant-list syntax
  explicitly rejected.
- M2a (done): resolver core — literals, variables, message/term
  references, attributes, terms with parameter scopes, selects and
  plural-category matching, isolation, runtime functions, transforms,
  bounded expansion and cycles.
- M2b (done): `NUMBER` option surface — minimum/maximum fraction
  digits, minimum integer digits, grouping, the raw fallback for an
  invalid option, and the decimal formatter's 18-digit surface. The
  matrix now inventories 245 upstream cases (the previous count missed
  one single-quoted test name): 174 green, 41 DATETIME, 2
  locale-bound, 10 resource-loading, 17 Ada-equivalent, 1 documented
  divergence.
- M2c: `DATETIME`, Temporal-shaped values, vendored zone rules.
- M3: CLDR plural subset + `langneg`/`fallback` parity vs `Intl.*` goldens.

## 4. Non-goals (M1a)

Full pattern parsing and validation, resolver evaluation, number/date
formatting, `localize` tooling, WebAssembly interface-type bindings.
