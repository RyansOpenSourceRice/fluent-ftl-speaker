--  Copyright 2026 Ryan
--  SPDX-License-Identifier: Apache-2.0
--
--  Resolver suite. Each test routine ports the cases of one upstream
--  @fluent/bundle@0.19.1 test file; the assertion message names the
--  upstream case so a failure points at both sides of the parity
--  matrix (tests/parity/MATRIX.md).

with AUnit.Test_Suites;

package Test_Resolver is

   function Suite return AUnit.Test_Suites.Access_Test_Suite;

end Test_Resolver;
