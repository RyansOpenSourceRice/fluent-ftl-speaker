# Resolver parity matrix

Traceability for the resolver against `@fluent/bundle@0.19.1`
(commit `88582193c29a689241a4f7b2ca7086c802840264`). One row per
upstream `test(...)` case; the pinned oracle is the upstream
assertion, not output regenerated from this machine.

Suites run with `en-US`. Cases that only exercise a JavaScript-host
shape (prototype lookup, object identity, throwing APIs,
user-defined value classes) are marked `equiv`: the Ada suite asserts
the equivalent observable behaviour, and the note says what changed.

Regenerate the upstream inventory with:

```sh
git clone https://github.com/projectfluent/fluent.js fluent.js
git -C fluent.js checkout 88582193c29a689241a4f7b2ca7086c802840264
grep -hoE "test\(['\"][^'\"]*['\"]" \
  fluent.js/fluent-bundle/test/*_test.js \
  | sed -E "s/^test\(['\"]//; s/['\"]$//"
```

Both quote styles matter: the original inventory command only matched
double-quoted names and missed `functions_builtin_test.js`'s
`test('FluentNumber argument, style="currency", currency="USD"', ...)`,
so that suite has **15** cases, not 14.

Legend: `green` ported and passing; `M2b` NUMBER option surface
(closed in 0.3.0 — no open rows remain); `M2c` DATETIME/Temporal;
`M3b` locale negotiation and locale-bound caches; `M3c` resource
loading (`addResource` semantics); `equiv` Ada-equivalent assertion;
`rejected` documented divergence.

## Summary

| Suite | Cases | green | M2b | M2c | M3b | M3c | equiv | rejected |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `arguments_test.js` | 20 | 10 | . | 2 | . | . | 8 | . |
| `attributes_test.js` | 16 | 16 | . | . | . | . | . | . |
| `bomb_test.js` | 2 | 2 | . | . | . | . | . | . |
| `constructor_test.js` | 2 | . | . | . | 2 | . | . | . |
| `context_test.js` | 10 | . | . | . | . | 10 | . | . |
| `errors_test.js` | 2 | 1 | . | . | . | . | 1 | . |
| `functions_builtin_test.js` | 15 | 4 | . | 7 | . | . | 4 | . |
| `functions_runtime_test.js` | 6 | 3 | . | 3 | . | . | . | . |
| `functions_test.js` | 6 | 6 | . | . | . | . | . | . |
| `isolating_test.js` | 6 | 5 | . | 1 | . | . | . | . |
| `literals_test.js` | 5 | 5 | . | . | . | . | . | . |
| `macros_test.js` | 44 | 44 | . | . | . | . | . | . |
| `memoizer_test.js` | 4 | . | . | . | . | . | 4 | . |
| `object_prototype_test.js` | 21 | 21 | . | . | . | . | . | . |
| `parser_reference_test.js` | 0 | . | . | . | . | . | . | . |
| `parser_structure_test.js` | 0 | . | . | . | . | . | . | . |
| `patterns_test.js` | 15 | 15 | . | . | . | . | . | . |
| `primitives_test.js` | 14 | 13 | . | . | . | . | . | 1 |
| `select_expressions_test.js` | 9 | 9 | . | . | . | . | . | . |
| `temporal_test.js` | 28 | . | . | 28 | . | . | . | . |
| `transform_test.js` | 4 | 4 | . | . | . | . | . | . |
| `values_format_test.js` | 6 | 6 | . | . | . | . | . | . |
| `values_ref_test.js` | 10 | 10 | . | . | . | . | . | . |
| **total** | **245** | 174 | 0 | 41 | 2 | 10 | 17 | 1 |

Two additional upstream cases are `test.skip` (function arity and
attribute arguments) and are not counted; both are recorded below
as `skip`.

