--  Copyright 2026 Ryan
--  SPDX-License-Identifier: Apache-2.0
--
--  Entry-level fixture checks (the former M1a driver): every vendored
--  upstream .ftl fixture is parsed and validated, then entry kinds and
--  identifiers are compared with the generated expectation table.

with AUnit.Test_Suites;

package Test_Entries is

   function Suite return AUnit.Test_Suites.Access_Test_Suite;

end Test_Entries;
