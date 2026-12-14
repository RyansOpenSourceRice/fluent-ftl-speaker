--  Copyright 2026 Ryan
--  SPDX-License-Identifier: Apache-2.0

package body Fluent.Errors
  with SPARK_Mode => On
is

   procedure Clear (State : out Error_State) is
   begin
      State.Items := [others => <>];
      State.Count := 0;
   end Clear;

   procedure Report
     (State : in out Error_State;
      Kind  : Error_Kind;
      Line  : Natural := 0;
      Column : Natural := 0)
   is
   begin
      if State.Count = Max_Errors then
         return;
      end if;
      State.Count := State.Count + 1;
      State.Items (State.Count) := (Kind => Kind, Line => Line,
                                    Column => Column);
   end Report;

end Fluent.Errors;