## arguments_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | can be used in the message value | `green` |  |
| 2 | can be used in the message value which is referenced | `green` |  |
| 3 | can be used in an attribute | `green` |  |
| 4 | can be used in a variant | `green` |  |
| 5 | can be used as a selector | `green` |  |
| 6 | can be a positional argument | `green` |  |
| 7 | falls back to argument's name if it's missing | `green` |  |
| 8 | cannot be arrays | `equiv` | arrays are not representable in the Ada value type |
| 9 | cannot be a dict-like object | `equiv` | dict-like objects are not representable |
| 10 | cannot be a boolean | `equiv` | booleans are not representable |
| 11 | cannot be undefined | `equiv` | undefined maps to a missing variable (asserted) |
| 12 | cannot be null | `equiv` | null maps to a missing variable (asserted) |
| 13 | cannot be a function | `equiv` | function values are not representable |
| 14 | can be a string | `green` |  |
| 15 | can be a number | `green` |  |
| 16 | can be a FluentNumber | `green` |  |
| 17 | can be a date | `M2c` | needs the Temporal/DATETIME value type |
| 18 | can be a FluentDateTime | `M2c` | needs the Temporal/DATETIME value type |
| 19 | interpolation | `equiv` | user-defined value types are not part of the pure-Ada surface |
| 20 | nested interpolation | `equiv` | user-defined value types are not part of the pure-Ada surface |

## attributes_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | falls back to id.attr for entities with string values and no attributes | `green` |  |
| 2 | falls back to id.attr for entities with string values and other attributes | `green` |  |
| 3 | falls back to id.attr for entities with pattern values and no attributes | `green` |  |
| 4 | falls back to id.attr for entities with pattern values and other attributes | `green` |  |
| 5 | can be referenced for entities with string values | `green` |  |
| 6 | can be formatted directly for entities with string values | `green` |  |
| 7 | can be referenced for entities with pattern values | `green` |  |
| 8 | can be formatted directly for entities with pattern values | `green` |  |
| 9 | can be referenced for entities with string values | `green` |  |
| 10 | can be formatted directly for entities with string values | `green` |  |
| 11 | can be referenced for entities with simple pattern values | `green` |  |
| 12 | can be formatted directly for entities with simple pattern values | `green` |  |
| 13 | works with self-references | `green` |  |
| 14 | can be formatted directly when it uses a self-reference | `green` |  |
| 15 | can be referenced | `green` |  |
| 16 | can be formatted directly | `green` |  |

## bomb_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | does not expand all placeables | `green` |  |
| 2 | throws when errors are undefined | `green` |  |

## constructor_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | accepts a single locale string | `M3b` |  |
| 2 | accepts an array of locales | `M3b` |  |

## context_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | adds messages | `M3c` |  |
| 2 | preserves existing messages when new are added | `M3c` |  |
| 3 | messages and terms can share the same name | `M3c` |  |
| 4 | addResource allowOverrides is false | `M3c` |  |
| 5 | addResource allowOverrides is true | `M3c` |  |
| 6 | returns true only for public messages | `M3c` |  |
| 7 | returns false for terms and missing messages | `M3c` |  |
| 8 | returns false for broken messages | `M3c` |  |
| 9 | returns public messages | `M3c` |  |
| 10 | returns undefined for terms and missing messages | `M3c` |  |

## errors_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | Reporting into an array | `green` |  |
| 2 | First error is thrown | `equiv` | errors are values; there is no throwing API to assert |

## functions_builtin_test.js

