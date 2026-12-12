--  Copyright 2026 Ryan
--  SPDX-License-Identifier: Apache-2.0

package body Fluent.Locale
  with SPARK_Mode => On
is

   function Make_Tag (Text : String) return Locale_Tag
   is
      Result : Locale_Tag;
      Len    : constant Natural := Natural'Min (Text'Length, Max_Locale_Tag_Length);
   begin
      Result.Len := Len;
      for K in 1 .. Len loop
         pragma Loop_Invariant (Len <= Max_Locale_Tag_Length);
         pragma Loop_Invariant (Result.Len = Len);
         pragma Loop_Invariant (Text'First <= Positive'Last - Max_Locale_Tag_Length);
         Result.Text (K) := Text (Text'First + (K - 1));
      end loop;
      return Result;
   end Make_Tag;

   function Tags_Equal (A, B : Locale_Tag) return Boolean
   is
   begin
      if A.Len /= B.Len then
         return False;
      end if;
      for I in 1 .. A.Len loop
         pragma Loop_Invariant (I <= A.Len);
         if A.Text (I) /= B.Text (I) then
            return False;
         end if;
      end loop;
      return True;
   end Tags_Equal;

   function Plural_Of (Tag : Locale_Tag; N : Long_Long_Integer)
     return Plural_Category
   is
      pragma Unreferenced (Tag);
   begin
      --  M0 English-only fallback: one vs other. Documented as incomplete
      --  in SPECIFICATION.md; M3 adds per-locale CLDR tables.
      if N = 1 or N = -1 then
         return One;
      else
         return Other;
      end if;
   end Plural_Of;

   function Plural_Of_Number (Tag : Locale_Tag; N : Long_Float)
     return Plural_Category
   is
      pragma Unreferenced (Tag);
   begin
      --  English-only until M3a vendors the CLDR rules.
      if N = 1.0 then
         return One;
      else
         return Other;
      end if;
   end Plural_Of_Number;

   procedure Format_Number
     (Tag     : Locale_Tag;
      Value   : Long_Float;
      Options : Number_Options;
      Into    : out String;
      Length  : out Natural;
      Ok      : out Boolean)
   is
      pragma Unreferenced (Tag);
      --  M2a is the en-US default shape only: digits, grouping by
      --  three, and at most Maximum_Fraction_Digits after the point.
      --  M2b widens the option surface; M3a makes this locale-aware.
      Max_Digits : constant Natural := Options.Maximum_Fraction_Digits;
      Scale      : Long_Long_Integer := 1;
      Abs_Value  : Long_Float;
      Scaled     : Long_Long_Integer;
      Int_Part   : Long_Long_Integer;
      Frac       : Long_Long_Integer;
      Pos        : Natural := 0;
      Wrote_Any  : Boolean := True;

      procedure Put (C : Character) is
      begin
         if Pos = Into'Length then
            Wrote_Any := False;
         else
            Pos := Pos + 1;
            Into (Pos) := C;
         end if;
      end Put;

   begin
      --  `out` must be fully initialized on every path in SPARK; the
      --  caller only consumes Into (1 .. Length).
      Into := [others => ' '];
      Length := 0;
      Ok := False;

      --  NaN and infinities are outside the pure-Ada surface here; the
      --  caller turns a refusal into a RangeError.
      if Value /= Value then
         return;
      end if;

      for K in 1 .. Max_Digits loop
         pragma Loop_Invariant (Scale <= 1_000_000_000_000_000);
         Scale := Scale * 10;
      end loop;

      Abs_Value := abs Value;
      if Abs_Value > Long_Float (Long_Long_Integer'Last / 2) / Long_Float (Scale)
      then
         return;
      end if;

      Scaled := Long_Long_Integer
        (Long_Float'Rounding (Abs_Value * Long_Float (Scale)));
      Int_Part := Scaled / Scale;
      Frac := Scaled mod Scale;

      --  `Copy_Sign` has no Why3 counterpart (the prover crashes on
      --  it), so a negative zero formats as "0". No upstream case
      --  exercises -0.
      if Value < 0.0 then
         Put ('-');
      end if;

      --  Integer digits, most significant first, with grouping.
      declare
         Digit_Buf : String (1 .. 20) := [others => '0'];
         Count  : Natural := 0;
         Rest   : Long_Long_Integer := Int_Part;
      begin
         loop
            pragma Loop_Invariant (Count < 20);
            Count := Count + 1;
            Digit_Buf (Count) :=
              Character'Val
                (Character'Pos ('0') + Natural (Rest mod 10));
            Rest := Rest / 10;
            exit when Rest = 0;
         end loop;
         for I in reverse 1 .. Count loop
            Put (Digit_Buf (I));
            if Options.Use_Grouping
              and then I > 1
              and then (I - 1) mod 3 = 0
            then
               Put (',');
            end if;
         end loop;
      end;

      --  Fraction digits, padded to Max_Digits, trailing zeros
      --  trimmed but never below Minimum_Fraction_Digits.
      if Max_Digits > 0 then
         declare
            Digit_Buf : String (1 .. 15) := [others => '0'];
            Rest   : Long_Long_Integer := Frac;
            Last   : Natural := Max_Digits;
         begin
            for K in reverse 1 .. Max_Digits loop
               pragma Loop_Invariant (K <= 15);
               Digit_Buf (K) :=
                 Character'Val
                   (Character'Pos ('0') + Natural (Rest mod 10));
               Rest := Rest / 10;
            end loop;
            while Last > Options.Minimum_Fraction_Digits
              and then Digit_Buf (Last) = '0'
            loop
               pragma Loop_Variant (Decreases => Last);
               Last := Last - 1;
            end loop;
            if Last > 0 then
               Put ('.');
               for K in 1 .. Last loop
                  Put (Digit_Buf (K));
               end loop;
            end if;
         end;
      end if;

      Length := Pos;
      Ok := Wrote_Any;
   end Format_Number;

end Fluent.Locale;
