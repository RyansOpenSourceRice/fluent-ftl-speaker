--  Copyright 2026 Ryan
--  SPDX-License-Identifier: Apache-2.0
--
--  Fluent.Bundle — single-locale bundle + resolver (M2a).
--
--  A bundle owns a bounded copy of a resource (source bytes plus the
--  entry table the M1a parser produced) and the locale tag. Formatting
--  parses patterns on demand and renders into a caller-supplied buffer;
--  errors are values, never raised. Fixed capacities are deliberate:
--  every structure is static, so a bundle is usable in a no-heap
--  environment, and over-capacity input fails closed with a status or
--  an error instead of truncating.
--
--  Footprint: a bundle is ≈390 KiB (64 KiB source copy plus 128 entries
--  of ≈2.5 KiB). Declare bundles at library level, not on a task stack;
--  an eight-bundle `Fluent.Resource` chain is ≈3 MiB, also static.

with Fluent.Errors;
with Fluent.Locale;
with Fluent.Syntax;

package Fluent.Bundle
  with SPARK_Mode => On
is

   use Fluent.Errors;

   Max_Source            : constant := 65_536;
   Max_Entries           : constant := 128;
   Max_Arguments         : constant := 32;
   Max_Argument_Text     : constant := 4_096;
   Max_Output            : constant := 4_096;
   Max_Depth             : constant := 8;
   Max_Functions         : constant := 8;
   Max_Call_Arguments    : constant := 4;

   subtype Argument_Length is Natural range 0 .. Max_Argument_Text;
   type Argument_Text is array (1 .. Max_Argument_Text) of Character;

   ------------------------------------------------------------------
   --  Values
   ------------------------------------------------------------------

   type Value_Kind is (Text_Value, Number_Value, None_Value);

   --  None_Value is the reference resolver's "no correct value": it
   --  renders as `{Text}` (e.g. `{$name}`, `{msg}`, `{???}`) after
   --  recording an error at the point the value was lost.
   --
   --  The record is flat rather than a variant: SPARK cannot prove that
   --  assigning a value of a different variant to an `out` parameter is
   --  safe, and one shared text buffer is a smaller worst case than the
   --  two the variant needed. Text_Value renders Text (1 .. Len);
   --  None_Value renders Text (1 .. Len) inside braces as the fallback;
   --  Number_Value renders Number with the option fields below.
   --
   --  Number formatting options mirror the reference's `FluentNumber`
   --  option bag as far as the decimal formatter models it. A literal
   --  carries its own precision in Min_Fraction; `Max_Fraction_Set`
   --  distinguishes an explicit maximum from the Intl default
   --  (`max(minimum, 3)`). `Options_Ok` is cleared when a NUMBER()
   --  option is unusable; the value then renders through the raw
   --  decimal fallback, exactly where the reference reports its
   --  RangeError and falls back to `String(value)`.
   type Value is record
      Kind : Value_Kind := Text_Value;
      Text : Argument_Text := [others => ' '];
      Len  : Argument_Length := 0;
      Number : Long_Float := 0.0;
      --  Literal precision, e.g. 1.50 keeps two fraction digits. A
      --  literal has at most 18 digits, so at most 18 of them can be
      --  fractional.
      Min_Fraction : Natural range 0 .. Fluent.Locale.Max_Fraction_Digits := 0;
      Max_Fraction : Natural range 0 .. Fluent.Locale.Max_Fraction_Digits := 3;
      Max_Fraction_Set : Boolean := False;
      Use_Grouping : Boolean := True;
      Min_Integer : Natural range 0 .. Fluent.Locale.Max_Integer_Digits := 1;
      Options_Ok : Boolean := True;
   end record;

   function Make_Text (S : String) return Value
     with Pre => S'Length <= Max_Argument_Text;

   function Make_Number
     (N : Long_Float; Min_Fraction : Natural := 0) return Value
     with Pre => Min_Fraction <= Fluent.Locale.Max_Fraction_Digits;

   --  Explicit caller-side options (the reference's `new FluentNumber(n,
   --  opts)` shape): the maximum fraction digits count as set.
   function Make_Number
     (N : Long_Float; Options : Fluent.Locale.Number_Options) return Value
     with Pre => Options.Minimum_Fraction_Digits
       <= Options.Maximum_Fraction_Digits
       and then Options.Minimum_Integer_Digits >= 1;

   function Make_None (Fallback : String) return Value
     with Pre => Fallback'Length <= Max_Argument_Text;

   --  One caller-provided variable. Positional calls to functions use
   --  Call_Argument instead; these are the `$name` bindings.
   type Argument is record
      Name     : Syntax.Identifier_Text := [others => ' '];
      Name_Len : Syntax.Identifier_Length := 0;
      Item     : Value;
   end record;

   type Argument_Array is array (Positive range <>) of Argument;

   ------------------------------------------------------------------
   --  Runtime function calls
   ------------------------------------------------------------------

   --  Positional arguments have Is_Named = False and an empty name;
   --  named arguments (builtin options) carry their name. Arguments
   --  are ordered as written.
   type Call_Argument is record
      Is_Named : Boolean := False;
      Name     : Syntax.Identifier_Text := [others => ' '];
      Name_Len : Syntax.Identifier_Length := 0;
      Item     : Value;
   end record;

   type Call_Array is array (1 .. Max_Call_Arguments) of Call_Argument;

   type Call is record
      Items : Call_Array := [others => <>];
      Count : Natural range 0 .. Max_Call_Arguments := 0;
   end record;

   --  A handler formats one function call. The contract is the user's
   --  half of the bargain: a handler never raises and writes only the
   --  result value it is handed.
   --
   --  It is a procedure rather than a function because SPARK cannot
   --  discharge the feasibility check of a function type whose result
   --  is a record containing an array component (it fails even for a
   --  64-character buffer); an `out` parameter carries no such
   --  obligation. See the M2a proof posture in DESIGN.md.
   type Function_Handler is access procedure
     (Args : Call; Result : out Value);

   type Handler_Array is array (1 .. Max_Functions) of Function_Handler;
   type Name_Array is array (1 .. Max_Functions) of Syntax.Identifier_Text;
   type Name_Length_Array is array (1 .. Max_Functions)
     of Syntax.Identifier_Length;

   type Function_Registry is record
      Count    : Natural range 0 .. Max_Functions := 0;
      Names    : Name_Array := [others => [others => ' ']];
      Name_Lens : Name_Length_Array := [others => 0];
      Handlers : Handler_Array;
   end record;

   --  Optional text transform (`transform` in the reference API): applied
   --  to text elements only, never to literals, keys, or variables.
   --  The handler must return its text in Into (Length bytes); a
   --  handler that writes nothing suppresses the element.
   type Transform_Handler is access procedure
     (Text : String; Into : out String; Length : out Natural);

   ------------------------------------------------------------------
   --  Bundle
   ------------------------------------------------------------------

   type Bundle is record
      Tag           : Fluent.Locale.Locale_Tag;
      Source        : String (1 .. Max_Source) := [others => ' '];
      Source_Len    : Natural range 0 .. Max_Source := 0;
      Entries       : Syntax.Entry_Array (1 .. Max_Entries) :=
        [others => (Kind => Syntax.Blank, others => <>)];
      Count         : Natural range 0 .. Max_Entries := 0;
      Functions     : Function_Registry;
      Use_Isolating : Boolean := True;
      Transform     : Transform_Handler := null;
   end record;

   function Empty_Bundle (Tag : Fluent.Locale.Locale_Tag) return Bundle;

   type Create_Status is (Ok, Source_Too_Long, Too_Many_Entries);

   --  Copy a parsed resource into the bundle. The caller keeps using
   --  `Fluent.Syntax`/`Fluent.Pattern`; the bundle never aliases them.
   procedure Create
     (Tag     : Fluent.Locale.Locale_Tag;
      Source  : String;
      Entries : Syntax.Entry_Array;
      Count   : Natural;
      Into    : out Bundle;
      Status  : out Create_Status)
     with Pre => Source'First = 1
       and then Entries'First = 1
       and then Count <= Entries'Length;

   procedure Set_Isolating (Into : in out Bundle; Enabled : Boolean);

   procedure Set_Transform
     (Into : in out Bundle; Handler : Transform_Handler);

   --  Later registrations with the same name replace earlier ones.
   --  Ok is False for a null handler or a name that is not an
   --  identifier-shaped token.
   procedure Add_Function
     (Into    : in out Bundle;
      Name    : String;
      Handler : Function_Handler;
      Ok      : out Boolean)
     with Pre => Name'Length <= Syntax.Max_Identifier_Length;

   function Has_Message (B : Bundle; Id : String) return Boolean;

   function Has_Attribute
     (B : Bundle; Id : String; Attribute : String) return Boolean;

   --  Format a message's value (or one attribute) into Into.
   --  Length is the number of bytes written; errors accumulate in
   --  Errors (the sink is not cleared here).
   procedure Format
     (B      : Bundle;
      Id     : String;
      Args   : Argument_Array;
      Into   : out String;
      Length : out Natural;
      Errors : in out Error_State)
     with Pre => Into'First = 1 and then Args'Length <= Max_Arguments;

   procedure Format_Attribute
     (B         : Bundle;
      Id        : String;
      Attribute : String;
      Args      : Argument_Array;
      Into      : out String;
      Length    : out Natural;
      Errors    : in out Error_State)
     with Pre => Into'First = 1 and then Args'Length <= Max_Arguments;

end Fluent.Bundle;