The NUMBER suite is M2b; the DATETIME suite that follows it in the same
file is M2c. Dates are epoch-millisecond numbers in the Ada API, so the
Date/FluentDateTime cases assert the same formatted number through a
number argument.

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | NUMBER: missing argument | `green` | the variable's ReferenceError is the only error; the none image is `NUMBER($arg)` |
| 2 | NUMBER: number argument | `green` | grouping, `minimumFractionDigits`, and the raw fallback for an invalid option value |
| 3 | NUMBER: FluentNumber argument, minimumFractionDigits=3 | `green` | caller precision; a call option replaces only the option it names |
| 4 | NUMBER: FluentNumber argument, style="currency", currency="USD" | `equiv` | caller-side currency style is host text; `currency` is not in the reference's NUMBER-allowed list, so the builtin ignores it too |
| 5 | NUMBER: FluentDateTime argument | `equiv` | a Date/FluentDateTime is an epoch-millisecond number in the Ada API |
| 6 | NUMBER: string argument | `green` | TypeError → `{NUMBER()}`, one `Unsupported_Type` |
| 7 | NUMBER: date argument | `equiv` | epoch-millisecond number |
| 8 | NUMBER: invalid argument | `equiv` | Ada's `Value` has no unsupported variable kind; the reference's object path is the missing-variable path here |
| 9 | DATETIME: missing argument | `M2c` |  |
| 10 | DATETIME: Date argument | `M2c` |  |
| 11 | DATETIME: FluentDateTime argument | `M2c` |  |
| 12 | DATETIME: FluentNumber argument, minimumFractionDigits=3 | `M2c` |  |
| 13 | DATETIME: number argument | `M2c` |  |
| 14 | DATETIME: string argument | `M2c` |  |
| 15 | DATETIME: invalid argument | `M2c` |  |

## functions_runtime_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | works for strings | `green` |  |
| 2 | works for selectors | `green` |  |
| 3 | works for numbers | `green` |  |
| 4 | works with difference in hours | `M2c` | needs DATETIME formatting |
| 5 | works with difference in days | `M2c` | needs DATETIME formatting |
| 6 | works with difference in years | `M2c` | needs DATETIME formatting |

## functions_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | falls back to the name of the function | `green` |  |
| 2 | accepts strings | `green` |  |
| 3 | accepts numbers | `green` |  |
| 4 | accepts entities | `green` |  |
| 5 | accepts variables | `green` |  |
| 6 | accepts function calls | `green` |  |
| - | falls back when arguments don't match the arity | `skip` | upstream `test.skip` |
| - | accepts attributes | `skip` | upstream `test.skip` |

## isolating_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | isolates interpolated message references | `green` |  |
| 2 | isolates interpolated string-typed variables | `green` |  |
| 3 | isolates interpolated number-typed variables | `green` |  |
| 4 | isolates interpolated date-typed variables | `M2c` | needs the Temporal/DATETIME value type |
| 5 | isolates complex interpolations | `green` |  |
| 6 | skips isolation if the only element is a placeable | `green` |  |

## literals_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | a matching string literal selector | `green` |  |
| 2 | a non-matching string literal selector | `green` |  |
| 3 | a matching number literal selector | `green` |  |
| 4 | a non-matching number literal selector | `green` |  |
| 5 | a number literal selector matching a plural category | `green` |  |

