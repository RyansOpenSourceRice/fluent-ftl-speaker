--  Copyright 2026 Ryan
--  SPDX-License-Identifier: Apache-2.0
--
--  Fluent.Bundle body — the M2a resolver.
--
--  Structure follows the reference resolver: expressions evaluate to
--  values (text, number, or "none"), patterns render elements with
--  isolation around placeables, selects pick a variant by value match
--  and then by plural category, and terms open their own parameter
--  scope. Errors never abort rendering except for the expansion limit
--  (the Billion Laughs guard), which mirrors the reference's fatal
--  RangeError and collapses the whole result to `{???}`.

with Fluent.Pattern;

package body Fluent.Bundle
  with SPARK_Mode => On
is

   package S renames Fluent.Syntax;
   package P renames Fluent.Pattern;
   use type S.Entry_Kind;
   use type P.Element_Kind;
   use type P.Expression_Kind;
   use type P.Variant_Key_Kind;

   --  Reference limit: placeables expanded per format call.
   Max_Placeables : constant := 100;

   --  Unicode bidi isolation characters, as UTF-8 bytes (FSI, PDI).
   FSI : constant String :=
     Character'Val (16#E2#) & Character'Val (16#81#) & Character'Val (16#A8#);
   PDI : constant String :=
     Character'Val (16#E2#) & Character'Val (16#81#) & Character'Val (16#A9#);
   Infinity_Mark : constant String :=
     Character'Val (16#E2#) & Character'Val (16#88#) & Character'Val (16#9E#);

   ------------------------------------------------------------------
   --  Values
   ------------------------------------------------------------------

   function Make_Text (S : String) return Value is
      Result : Value;
   begin
      Result.Kind := Text_Value;
      Result.Len := S'Length;
      for K in 1 .. S'Length loop
         Result.Text (K) := S (S'First + (K - 1));
      end loop;
      return Result;
   end Make_Text;

   function Make_Number
     (N : Long_Float; Min_Fraction : Natural := 0) return Value
   is
      Result : Value;
   begin
      Result.Kind := Number_Value;
      Result.Number := N;
      Result.Min_Fraction := Min_Fraction;
      --  No explicit maximum: the formatter uses max(minimum, 3), as
      --  Intl does when only `minimumFractionDigits` is provided.
      Result.Max_Fraction_Set := False;
      return Result;
   end Make_Number;

   function Make_Number
     (N : Long_Float; Options : Fluent.Locale.Number_Options) return Value
   is
      Result : Value;
   begin
      Result.Kind := Number_Value;
      Result.Number := N;
      Result.Min_Fraction := Options.Minimum_Fraction_Digits;
      Result.Max_Fraction := Options.Maximum_Fraction_Digits;
      Result.Max_Fraction_Set := True;
      Result.Use_Grouping := Options.Use_Grouping;
      Result.Min_Integer := Options.Minimum_Integer_Digits;
      return Result;
   end Make_Number;

   function Make_None (Fallback : String) return Value is
      Result : Value;
   begin
      Result.Kind := None_Value;
      Result.Len := Fallback'Length;
      for K in 1 .. Fallback'Length loop
         Result.Text (K) := Fallback (Fallback'First + (K - 1));
      end loop;
      return Result;
   end Make_None;

   ------------------------------------------------------------------
   --  Output sink
   ------------------------------------------------------------------

   type Sink is record
      Buf      : String (1 .. Max_Output) := [others => ' '];
      Len      : Natural range 0 .. Max_Output := 0;
      Overflow : Boolean := False;
   end record;

   procedure Put (Out_Buf : in out Sink; Text : String)
     with Pre => Text'Length <= Max_Output;
   --  The length bound keeps Len + Text'Length inside the machine
   --  integer; every caller passes either a literal or a slice of a
   --  buffer already capped at Max_Output.

   procedure Put (Out_Buf : in out Sink; Text : String) is
   begin
      if Out_Buf.Overflow or else Text'Length = 0 then
         return;
      end if;
      if Out_Buf.Len + Text'Length > Max_Output then
         Out_Buf.Overflow := True;
         return;
      end if;
      Out_Buf.Buf (Out_Buf.Len + 1 .. Out_Buf.Len + Text'Length) := Text;
      Out_Buf.Len := Out_Buf.Len + Text'Length;
   end Put;

   function None_Image
     (A : String; B : String := ""; C : String := ""; D : String := "")
      return String
     with Post => None_Image'Result'Length <= Max_Argument_Text;
   --  Diagnostic images such as `$name` are built from source slices
   --  whose length is only bounded by the resource. The copy stops at
   --  the buffer cap, so a pathological name truncates the image
   --  instead of raising, and Make_None's precondition always holds.

   function None_Image
     (A : String; B : String := ""; C : String := ""; D : String := "")
      return String
   is
      Buf : String (1 .. Max_Argument_Text) := [others => ' '];
      N   : Natural range 0 .. Max_Argument_Text := 0;

      procedure Add (Part : String) is
      begin
         for K in Part'Range loop
            exit when N = Max_Argument_Text;
            N := N + 1;
            Buf (N) := Part (K);
         end loop;
      end Add;
   begin
      Add (A);
      Add (B);
      Add (C);
      Add (D);
      return Buf (1 .. N);
   end None_Image;

   ------------------------------------------------------------------
   --  Resolver context
   ------------------------------------------------------------------

   type Path_Array is array (1 .. Max_Depth + 2) of S.Text_Span;

   type Context is record
      Errors     : Error_State;
      Path       : Path_Array := [others => (First => 0, Last => 0)];
      Path_Len   : Natural range 0 .. Max_Depth + 2 := 0;
      --  Typed to its cap (+1 for the increment that trips it), so the
      --  counter's own arithmetic is check-free.
      Placeables : Natural range 0 .. Max_Placeables + 1 := 0;
      Aborted    : Boolean := False;
      In_Term    : Boolean := False;
      Term_Args  : Call_Array := [others => <>];
      Term_Count : Natural range 0 .. Max_Call_Arguments := 0;
   end record;

   procedure Push (Ctx : in out Context; Span : S.Text_Span)
     with Post => Ctx.Path_Len <= Ctx.Path'Last;
   --  Total: the reference-depth guard keeps the path below its
   --  capacity, and the full case fails closed instead of raising.

   procedure Push (Ctx : in out Context; Span : S.Text_Span) is
   begin
      if Ctx.Path_Len = Ctx.Path'Last then
         Ctx.Aborted := True;
         Fluent.Errors.Report (Ctx.Errors, Too_Large);
         return;
      end if;
      Ctx.Path_Len := Ctx.Path_Len + 1;
      Ctx.Path (Ctx.Path_Len) := Span;
   end Push;

   procedure Pop (Ctx : in out Context);

   procedure Pop (Ctx : in out Context) is
   begin
      if Ctx.Path_Len = 0 then
         return;
      end if;
      Ctx.Path (Ctx.Path_Len) := (First => 0, Last => 0);
      Ctx.Path_Len := Ctx.Path_Len - 1;
   end Pop;

   function In_Path (Ctx : Context; Span : S.Text_Span) return Boolean is
   begin
      for K in 1 .. Ctx.Path_Len loop
         if Ctx.Path (K).First = Span.First
           and then Ctx.Path (K).Last = Span.Last
         then
            return True;
         end if;
      end loop;
      return False;
   end In_Path;

   ------------------------------------------------------------------
   --  Source / entry helpers
   ------------------------------------------------------------------

   function Slice (Source : String; Span : S.Text_Span) return String
     with Post => Slice'Result'First >= 1;
   --  SPARK models the bounds of an unconstrained array in the base
   --  type, so callers cannot see that a String starts at 1 or later.
   --  The postcondition restores that fact for the parser's index.

   function Slice (Source : String; Span : S.Text_Span) return String is
   begin
      --  A span produced by the parser always lies inside the source it
      --  was parsed from; the bounds test makes the slice' index checks
      --  local instead of needing that fact at every call site. A span
      --  outside the source yields no text rather than an exception.
      if not S.Is_Present (Span)
        or else Span.First < Source'First
        or else Span.Last > Source'Last
      then
         return "";
      end if;
      return Source (Span.First .. Span.Last);
   end Slice;

   function Name_Matches
     (Name : S.Identifier_Text; Len : S.Identifier_Length;
      Text : String) return Boolean
   is
   begin
      if Len /= Text'Length then
         return False;
      end if;
      for K in 1 .. Len loop
         if Name (K) /= Text (Text'First + (K - 1)) then
            return False;
         end if;
      end loop;
      return True;
   end Name_Matches;

   procedure Copy_Name
     (Source : String;
      Span   : S.Text_Span;
      Name   : out S.Identifier_Text;
      Len    : out S.Identifier_Length)
   is
   begin
      Name := [others => ' '];
      Len := 0;
      --  An identifier that lies outside the source or exceeds the
      --  identifier buffer matches nothing (length zero) instead of
      --  raising; the parser caps identifiers at the same width.
      if not S.Is_Present (Span)
        or else Span.First < Source'First
        or else Span.Last > Source'Last
        or else Span.Last - Span.First >= S.Max_Identifier_Length
      then
         return;
      end if;
      Len := S.Identifier_Length (Span.Last - Span.First + 1);
      for K in 1 .. Len loop
         Name (K) := Source (Span.First + (K - 1));
      end loop;
   end Copy_Name;

   procedure Find
     (B : Bundle; Id : String; Is_Term : Boolean;
      Index : out Natural; Found : out Boolean)
     with Post => (if Found then Index in 1 .. B.Count);
   --  A found entry index is a real entry index, so callers can feed it
   --  straight back into Find_Attribute or into an entry lookup.

   procedure Find
     (B : Bundle; Id : String; Is_Term : Boolean;
      Index : out Natural; Found : out Boolean)
   is
      Want : constant S.Entry_Kind :=
        (if Is_Term then S.Term else S.Message);
   begin
      Index := 0;
      Found := False;
      for K in 1 .. B.Count loop
         if B.Entries (K).Kind = Want
           and then Name_Matches
             (B.Entries (K).Id, B.Entries (K).Id_Len, Id)
         then
            Index := K;
            Found := True;
            return;
         end if;
      end loop;
   end Find;

   procedure Find_Attribute
     (B : Bundle; Index : Positive; Name : String;
      Span : out S.Text_Span; Found : out Boolean)
     with Pre => Index in B.Entries'Range;
   --  The entry index comes from Find, whose postcondition bounds it.

   procedure Find_Attribute
     (B : Bundle; Index : Positive; Name : String;
      Span : out S.Text_Span; Found : out Boolean)
   is
      E : constant S.Entry_Node := B.Entries (Index);
   begin
      Span := (First => 0, Last => 0);
      Found := False;
      --  Only messages and terms carry attributes; the test keeps the
      --  variant read local instead of relying on the caller's entry.
      if E.Kind not in S.Message | S.Term then
         return;
      end if;
      for A in 1 .. E.Attr_Count loop
         if Name_Matches (E.Attrs (A).Id, E.Attrs (A).Id_Len, Name) then
            Span := E.Attrs (A).Value;
            Found := True;
            return;
         end if;
      end loop;
   end Find_Attribute;

   function Has_Message (B : Bundle; Id : String) return Boolean is
      Index : Natural;
      Found : Boolean;
   begin
      Find (B, Id, False, Index, Found);
      return Found;
   end Has_Message;

   function Has_Attribute
     (B : Bundle; Id : String; Attribute : String) return Boolean
   is
      Index : Natural;
      Found : Boolean;
      Span  : S.Text_Span;
   begin
      Find (B, Id, False, Index, Found);
      if not Found then
         return False;
      end if;
      Find_Attribute (B, Index, Attribute, Span, Found);
      pragma Unreferenced (Span);
      return Found;
   end Has_Attribute;

   function Find_Function (B : Bundle; Name : String) return Natural
     with Post => Find_Function'Result <= B.Functions.Count;
   --  The result is an index into the registry (0 when not found), so
   --  callers may index Handlers/Names with it.

   function Find_Function (B : Bundle; Name : String) return Natural is
   begin
      for K in 1 .. B.Functions.Count loop
         if Name_Matches
           (B.Functions.Names (K), B.Functions.Name_Lens (K), Name)
         then
            return K;
         end if;
      end loop;
      return 0;
   end Find_Function;

   ------------------------------------------------------------------
   --  Numbers
   ------------------------------------------------------------------

   --  10 ** Digits as a Long_Float. Every power of ten up to 10**18 is
   --  exactly representable in Float64 (5**18 < 2**53), so this is the
   --  same divisor the integer scaling loop produced, but it is a case
   --  over literals instead of an accumulator whose bound has to be
   --  related to its digit count at every step.
   function Scale_For (Count : Natural) return Long_Float
     with
       Pre  => Count <= 18,
       Post => Scale_For'Result >= 1.0
         and then Scale_For'Result <= 1.0E18;

   function Scale_For (Count : Natural) return Long_Float is
   begin
      case Count is
         when 0      => return 1.0;
         when 1      => return 1.0E1;
         when 2      => return 1.0E2;
         when 3      => return 1.0E3;
         when 4      => return 1.0E4;
         when 5      => return 1.0E5;
         when 6      => return 1.0E6;
         when 7      => return 1.0E7;
         when 8      => return 1.0E8;
         when 9      => return 1.0E9;
         when 10     => return 1.0E10;
         when 11     => return 1.0E11;
         when 12     => return 1.0E12;
         when 13     => return 1.0E13;
         when 14     => return 1.0E14;
         when 15     => return 1.0E15;
         when 16     => return 1.0E16;
         when 17     => return 1.0E17;
         when others => return 1.0E18;
      end case;
   end Scale_For;

   procedure Parse_Decimal
     (Text : String; Value : out Long_Float;
      Precision : out Natural; Ok : out Boolean)
     with Pre  => Text'First >= 1,
          Post => (if Ok then Precision <= 18);

   procedure Parse_Decimal
     (Text : String; Value : out Long_Float;
      Precision : out Natural; Ok : out Boolean)
   is
      Pos         : Natural := Text'First;
      Negative    : Boolean := False;
      Mantissa    : Long_Long_Integer := 0;
      Digit_Count : Natural := 0;
      Frac        : Natural := 0;
      Saw_Point   : Boolean := False;
   begin
      Value := 0.0;
      Precision := 0;
      Ok := False;
      if Pos > Text'Last then
         return;
      end if;
      if Text (Pos) = '-' then
         Negative := True;
         if Pos = Text'Last then
            return;
         end if;
         Pos := Pos + 1;
      end if;
      while Pos <= Text'Last loop
         pragma Loop_Invariant (Pos in Text'First .. Text'Last);
         pragma Loop_Invariant (Digit_Count <= 18);
         pragma Loop_Invariant (Frac <= Digit_Count);
         pragma Loop_Invariant (Mantissa >= 0);
         pragma Loop_Variant (Decreases => Text'Last - Pos);
         if Text (Pos) = '.' then
            if Saw_Point then
               return;
            end if;
            Saw_Point := True;
         elsif Text (Pos) in '0' .. '9' then
            if Digit_Count = 18 then
               return;
            end if;
            --  Unreachable while the digit cap holds (18 digits stay
            --  below 10**18). It keeps the multiply's overflow check
            --  local: without it the prover would have to bound the
            --  accumulator by its digit count at every iteration.
            if Mantissa > (Long_Long_Integer'Last - 9) / 10 then
               return;
            end if;
            Mantissa := Mantissa * 10
              + Long_Long_Integer
                  (Character'Pos (Text (Pos)) - Character'Pos ('0'));
            Digit_Count := Digit_Count + 1;
            if Saw_Point then
               Frac := Frac + 1;
            end if;
         else
            return;
         end if;
         exit when Pos = Text'Last;
         Pos := Pos + 1;
      end loop;
      if Digit_Count = 0 then
         return;
      end if;
      declare
         Magnitude : constant Long_Float := Long_Float (Mantissa);
         Scale     : constant Long_Float := Scale_For (Frac);
      begin
         pragma Assert (abs Magnitude <= 1.0E19);
         pragma Assert (Scale >= 1.0);
         Value := Magnitude / Scale;
      end;
      if Negative then
         Value := -Value;
      end if;
      Precision := Frac;
      Ok := True;
   end Parse_Decimal;

   function Plural_Image (C : Fluent.Locale.Plural_Category) return String is
   begin
      case C is
         when Fluent.Locale.Zero  => return "zero";
         when Fluent.Locale.One   => return "one";
         when Fluent.Locale.Two   => return "two";
         when Fluent.Locale.Few   => return "few";
         when Fluent.Locale.Many  => return "many";
         when Fluent.Locale.Other => return "other";
      end case;
   end Plural_Image;

   ------------------------------------------------------------------
   --  String literal unescaping
   ------------------------------------------------------------------

   function Unescape (Source : String; Span : S.Text_Span) return String
     with Post => Unescape'Result'Length <= Max_Argument_Text;

   function Unescape (Source : String; Span : S.Text_Span) return String is
      Buf : String (1 .. Max_Argument_Text) := [others => ' '];
      N   : Natural := 0;

      procedure Emit (C : Character) is
      begin
         if N < Max_Argument_Text then
            N := N + 1;
            Buf (N) := C;
         end if;
      end Emit;

      procedure Emit_Code (Code : Natural) is
         C : constant Natural :=
           (if Code in 16#D800# .. 16#DFFF# or else Code > 16#10FFFF#
            then 16#FFFD#
            else Code);
      begin
         --  Lone surrogates and code points beyond the Unicode range
         --  become U+FFFD, as UTF-8 output does. The reference would
         --  raise for the latter; a replacement byte is the fail-closed
         --  equivalent here.
         if C < 16#80# then
            Emit (Character'Val (C));
         elsif C < 16#800# then
            Emit (Character'Val (16#C0# + C / 64));
            Emit (Character'Val (16#80# + C mod 64));
         elsif C < 16#10000# then
            Emit (Character'Val (16#E0# + C / 4096));
            Emit (Character'Val (16#80# + (C / 64) mod 64));
            Emit (Character'Val (16#80# + C mod 64));
         else
            Emit (Character'Val (16#F0# + C / 262144));
            Emit (Character'Val (16#80# + (C / 4096) mod 64));
            Emit (Character'Val (16#80# + (C / 64) mod 64));
            Emit (Character'Val (16#80# + C mod 64));
         end if;
      end Emit_Code;

      procedure Hex_Value
        (Text : String; Pos : Positive; Len : Natural;
         Value : out Natural; Ok : out Boolean)
        with Pre  => Len in 4 .. 6 and then Pos <= Natural'Last - Len,
             Post => (if Ok then Pos + Len - 1 <= Text'Last);

      procedure Hex_Value
        (Text : String; Pos : Positive; Len : Natural;
         Value : out Natural; Ok : out Boolean)
      is
         Result : Natural := 0;
         D      : Natural;
      begin
         Value := 0;
         Ok := False;
         --  Check the whole range once: then a complete run implies
         --  every digit lies inside Text, which is what the caller
         --  needs to know before stepping past the escape.
         if Pos < Text'First
           or else Pos > Text'Last
           or else Len - 1 > Text'Last - Pos
         then
            return;
         end if;
         for K in 0 .. Len - 1 loop
            case Text (Pos + K) is
               when '0' .. '9' =>
                  D := Character'Pos (Text (Pos + K))
                    - Character'Pos ('0');
               when 'a' .. 'f' =>
                  D := 10 + Character'Pos (Text (Pos + K))
                    - Character'Pos ('a');
               when 'A' .. 'F' =>
                  D := 10 + Character'Pos (Text (Pos + K))
                    - Character'Pos ('A');
               when others =>
                  return;
            end case;
            --  Unreachable for Len <= 6 (the largest value is
            --  16#FFFFFF#); it keeps the multiply's overflow check
            --  local instead of asking for the accumulator's bound.
            if Result > (Natural'Last - 15) / 16 then
               return;
            end if;
            Result := Result * 16 + D;
         end loop;
         Value := Result;
         Ok := True;
      end Hex_Value;

      Pos : Natural := Span.First;
      Hex : Natural;
      Ok  : Boolean;
   begin
      --  The span always lies inside the source it was parsed from; the
      --  bounds test makes the indexing local, and the upper margin
      --  keeps the escape look-ahead (up to seven characters) and
      --  Span.Last + 1 inside the machine integer.
      if not S.Is_Present (Span)
        or else Span.First < Source'First
        or else Span.Last > Source'Last
        or else Span.Last > Natural'Last - 8
      then
         return "";
      end if;
      while Pos <= Span.Last loop
         pragma Loop_Variant (Increases => Pos);
         pragma Loop_Invariant (Pos in Span.First .. Span.Last + 1);
         pragma Loop_Invariant (N <= Max_Argument_Text);
         if Source (Pos) /= '\' then
            Emit (Source (Pos));
            Pos := Pos + 1;
         else
            Pos := Pos + 1;
            if Pos > Span.Last then
               Emit ('\');
               exit;
            end if;
            case Source (Pos) is
               when '\' =>
                  Emit ('\');
                  Pos := Pos + 1;
               when '"' =>
                  Emit ('"');
                  Pos := Pos + 1;
               when 'u' =>
                  Hex_Value (Source, Pos + 1, 4, Hex, Ok);
                  if Ok then
                     Emit_Code (Hex);
                     Pos := Pos + 5;
                  else
                     Emit ('u');
                     Pos := Pos + 1;
                  end if;
               when 'U' =>
                  Hex_Value (Source, Pos + 1, 6, Hex, Ok);
                  if Ok then
                     Emit_Code (Hex);
                     Pos := Pos + 7;
                  else
                     Emit ('U');
                     Pos := Pos + 1;
                  end if;
               when others =>
                  Emit (Source (Pos));
                  Pos := Pos + 1;
            end case;
         end if;
      end loop;
      return Buf (1 .. N);
   end Unescape;

   ------------------------------------------------------------------
   --  Forward declarations
   ------------------------------------------------------------------

   procedure Emit_Value
     (B : Bundle; V : Value; Ctx : in out Context; Out_Buf : in out Sink);

   procedure Eval_Expression
     (B     : Bundle;
      Tree  : P.Pattern_Tree;
      Id    : Natural;
      Depth : Natural;
      Ctx   : in out Context;
      Args  : Argument_Array;
      Result : out Value);

   procedure Render_Elements
     (B     : Bundle;
      Tree  : P.Pattern_Tree;
      First : Natural;
      Count : Natural;
      Depth : Natural;
      Ctx   : in out Context;
      Args  : Argument_Array;
      Out_Buf : in out Sink);

   procedure Render_Pattern_Span
     (B     : Bundle;
      Span  : S.Text_Span;
      Depth : Natural;
      Ctx   : in out Context;
      Args  : Argument_Array;
      Out_Buf : in out Sink;
      Valid : out Boolean);

   ------------------------------------------------------------------
   --  Rendering
   ------------------------------------------------------------------

   procedure Emit_Text
     (B : Bundle; Text : String; Out_Buf : in out Sink)
     with Pre => Text'Length <= Max_Output;

   procedure Emit_Text
     (B : Bundle; Text : String; Out_Buf : in out Sink)
   is
      Buf : String (1 .. Max_Output);
      Len : Natural := 0;
   begin
      if B.Transform = null then
         Put (Out_Buf, Text);
      else
         B.Transform.all (Text, Buf, Len);
         if Len <= Max_Output then
            Put (Out_Buf, Buf (1 .. Len));
         end if;
      end if;
   end Emit_Text;

   procedure Render_Elements
     (B     : Bundle;
      Tree  : P.Pattern_Tree;
      First : Natural;
      Count : Natural;
      Depth : Natural;
      Ctx   : in out Context;
      Args  : Argument_Array;
      Out_Buf : in out Sink)
   is
      Isolate : constant Boolean := B.Use_Isolating and then Count > 1;
   begin
      if First > P.Max_Elements or else Count > P.Max_Elements then
         Fluent.Errors.Report (Ctx.Errors, Parse_Error);
         return;
      end if;
      for K in 0 .. Count - 1 loop
         exit when Ctx.Aborted;
         declare
            Ref_Index : constant Natural := First + K;
         begin
            if Ref_Index not in P.Element_Index then
               Fluent.Errors.Report (Ctx.Errors, Parse_Error);
               return;
            end if;
            declare
               Ref : constant Natural := Tree.Element_Refs (Ref_Index);
            begin
               if Ref not in P.Element_Index then
                  Fluent.Errors.Report (Ctx.Errors, Parse_Error);
                  return;
               end if;
               declare
                  E : constant P.Element_Node := Tree.Elements (Ref);
               begin
            if E.Kind = P.Text_Element then
               if E.Text_Len > 0
                 and then E.Text_Off + E.Text_Len <= P.Max_Pooled_Text
               then
                  Emit_Text
                    (B, String (Tree.Pool (E.Text_Off + 1
                                           .. E.Text_Off + E.Text_Len)),
                     Out_Buf);
               end if;
            else
               --  Trip the bound before incrementing: the counter is
               --  typed to its cap, so the increment itself is
               --  check-free and the 101st placeable aborts as before.
               if Ctx.Placeables >= Max_Placeables then
                  Ctx.Aborted := True;
                  Fluent.Errors.Report (Ctx.Errors, Too_Large);
                  return;
               end if;
               Ctx.Placeables := Ctx.Placeables + 1;
               if Isolate then
                  Put (Out_Buf, FSI);
               end if;
               declare
                  V : Value;
               begin
                  Eval_Expression (B, Tree, E.Expr, Depth, Ctx, Args, V);
                  Emit_Value (B, V, Ctx, Out_Buf);
               end;
               if Isolate then
                  Put (Out_Buf, PDI);
               end if;
            end if;
               end;
            end;
         end;
      end loop;
   end Render_Elements;

   procedure Emit_Number
     (B : Bundle; V : Value; Ctx : in out Context; Out_Buf : in out Sink)
     with Pre => V.Kind = Number_Value;
   --  The number branch of Emit_Value, isolated so the formatter's
   --  option arithmetic does not inflate the renderer's worst case.

   procedure Emit_Number
     (B : Bundle; V : Value; Ctx : in out Context; Out_Buf : in out Sink)
   is
      Buf     : String (1 .. 96);
      Len     : Natural;
      Good    : Boolean;
      Invalid : Boolean := not V.Options_Ok;
      Eff_Min : Natural := 0;
      Eff_Max : Natural := 3;
      Group   : Boolean := True;
      Min_Int : Natural := 1;
   begin
      if V.Number /= V.Number then
         Put (Out_Buf, "NaN");
         return;
      end if;
      if abs V.Number > Long_Float'Last / 4.0 then
         if V.Number < 0.0 then
            Put (Out_Buf, "-");
         end if;
         Put (Out_Buf, Infinity_Mark);
         return;
      end if;

      if not Invalid then
         --  An explicit maximum wins; otherwise Intl's default is
         --  max(minimumFractionDigits, 3).
         Eff_Max :=
           (if V.Max_Fraction_Set
            then V.Max_Fraction
            elsif V.Min_Fraction > 3
            then V.Min_Fraction
            else 3);
         if V.Min_Fraction > Eff_Max then
            Invalid := True;
         end if;
      end if;

      if Invalid then
         --  The reference reports the Intl RangeError and formats the
         --  raw number (no grouping, no padding): `String(value)`.
         Fluent.Errors.Report (Ctx.Errors, Invalid_Option);
         Group := False;
      else
         Eff_Min := V.Min_Fraction;
         Group   := V.Use_Grouping;
         Min_Int := V.Min_Integer;
      end if;

      Fluent.Locale.Format_Number
        (B.Tag, V.Number,
         (Use_Grouping            => Group,
          Minimum_Integer_Digits  => Min_Int,
          Minimum_Fraction_Digits => Eff_Min,
          Maximum_Fraction_Digits =>
            (if Invalid then Fluent.Locale.Max_Fraction_Digits else Eff_Max)),
         Buf, Len, Good);
      if Good then
         Put (Out_Buf, Buf (1 .. Len));
      else
         Fluent.Errors.Report (Ctx.Errors, Invalid_Option);
      end if;
   end Emit_Number;

   procedure Emit_Value
     (B : Bundle; V : Value; Ctx : in out Context; Out_Buf : in out Sink)
   is
   begin
      case V.Kind is
         when Text_Value =>
            Put (Out_Buf, String (V.Text (1 .. V.Len)));
         when None_Value =>
            Put (Out_Buf, "{");
            if V.Len = 0 then
               Put (Out_Buf, "???");
            else
               Put (Out_Buf, String (V.Text (1 .. V.Len)));
            end if;
            Put (Out_Buf, "}");
         when Number_Value =>
            Emit_Number (B, V, Ctx, Out_Buf);
      end case;
   end Emit_Value;

   procedure Render_Pattern_Span
     (B     : Bundle;
      Span  : S.Text_Span;
      Depth : Natural;
      Ctx   : in out Context;
      Args  : Argument_Array;
      Out_Buf : in out Sink;
      Valid : out Boolean)
   is
      Sources : constant String := B.Source (1 .. B.Source_Len);
      Tree    : P.Pattern_Tree;
   begin
      Valid := False;
      if not S.Is_Present (Span)
        or else Span.First < Sources'First
        or else Span.Last > Sources'Last
      then
         Fluent.Errors.Report (Ctx.Errors, Parse_Error);
         return;
      end if;
      P.Parse_Pattern (Sources, Span, Tree, Valid);
      if not Valid then
         Fluent.Errors.Report (Ctx.Errors, Parse_Error);
         return;
      end if;
      Render_Elements
        (B, Tree, Tree.First_Root_Element, Tree.Root_Element_Count,
         Depth, Ctx, Args, Out_Buf);
   end Render_Pattern_Span;

   ------------------------------------------------------------------
   --  Expression evaluation
   ------------------------------------------------------------------

   procedure Eval_Variable
     (Name : String; Ctx : in out Context; Args : Argument_Array;
      Result : out Value)
   is
   begin
      if Ctx.In_Term then
         for K in 1 .. Ctx.Term_Count loop
            if Ctx.Term_Args (K).Is_Named
              and then Name_Matches
                (Ctx.Term_Args (K).Name, Ctx.Term_Args (K).Name_Len, Name)
            then
               Result := Ctx.Term_Args (K).Item;
               return;
            end if;
         end loop;
         --  Inside a term, unbound parameters are not errors.
         Result := Make_None (None_Image ("$", Name));
         return;
      end if;

      for K in Args'Range loop
         if Name_Matches (Args (K).Name, Args (K).Name_Len, Name) then
            Result := Args (K).Item;
            return;
         end if;
      end loop;
      Fluent.Errors.Report (Ctx.Errors, Unknown_Variable);
      Result := Make_None (None_Image ("$", Name));
   end Eval_Variable;

   procedure Eval_Message
     (B     : Bundle;
      Name  : String;
      Attr  : String;
      Has_Attr : Boolean;
      Depth : Natural;
      Ctx   : in out Context;
      Args  : Argument_Array;
      Result : out Value)
   is
      Index   : Natural;
      Found   : Boolean;
      Span    : S.Text_Span;
      Scratch : Sink;
      Valid   : Boolean;
   begin
      Find (B, Name, False, Index, Found);
      if not Found then
         Fluent.Errors.Report (Ctx.Errors, Unknown_Message);
         Result := Make_None (None_Image (Name));
         return;
      end if;

      if Has_Attr then
         Find_Attribute (B, Index, Attr, Span, Found);
         if not Found then
            Fluent.Errors.Report (Ctx.Errors, Unknown_Attribute);
            Result := Make_None (None_Image (Name, ".", Attr));
            return;
         end if;
      else
         --  Find only returns message/term entries; the kind test makes
         --  the variant read local rather than relying on that.
         if B.Entries (Index).Kind not in S.Message | S.Term then
            Fluent.Errors.Report (Ctx.Errors, Unknown_Message);
            Result := Make_None (None_Image (Name));
            return;
         end if;
         Span := B.Entries (Index).Value;
         if not S.Is_Present (Span) then
            Fluent.Errors.Report (Ctx.Errors, Missing_Value);
            Result := Make_None (None_Image (Name));
            return;
         end if;
      end if;

      if In_Path (Ctx, Span) then
         Fluent.Errors.Report (Ctx.Errors, Cyclic_Reference);
         Result := Make_None ("???");
         return;
      end if;
      if Depth >= Max_Depth then
         --  Reference-depth guard: fatal, like the placeable limit, so
         --  one error is reported regardless of how many references
         --  are still unwinding.
         Ctx.Aborted := True;
         Fluent.Errors.Report (Ctx.Errors, Too_Large);
         Result := Make_None ("???");
         return;
      end if;

      Push (Ctx, Span);
      Render_Pattern_Span (B, Span, Depth + 1, Ctx, Args, Scratch, Valid);
      Pop (Ctx);

      if not Ctx.Aborted and then Scratch.Overflow then
         Fluent.Errors.Report (Ctx.Errors, Too_Large);
      end if;
      Result := Make_Text (String (Scratch.Buf (1 .. Scratch.Len)));
   end Eval_Message;

   procedure Eval_Term
     (B     : Bundle;
      Tree  : P.Pattern_Tree;
      Id    : Natural;
      Depth : Natural;
      Ctx   : in out Context;
      Args  : Argument_Array;
      Result : out Value)
     with Pre => Id in P.Expression_Index
       and then Tree.Expressions (Id).Kind = P.Term_Reference
   is
      Sources : constant String := B.Source (1 .. B.Source_Len);
      E       : constant P.Expression_Node := Tree.Expressions (Id);
      Name    : constant String := Slice (Sources, E.Term);
      Attr    : constant String :=
        (if E.Has_Term_Attribute
         then Slice (Sources, E.Term_Attribute)
         else "");
      Index   : Natural;
      Found   : Boolean;
      Span    : S.Text_Span;
      Scratch : Sink;
      Valid   : Boolean;
   begin
      Find (B, Name, True, Index, Found);
      if not Found then
         Fluent.Errors.Report (Ctx.Errors, Unknown_Term);
         Result := Make_None (None_Image ("-", Name));
         return;
      end if;

      if E.Has_Term_Attribute then
         Find_Attribute (B, Index, Attr, Span, Found);
         if not Found then
            Fluent.Errors.Report (Ctx.Errors, Unknown_Attribute);
            Result := Make_None (None_Image ("-", Name, ".", Attr));
            return;
         end if;
      else
         if B.Entries (Index).Kind not in S.Message | S.Term then
            Fluent.Errors.Report (Ctx.Errors, Unknown_Term);
            Result := Make_None (None_Image ("-", Name));
            return;
         end if;
         Span := B.Entries (Index).Value;
         if not S.Is_Present (Span) then
            Fluent.Errors.Report (Ctx.Errors, Missing_Value);
            Result := Make_None (None_Image ("-", Name));
            return;
         end if;
      end if;

      if In_Path (Ctx, Span) then
         Fluent.Errors.Report (Ctx.Errors, Cyclic_Reference);
         Result := Make_None ("???");
         return;
      end if;
      if Depth >= Max_Depth then
         --  Reference-depth guard: fatal, like the placeable limit, so
         --  one error is reported regardless of how many references
         --  are still unwinding.
         Ctx.Aborted := True;
         Fluent.Errors.Report (Ctx.Errors, Too_Large);
         Result := Make_None ("???");
         return;
      end if;

      --  Every term reference opens a fresh parameter scope: positional
      --  arguments are evaluated but not bound, and the previous term
      --  scope is not restored afterwards (reference behaviour).
      Ctx.In_Term := True;
      Ctx.Term_Count := 0;
      for K in 0 .. E.Argument_Count - 1 loop
         declare
            Ref_Index : constant Natural := E.First_Argument + K;
         begin
            --  Argument ranges hold by construction in a parsed tree;
            --  testing them here keeps the ref-pool indexing local.
            if Ref_Index not in P.Argument_Index then
               Fluent.Errors.Report (Ctx.Errors, Parse_Error);
               Result := Make_None ("???");
               return;
            end if;
            declare
               Ref : constant Natural := Tree.Argument_Refs (Ref_Index);
            begin
               if Ref not in P.Argument_Index then
                  Fluent.Errors.Report (Ctx.Errors, Parse_Error);
                  Result := Make_None ("???");
                  return;
               end if;
               declare
                  A : constant P.Argument_Node := Tree.Arguments (Ref);
                  V : Value;
               begin
                  Eval_Expression (B, Tree, A.Value, Depth, Ctx, Args, V);
                  if A.Is_Named
                    and then Ctx.Term_Count < Max_Call_Arguments
                  then
                     Ctx.Term_Count := Ctx.Term_Count + 1;
                     Copy_Name
                       (Sources, A.Name,
                        Ctx.Term_Args (Ctx.Term_Count).Name,
                        Ctx.Term_Args (Ctx.Term_Count).Name_Len);
                     Ctx.Term_Args (Ctx.Term_Count).Is_Named := True;
                     Ctx.Term_Args (Ctx.Term_Count).Item := V;
                  end if;
               end;
            end;
         end;
      end loop;

      Push (Ctx, Span);
      Render_Pattern_Span (B, Span, Depth + 1, Ctx, Args, Scratch, Valid);
      Pop (Ctx);

      Ctx.In_Term := False;
      Ctx.Term_Count := 0;

      if not Ctx.Aborted and then Scratch.Overflow then
         Fluent.Errors.Report (Ctx.Errors, Too_Large);
      end if;
      Result := Make_Text (String (Scratch.Buf (1 .. Scratch.Len)));
   end Eval_Term;

   procedure First_Positional
     (C : Call; Item : out Value; Found : out Boolean)
   is
   begin
      Item := Make_None ("???");
      Found := False;
      for K in 1 .. C.Count loop
         if not C.Items (K).Is_Named then
            Item := C.Items (K).Item;
            Found := True;
            return;
         end if;
      end loop;
   end First_Positional;

   procedure Option_Natural
     (V : Value; Max : Natural; Number : out Natural; Ok : out Boolean)
   --  A named NUMBER option that Intl accepts as a non-negative integer
   --  in 0 .. Max. Anything else (a string, a negative value, a
   --  fractional value) is the reference's RangeError.
   is
   begin
      Number := 0;
      Ok := False;
      if V.Kind = Number_Value
        and then V.Number = V.Number
        and then V.Number >= 0.0
        and then V.Number <= Long_Float (Max)
        and then V.Number = Long_Float'Rounding (V.Number)
      then
         Number := Natural (V.Number);
         Ok := True;
      end if;
   end Option_Natural;

   procedure Option_Grouping
     (V : Value; Grouping : out Boolean; Ok : out Boolean)
   --  Intl's `useGrouping` accepts a boolean or "always"/"auto"/"min2"/
   --  "never". FTL only has strings and numbers, so a Text_Value is the
   --  usable shape; a number is the reference's RangeError.
   is
   begin
      Grouping := True;
      Ok := False;
      if V.Kind = Text_Value then
         declare
            S : constant String := String (V.Text (1 .. V.Len));
         begin
            if S = "true" or else S = "always" or else S = "auto"
              or else S = "min2"
            then
               Grouping := True;
               Ok := True;
            elsif S = "false" or else S = "never" then
               Grouping := False;
               Ok := True;
            end if;
         end;
      end if;
   end Option_Grouping;

   procedure Builtin_Number
     (C : Call; Ctx : in out Context; Result : out Value)
   is
      Found : Boolean;
      V     : Value;
      Num   : Natural;
      Good  : Boolean;
   begin
      First_Positional (C, V, Found);
      if not Found then
         Fluent.Errors.Report (Ctx.Errors, Unsupported_Type);
         Result := Make_None ("NUMBER()");
         return;
      end if;
      case V.Kind is
         when None_Value =>
            Result := Make_None
              (None_Image
                 ("NUMBER(",
                  (if V.Len = 0
                   then "???"
                   else String (V.Text (1 .. V.Len))),
                  ")"));
            return;
         when Text_Value =>
            Fluent.Errors.Report (Ctx.Errors, Unsupported_Type);
            Result := Make_None ("NUMBER()");
            return;
         when Number_Value =>
            --  Merge the call's named options over the argument's own
            --  options, as the reference's `{...arg.opts, ...opts}`
            --  does. Only the NUMBER-allowed names are considered;
            --  everything else is ignored (style, currency, unit and
            --  the datetime options are not in that list).
            for K in 1 .. C.Count loop
               if C.Items (K).Is_Named then
                  if Name_Matches
                    (C.Items (K).Name, C.Items (K).Name_Len,
                     "minimumFractionDigits")
                  then
                     Option_Natural
                       (C.Items (K).Item,
                        Fluent.Locale.Max_Fraction_Digits, Num, Good);
                     if Good then
                        V.Min_Fraction := Num;
                     else
                        V.Options_Ok := False;
                     end if;
                  elsif Name_Matches
                    (C.Items (K).Name, C.Items (K).Name_Len,
                     "maximumFractionDigits")
                  then
                     Option_Natural
                       (C.Items (K).Item,
                        Fluent.Locale.Max_Fraction_Digits, Num, Good);
                     if Good then
                        V.Max_Fraction := Num;
                        V.Max_Fraction_Set := True;
                     else
                        V.Options_Ok := False;
                     end if;
                  elsif Name_Matches
                    (C.Items (K).Name, C.Items (K).Name_Len,
                     "minimumIntegerDigits")
                  then
                     Option_Natural
                       (C.Items (K).Item,
                        Fluent.Locale.Max_Integer_Digits, Num, Good);
                     if Good and then Num >= 1 then
                        V.Min_Integer := Num;
                     else
                        V.Options_Ok := False;
                     end if;
                  elsif Name_Matches
                    (C.Items (K).Name, C.Items (K).Name_Len,
                     "useGrouping")
                  then
                     declare
                        G  : Boolean;
                        OK : Boolean;
                     begin
                        Option_Grouping (C.Items (K).Item, G, OK);
                        if OK then
                           V.Use_Grouping := G;
                        else
                           V.Options_Ok := False;
                        end if;
                     end;
                  end if;
               end if;
            end loop;
            if V.Options_Ok
              and then V.Max_Fraction_Set
              and then V.Min_Fraction > V.Max_Fraction
            then
               V.Options_Ok := False;
            end if;
            Result := V;
      end case;
   end Builtin_Number;

   procedure Eval_Call
     (B     : Bundle;
      Tree  : P.Pattern_Tree;
      Id    : Natural;
      Depth : Natural;
      Ctx   : in out Context;
      Args  : Argument_Array;
      Result : out Value)
     with Pre => Id in P.Expression_Index
       and then Tree.Expressions (Id).Kind = P.Function_Reference
   is
      Sources : constant String := B.Source (1 .. B.Source_Len);
      E       : constant P.Expression_Node := Tree.Expressions (Id);
      Name    : constant String := Slice (Sources, E.Function_Name);
      Params  : Call;
   begin
      for K in 0 .. E.Function_Argument_Count - 1 loop
         declare
            Ref_Index : constant Natural := E.First_Function_Argument + K;
         begin
            if Ref_Index not in P.Argument_Index then
               Fluent.Errors.Report (Ctx.Errors, Parse_Error);
               Result := Make_None ("???");
               return;
            end if;
            declare
               Ref : constant Natural := Tree.Argument_Refs (Ref_Index);
            begin
               if Ref not in P.Argument_Index then
                  Fluent.Errors.Report (Ctx.Errors, Parse_Error);
                  Result := Make_None ("???");
                  return;
               end if;
               declare
                  A : constant P.Argument_Node := Tree.Arguments (Ref);
                  V : Value;
               begin
                  Eval_Expression (B, Tree, A.Value, Depth, Ctx, Args, V);
                  if Params.Count < Max_Call_Arguments then
                     Params.Count := Params.Count + 1;
                     Params.Items (Params.Count).Is_Named := A.Is_Named;
                     if A.Is_Named then
                        Copy_Name
                          (Sources, A.Name,
                           Params.Items (Params.Count).Name,
                           Params.Items (Params.Count).Name_Len);
                     end if;
                     Params.Items (Params.Count).Item := V;
                  end if;
               end;
            end;
         end;
      end loop;

      if Name = "NUMBER" then
         Builtin_Number (Params, Ctx, Result);
         return;
      elsif Name = "DATETIME" then
         --  M2c: Temporal-shaped values and vendored zone rules.
         Fluent.Errors.Report (Ctx.Errors, Unsupported_Construct);
         Result := Make_None ("DATETIME()");
         return;
      end if;

      declare
         Index : constant Natural := Find_Function (B, Name);
      begin
         if Index = 0 then
            Fluent.Errors.Report (Ctx.Errors, Unknown_Function);
            Result := Make_None (None_Image (Name, "()"));
            return;
         end if;
         if B.Functions.Handlers (Index) = null then
            Fluent.Errors.Report (Ctx.Errors, Unsupported_Type);
            Result := Make_None (None_Image (Name, "()"));
            return;
         end if;
         B.Functions.Handlers (Index).all (Params, Result);
      end;
   end Eval_Call;

   procedure Eval_Select
     (B     : Bundle;
      Tree  : P.Pattern_Tree;
      Id    : Natural;
      Depth : Natural;
      Ctx   : in out Context;
      Args  : Argument_Array;
      Result : out Value)
     with Pre => Id in P.Expression_Index
       and then Tree.Expressions (Id).Kind = P.Select_Expression
   is
      Sources : constant String := B.Source (1 .. B.Source_Len);
      E       : constant P.Expression_Node := Tree.Expressions (Id);
      Sel     : Value;
      Scratch : Sink;
   begin
      Eval_Expression (B, Tree, E.Selector, Depth, Ctx, Args, Sel);

      if Sel.Kind /= None_Value then
         for K in 0 .. E.Variant_Count - 1 loop
            declare
               Ref_Index : constant Natural := E.First_Variant + K;
            begin
               if Ref_Index not in P.Variant_Index then
                  Fluent.Errors.Report (Ctx.Errors, Parse_Error);
                  Result := Make_None ("???");
                  return;
               end if;
               declare
                  Ref : constant Natural := Tree.Variant_Refs (Ref_Index);
               begin
                  if Ref not in P.Variant_Index then
                     Fluent.Errors.Report (Ctx.Errors, Parse_Error);
                     Result := Make_None ("???");
                     return;
                  end if;
                  declare
               V        : constant P.Variant_Node := Tree.Variants (Ref);
               Key      : constant String := Slice (Sources, V.Key);
               Key_Num  : Long_Float;
               Key_Prec : Natural;
               Parsed   : Boolean;
               Matches  : Boolean := False;
            begin
               if not V.Is_Default then
                  if V.Key_Kind = P.Number_Key then
                     Parse_Decimal (Key, Key_Num, Key_Prec, Parsed);
                     Matches :=
                       Parsed
                       and then Sel.Kind = Number_Value
                       and then Sel.Number = Key_Num;
                  elsif Sel.Kind = Text_Value then
                     Matches :=
                       Sel.Len = Key'Length
                       and then String (Sel.Text (1 .. Sel.Len)) = Key;
                  else
                     Matches :=
                       Key = Plural_Image
                         (Fluent.Locale.Plural_Of_Number
                            (B.Tag, Sel.Number));
                  end if;
               end if;
               if Matches then
                  Render_Elements
                    (B, Tree, V.First_Element, V.Element_Count,
                     Depth, Ctx, Args, Scratch);
                  Result := Make_Text
                    (String (Scratch.Buf (1 .. Scratch.Len)));
                  return;
               end if;
                  end;
               end;
            end;
         end loop;
      end if;

      --  Default variant.
      for K in 0 .. E.Variant_Count - 1 loop
         declare
            Ref_Index : constant Natural := E.First_Variant + K;
         begin
            if Ref_Index not in P.Variant_Index then
               exit;
            end if;
            declare
               Ref : constant Natural := Tree.Variant_Refs (Ref_Index);
            begin
               if Ref in P.Variant_Index then
                  declare
                     V : constant P.Variant_Node := Tree.Variants (Ref);
                  begin
                     if V.Is_Default then
                        Render_Elements
                          (B, Tree, V.First_Element, V.Element_Count,
                           Depth, Ctx, Args, Scratch);
                        Result := Make_Text
                          (String (Scratch.Buf (1 .. Scratch.Len)));
                        return;
                     end if;
                  end;
               end if;
            end;
         end;
      end loop;

      Fluent.Errors.Report (Ctx.Errors, Invalid_Option);
      Result := Make_None ("???");
   end Eval_Select;

   procedure Eval_Expression
     (B     : Bundle;
      Tree  : P.Pattern_Tree;
      Id    : Natural;
      Depth : Natural;
      Ctx   : in out Context;
      Args  : Argument_Array;
      Result : out Value)
   is
      Sources : constant String := B.Source (1 .. B.Source_Len);
   begin
      if Id not in P.Expression_Index then
         Fluent.Errors.Report (Ctx.Errors, Parse_Error);
         Result := Make_None ("???");
         return;
      end if;
      declare
         E : constant P.Expression_Node := Tree.Expressions (Id);
      begin
         case E.Kind is
            when P.String_Literal =>
               Result := Make_Text (Unescape (Sources, E.Image));
            when P.Number_Literal =>
               declare
                  V    : Long_Float;
                  Prec : Natural;
                  Ok   : Boolean;
               begin
                  Parse_Decimal (Slice (Sources, E.Number), V, Prec, Ok);
                  if Ok then
                     Result := Make_Number (V, Prec);
                  else
                     Fluent.Errors.Report (Ctx.Errors, Parse_Error);
                     Result := Make_None ("???");
                  end if;
               end;
            when P.Variable_Reference =>
               Eval_Variable (Slice (Sources, E.Variable), Ctx, Args, Result);
            when P.Message_Reference =>
               Eval_Message
                 (B, Slice (Sources, E.Message),
                  (if E.Has_Attribute
                   then Slice (Sources, E.Message_Attribute) else ""),
                  E.Has_Attribute, Depth, Ctx, Args, Result);
            when P.Term_Reference =>
               Eval_Term (B, Tree, Id, Depth, Ctx, Args, Result);
            when P.Function_Reference =>
               Eval_Call (B, Tree, Id, Depth, Ctx, Args, Result);
            when P.Nested_Placeable =>
               Eval_Expression (B, Tree, E.Inner, Depth, Ctx, Args, Result);
            when P.Select_Expression =>
               Eval_Select (B, Tree, Id, Depth, Ctx, Args, Result);
         end case;
      end;
   end Eval_Expression;

   ------------------------------------------------------------------
   --  Bundle API
   ------------------------------------------------------------------

   function Empty_Bundle (Tag : Fluent.Locale.Locale_Tag) return Bundle is
   begin
      return (Tag           => Tag,
              Source        => [others => ' '],
              Source_Len    => 0,
              Entries       => [others => (Kind => S.Blank, others => <>)],
              Count         => 0,
              Functions     => (Count     => 0,
                                Names     => [others => [others => ' ']],
                                Name_Lens => [others => 0],
                                Handlers  => [others => null]),
              Use_Isolating => True,
              Transform     => null);
   end Empty_Bundle;

   procedure Create
     (Tag     : Fluent.Locale.Locale_Tag;
      Source  : String;
      Entries : S.Entry_Array;
      Count   : Natural;
      Into    : out Bundle;
      Status  : out Create_Status)
   is
   begin
      Into := Empty_Bundle (Tag);
      if Source'Length > Max_Source then
         Status := Source_Too_Long;
         return;
      end if;
      if Count > Max_Entries then
         Status := Too_Many_Entries;
         return;
      end if;
      for K in 1 .. Source'Length loop
         Into.Source (K) := Source (Source'First + (K - 1));
      end loop;
      Into.Source_Len := Source'Length;
      for K in 1 .. Count loop
         Into.Entries (K) := Entries (Entries'First + (K - 1));
      end loop;
      Into.Count := Count;
      Status := Ok;
   end Create;

   procedure Set_Isolating (Into : in out Bundle; Enabled : Boolean) is
   begin
      Into.Use_Isolating := Enabled;
   end Set_Isolating;

   procedure Set_Transform
     (Into : in out Bundle; Handler : Transform_Handler)
   is
   begin
      Into.Transform := Handler;
   end Set_Transform;

   procedure Add_Function
     (Into    : in out Bundle;
      Name    : String;
      Handler : Function_Handler;
      Ok      : out Boolean)
   is
      Index : Natural := 0;
   begin
      Ok := False;
      if Handler = null or else Name'Length = 0 then
         return;
      end if;
      for K in 1 .. Into.Functions.Count loop
         if Name_Matches
           (Into.Functions.Names (K), Into.Functions.Name_Lens (K), Name)
         then
            Index := K;
            exit;
         end if;
      end loop;
      if Index = 0 then
         if Into.Functions.Count = Max_Functions then
            return;
         end if;
         Into.Functions.Count := Into.Functions.Count + 1;
         Index := Into.Functions.Count;
      end if;
      Into.Functions.Names (Index) := [others => ' '];
      Into.Functions.Name_Lens (Index) := Name'Length;
      for K in 1 .. Name'Length loop
         Into.Functions.Names (Index) (K) := Name (Name'First + (K - 1));
      end loop;
      Into.Functions.Handlers (Index) := Handler;
      Ok := True;
   end Add_Function;

   procedure Format_Entry
     (B      : Bundle;
      Root   : S.Text_Span;
      Span   : S.Text_Span;
      Args   : Argument_Array;
      Into   : out String;
      Length : out Natural;
      Errors : in out Error_State)
     with Pre => Into'First = 1;

   procedure Format_Entry
     (B      : Bundle;
      Root   : S.Text_Span;
      Span   : S.Text_Span;
      Args   : Argument_Array;
      Into   : out String;
      Length : out Natural;
      Errors : in out Error_State)
   is
      Ctx     : Context;
      Out_Buf : Sink;
      Valid   : Boolean;
   begin
      Into := [others => ' '];
      Length := 0;
      Ctx.Errors := Errors;
      Push (Ctx, Root);
      Render_Pattern_Span (B, Span, 1, Ctx, Args, Out_Buf, Valid);
      Pop (Ctx);
      Errors := Ctx.Errors;

      if Ctx.Aborted then
         if Into'Length >= 5 then
            Into (Into'First .. Into'First + 4) := "{???}";
            Length := 5;
         else
            Fluent.Errors.Report (Errors, Too_Large);
         end if;
         return;
      end if;

      if Out_Buf.Overflow then
         Fluent.Errors.Report (Errors, Too_Large);
      end if;

      if Out_Buf.Len > Into'Length then
         Fluent.Errors.Report (Errors, Too_Large);
         return;
      end if;
      for K in 1 .. Out_Buf.Len loop
         Into (K) := Out_Buf.Buf (K);
      end loop;
      Length := Out_Buf.Len;
   end Format_Entry;

   procedure Format
     (B      : Bundle;
      Id     : String;
      Args   : Argument_Array;
      Into   : out String;
      Length : out Natural;
      Errors : in out Error_State)
   is
      Index : Natural;
      Found : Boolean;
   begin
      Into := [others => ' '];
      Length := 0;
      Find (B, Id, False, Index, Found);
      if not Found then
         Fluent.Errors.Report (Errors, Unknown_Message);
         if Into'Length >= Id'Length + 2 then
            Into (Into'First) := '{';
            for K in 1 .. Id'Length loop
               Into (Into'First + K) := Id (Id'First + (K - 1));
            end loop;
            Into (Into'First + Id'Length + 1) := '}';
            Length := Id'Length + 2;
         end if;
         return;
      end if;
      if B.Entries (Index).Kind not in S.Message | S.Term then
         Fluent.Errors.Report (Errors, Unknown_Message);
         return;
      end if;
      if not S.Is_Present (B.Entries (Index).Value) then
         Fluent.Errors.Report (Errors, Missing_Value);
         if Into'Length >= 5 then
            Into (Into'First .. Into'First + 4) := "{???}";
            Length := 5;
         end if;
         return;
      end if;
      Format_Entry
        (B, B.Entries (Index).Value, B.Entries (Index).Value,
         Args, Into, Length, Errors);
   end Format;

   procedure Format_Attribute
     (B         : Bundle;
      Id        : String;
      Attribute : String;
      Args      : Argument_Array;
      Into      : out String;
      Length    : out Natural;
      Errors    : in out Error_State)
   is
      Index : Natural;
      Found : Boolean;
      Span  : S.Text_Span;
   begin
      Into := [others => ' '];
      Length := 0;
      Find (B, Id, False, Index, Found);
      if not Found then
         Fluent.Errors.Report (Errors, Unknown_Message);
         return;
      end if;
      Find_Attribute (B, Index, Attribute, Span, Found);
      if not Found then
         Fluent.Errors.Report (Errors, Unknown_Attribute);
         return;
      end if;
      Format_Entry (B, Span, Span, Args, Into, Length, Errors);
   end Format_Attribute;

end Fluent.Bundle;
