--  Copyright 2026 Ryan
--  SPDX-License-Identifier: Apache-2.0
--
--  Unit-level checks (the former M0 driver): entry counting, CRLF
--  detection, locale tags, plural fallback, and the empty fallback
--  chain.

with AUnit.Test_Suites;

package Test_Units is

   function Suite return AUnit.Test_Suites.Access_Test_Suite;

end Test_Units;