## macros_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | terms can be referenced without parens | `green` |  |
| 2 | terms can be parameterized | `green` |  |
| 3 | Not parameterized, no externals | `green` |  |
| 4 | Not parameterized but with externals | `green` |  |
| 5 | No arguments, no externals | `green` |  |
| 6 | No arguments, but with externals | `green` |  |
| 7 | With expected args, no externals | `green` |  |
| 8 | With expected args, and with externals | `green` |  |
| 9 | With other args, no externals | `green` |  |
| 10 | With other args, and with externals | `green` |  |
| 11 | No parameterization, no externals | `green` |  |
| 12 | No parameterization, but with externals | `green` |  |
| 13 | No arguments, no externals | `green` |  |
| 14 | No arguments, but with externals | `green` |  |
| 15 | With arguments, no externals | `green` |  |
| 16 | With arguments and with externals | `green` |  |
| 17 | No parameterization, no parameterization, no externals | `green` |  |
| 18 | No parameterization, no parameterization, with externals | `green` |  |
| 19 | No parameterization, no arguments, no externals | `green` |  |
| 20 | No parameterization, no arguments, with externals | `green` |  |
| 21 | No parameterization, with arguments, no externals | `green` |  |
| 22 | No parameterization, with arguments, with externals | `green` |  |
| 23 | No arguments, no parameterization, no externals | `green` |  |
| 24 | No arguments, no parameterization, with externals | `green` |  |
| 25 | No arguments, no arguments, no externals | `green` |  |
| 26 | No arguments, no arguments, with externals | `green` |  |
| 27 | No arguments, with arguments, no externals | `green` |  |
| 28 | No arguments, with arguments, with externals | `green` |  |
| 29 | With arguments, no parameterization, no externals | `green` |  |
| 30 | With arguments, no parameterization, with externals | `green` |  |
| 31 | With arguments, no arguments, no externals | `green` |  |
| 32 | With arguments, no arguments, with externals | `green` |  |
| 33 | With arguments, with arguments, no externals | `green` |  |
| 34 | With arguments, with arguments, with externals | `green` |  |
| 35 | With unexpected arguments, with arguments, no externals | `green` |  |
| 36 | With unexpected arguments, with arguments, with externals | `green` |  |
| 37 | Not parameterized, no externals | `green` |  |
| 38 | Not parameterized but with externals | `green` |  |
| 39 | No arguments, no externals | `green` |  |
| 40 | No arguments, but with externals | `green` |  |
| 41 | With expected args, no externals | `green` |  |
| 42 | With expected args, and with externals | `green` |  |
| 43 | With other args, no externals | `green` |  |
| 44 | With other args, and with externals | `green` |  |

## memoizer_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | returns same instance for same locale | `equiv` |  |
| 2 | returns different instance for different locale | `equiv` |  |
| 3 | works with array of locales | `equiv` |  |
| 4 | works with string and array of locales | `equiv` |  |

## object_prototype_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | empty args literal | `green` |  |
| 2 | empty args with null prototype | `green` |  |
| 3 | own property | `green` |  |
| 4 | empty args literal | `green` |  |
| 5 | empty args with null prototype | `green` |  |
| 6 | own property | `green` |  |
| 7 | empty args literal | `green` |  |
| 8 | empty args with null prototype | `green` |  |
| 9 | own property | `green` |  |
| 10 | empty args literal | `green` |  |
| 11 | empty args with null prototype | `green` |  |
| 12 | own property | `green` |  |
| 13 | empty args literal | `green` |  |
| 14 | empty args with null prototype | `green` |  |
| 15 | own property | `green` |  |
| 16 | empty args literal | `green` |  |
| 17 | empty args with null prototype | `green` |  |
| 18 | own property | `green` |  |
| 19 | empty args literal | `green` |  |
| 20 | empty args with null property | `green` |  |
| 21 | own property | `green` |  |

## parser_reference_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |

## parser_structure_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |

## patterns_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | returns the value | `green` |  |
| 2 | resolves the reference to a message | `green` |  |
| 3 | resolves the reference to a term | `green` |  |
| 4 | returns the id if a message reference is missing | `green` |  |
| 5 | returns the id if a term reference is missing | `green` |  |
| 6 | returns {???} when trying to format a null value | `green` |  |
| 7 | formats the attribute | `green` |  |
| 8 | falls back to id when the referenced message has no value | `green` |  |
| 9 | returns ??? | `green` |  |
| 10 | returns ??? | `green` |  |
| 11 | returns ??? | `green` |  |
| 12 | returns the other member if requested | `green` |  |
| 13 | returns the default variant | `green` |  |
| 14 | returns the default variant | `green` |  |
| 15 | can reference an attribute | `green` |  |

## primitives_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | can be used in a placeable | `green` |  |
| 2 | can be used as a selector | `green` |  |
| 3 | can be used as a value | `green` |  |
| 4 | can be used in a placeable | `green` |  |
| 5 | can be a value of a message referenced in a placeable | `green` |  |
| 6 | can be a selector | `green` |  |
| 7 | can be used as an attribute value | `green` |  |
| 8 | can be a value of an attribute used in a placeable | `green` |  |
| 9 | can be a value of an attribute used as a selector | `green` |  |
| 10 | can be used as a value | `green` |  |
| 11 | can be a value of a message referenced in a placeable | `green` |  |
| 12 | can be used as an attribute value | `green` |  |
| 13 | can be a value of an attribute used in a placeable | `green` |  |
| 14 | can be a value of an attribute used as a selector | `rejected` | upstream bundle parser is laxer than fluent-syntax; E0018 rejects message attributes as selectors, so the entry is Junk |

