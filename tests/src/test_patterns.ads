--  Copyright 2026 Ryan
--  SPDX-License-Identifier: Apache-2.0
--
--  Pattern-level fixture checks (the former M1b differential): every
--  vendored upstream .ftl fixture is parsed into the full pattern AST
--  and rendered to a canonical dump, compared byte-for-byte with
--  tests/expected/<name>.dump (generated from the upstream JSON by
--  tests/dump_expected.py).

with AUnit.Test_Suites;

package Test_Patterns is

   function Suite return AUnit.Test_Suites.Access_Test_Suite;

end Test_Patterns;
