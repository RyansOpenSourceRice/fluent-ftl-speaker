--  Copyright 2026 Ryan
--  SPDX-License-Identifier: Apache-2.0
--
--  Fluent.Errors — formatting/parse error kinds and the bounded error
--  sink the resolver reports into.
--  Errors are values, never raised exceptions (Pony reference pattern:
--  resolution returns a fallback rendering, caller inspects errors).
--
--  Kinds mirror the reference error classes: unknown/absent references
--  are `ReferenceError`, wrong value types are `TypeError`, cycles,
--  invalid builtin options and expansion limits are `RangeError`.

package Fluent.Errors
  with SPARK_Mode => On
is

   type Error_Kind is
     (None,
      --  ReferenceError: the reference cannot be resolved.
      Unknown_Message,
      Unknown_Attribute,
      Unknown_Term,
      Unknown_Function,
      Unknown_Variable,
      --  ReferenceError: the reference exists but has nothing to render.
      Missing_Value,
      --  TypeError: the value exists but cannot be used here.
      Unsupported_Type,
      --  RangeError: the value or option is outside the supported range.
      Invalid_Option,
      Cyclic_Reference,
      Too_Large,
      --  Parse-level conditions (M1).
      Parse_Error,
      Unsupported_Construct);

   type Format_Error is record
      Kind   : Error_Kind := None;
      --  Line/column of the offending entry when known (0 = unknown).
      Line   : Natural := 0;
      Column : Natural := 0;
   end record;

   Max_Errors : constant := 32;

   type Error_List is array (Positive range <>) of Format_Error;

   type Error_Array is array (1 .. Max_Errors) of Format_Error;

   --  Bounded sink. Reporting past capacity drops the overflow: the
   --  first Max_Errors diagnostics are the ones worth keeping, and a
   --  formatter that keeps rendering after 32 errors is already in
   --  fallback territory.
   type Error_State is record
      Items : Error_Array := [others => <>];
      Count : Natural range 0 .. Max_Errors := 0;
   end record;

   function Has_Errors (State : Error_State) return Boolean is
     (State.Count > 0);

   procedure Clear (State : out Error_State)
     with Post => State.Count = 0;

   procedure Report
     (State : in out Error_State;
      Kind  : Error_Kind;
      Line  : Natural := 0;
      Column : Natural := 0)
     with Pre  => Kind /= None,
          Post => State.Count'Old = Max_Errors
            or else State.Count = State.Count'Old + 1;

end Fluent.Errors;