## select_expressions_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | missing selector | `green` |  |
| 2 | matching selector | `green` |  |
| 3 | non-matching selector | `green` |  |
| 4 | matching selector | `green` |  |
| 5 | non-matching selector | `green` |  |
| 6 | matching number selector | `green` |  |
| 7 | matching string selector | `green` |  |
| 8 | non-matching number selector | `green` |  |
| 9 | non-matching string selector | `green` |  |

## temporal_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | direct interpolation | `M2c` |  |
| 2 | run through DATETIME() | `M2c` |  |
| 3 | run through DATETIME() with month option | `M2c` |  |
| 4 | wrapped in FluentDateTime | `M2c` |  |
| 5 | can be converted to a number | `M2c` |  |
| 6 | direct interpolation | `M2c` |  |
| 7 | run through DATETIME() | `M2c` |  |
| 8 | run through DATETIME() with month option | `M2c` |  |
| 9 | wrapped in FluentDateTime | `M2c` |  |
| 10 | can be converted to a number | `M2c` |  |
| 11 | direct interpolation | `M2c` |  |
| 12 | run through DATETIME() | `M2c` |  |
| 13 | run through DATETIME() with month option | `M2c` |  |
| 14 | wrapped in FluentDateTime | `M2c` |  |
| 15 | can be converted to a number | `M2c` |  |
| 16 | direct interpolation | `M2c` |  |
| 17 | run through DATETIME() | `M2c` |  |
| 18 | run through DATETIME() with month option | `M2c` |  |
| 19 | wrapped in FluentDateTime | `M2c` |  |
| 20 | direct interpolation | `M2c` |  |
| 21 | run through DATETIME() | `M2c` |  |
| 22 | wrapped in FluentDateTime | `M2c` |  |
| 23 | cannot be converted to a number | `M2c` |  |
| 24 | direct interpolation | `M2c` |  |
| 25 | run through DATETIME() | `M2c` |  |
| 26 | run through DATETIME() with month option | `M2c` |  |
| 27 | wrapped in FluentDateTime | `M2c` |  |
| 28 | cannot be converted to a number | `M2c` |  |

## transform_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | transforms TextElements | `green` |  |
| 2 | does not transform StringLiterls | `green` |  |
| 3 | does not transform VariantKeys | `green` |  |
| 4 | does not transform Variables | `green` |  |

## values_format_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | returns the value | `green` |  |
| 2 | returns the default variant | `green` |  |
| 3 | returns the value if it is a pattern | `green` |  |
| 4 | returns the default variant if it is a pattern | `green` |  |
| 5 | returns {???} when trying to format a null value | `green` |  |
| 6 | allows to pass traits directly to bundle.formatPattern | `green` |  |

## values_ref_test.js

| # | Case | Status | Note |
| ---: | --- | --- | --- |
| 1 | references the value | `green` |  |
| 2 | references the default variant | `green` |  |
| 3 | references the value if it is a pattern | `green` |  |
| 4 | references the default variant if it is a pattern | `green` |  |
| 5 | falls back to id if there is no value | `green` |  |
| 6 | references the variants | `green` |  |
| 7 | references the variants which are patterns | `green` |  |
| 8 | references the attributes | `green` |  |
| 9 | missing message reference | `green` |  |
| 10 | missing term reference | `green` |  |

## Fixture-driven suites

`parser_reference_test.js` and `parser_structure_test.js` iterate the
vendored upstream fixtures; they are covered by the M1b differential
(39/39 byte-identical dumps) in `tests/src/test_patterns.adb`.
