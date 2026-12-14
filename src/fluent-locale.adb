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

   --  10**K for the fraction-digit scale, as a case rather than a
   --  table: the postcondition gives callers the value bound the
   --  floating-point product needs, which an array lookup does not.
   function Power_Of_Ten (K : Natural) return Long_Long_Integer
     with Pre  => K <= Max_Fraction_Digits,
          Post => Power_Of_Ten'Result >= 1
            and then Power_Of_Ten'Result <= 1_000_000_000_000_000_000;

   function Power_Of_Ten (K : Natural) return Long_Long_Integer is
   begin
      case K is
         when 0  => return 1;
         when 1  => return 10;
         when 2  => return 100;
         when 3  => return 1_000;
         when 4  => return 10_000;
         when 5  => return 100_000;
         when 6  => return 1_000_000;
         when 7  => return 10_000_000;
         when 8  => return 100_000_000;
         when 9  => return 1_000_000_000;
         when 10 => return 10_000_000_000;
         when 11 => return 100_000_000_000;
         when 12 => return 1_000_000_000_000;
         when 13 => return 10_000_000_000_000;
         when 14 => return 100_000_000_000_000;
         when 15 => return 1_000_000_000_000_000;
         when 16 => return 10_000_000_000_000_000;
         when 17 => return 100_000_000_000_000_000;
         when 18 => return 1_000_000_000_000_000_000;
         when others => return 1;
      end case;
   end Power_Of_Ten;

   function Truncate_To_Integer (X : Long_Float) return Long_Long_Integer
     with Pre  => X >= 0.0 and then X <= 1.0E18,
          Post => Truncate_To_Integer'Result >= 0
            and then Truncate_To_Integer'Result
              <= 1_000_000_000_000_000_000
            and then Long_Float (Truncate_To_Integer'Result) >= 0.0
            and then Long_Float (Truncate_To_Integer'Result) <= 1.0E18;
   --  Ada converts a float to an integer by rounding to nearest; the
   --  split needs truncation, and the postcondition gives callers the
   --  bound the following subtraction needs.

   function Truncate_To_Integer (X : Long_Float) return Long_Long_Integer
   is
      R : Long_Long_Integer := Long_Long_Integer (X);
   begin
      if Long_Float (R) > X then
         R := R - 1;
      end if;
      return R;
   end Truncate_To_Integer;

   function Rounded_Scale
     (Frac : Long_Float; Scale : Long_Long_Integer)
      return Long_Long_Integer
     with Pre  => Frac >= 0.0 and then Frac < 1.0
       and then Scale >= 1
       and then Scale <= 1_000_000_000_000_000_000,
          Post => Rounded_Scale'Result >= 0
            and then Rounded_Scale'Result <= Scale;
   --  Isolated so the float-to-integer conversion's lower bound is a
   --  local fact: the fraction is in [0, 1) and the scale is positive,
   --  so the rounded product is in [0, Scale].

   function Rounded_Scale
     (Frac : Long_Float; Scale : Long_Long_Integer)
      return Long_Long_Integer
   is
      R : constant Long_Float :=
        Long_Float'Rounding (Frac * Long_Float (Scale));
   begin
      if R < 0.0 then
         return 0;
      end if;
      if R > Long_Float (Scale) then
         return Scale;
      end if;
      pragma Assert (R >= 0.0);
      pragma Assert (R <= Long_Float (Scale));
      declare
         V : Long_Long_Integer := Long_Long_Integer (R);
      begin
         if V > Scale then
            V := Scale;
         end if;
         if V < 0 then
            V := 0;
         end if;
         return V;
      end;
   end Rounded_Scale;

   procedure Format_Number
     (Tag     : Locale_Tag;
      Value   : Long_Float;
      Options : Number_Options;
      Into    : out String;
      Length  : out Natural;
      Ok      : out Boolean)
   is
      pragma Unreferenced (Tag);
      Eff_Min : constant Natural := Options.Minimum_Fraction_Digits;
      Eff_Max : constant Natural := Options.Maximum_Fraction_Digits;
      Abs_Value   : Long_Float;
      Int_Part    : Long_Long_Integer;
      Frac        : Long_Float;
      Frac_Scaled : Long_Long_Integer;
      Scale       : Long_Long_Integer;
      Pos         : Natural := 0;
      Wrote_Any   : Boolean := True;

      procedure Put (C : Character)
        with Pre  => Pos <= Into'Length and then Into'First = 1,
             Post => Pos <= Into'Length;

      procedure Put (C : Character) is
      begin
         if Pos < Into'Length then
            Pos := Pos + 1;
            Into (Pos) := C;
         else
            Wrote_Any := False;
         end if;
      end Put;

   begin
      --  `out` must be fully initialized on every path in SPARK; the
      --  caller only consumes Into (1 .. Length).
      Into := [others => ' '];
      Length := 0;
      Ok := False;

      --  NaN and values beyond the documented decimal range are outside
      --  the pure-Ada surface here; the caller turns a refusal into a
      --  RangeError. 10**18 keeps the integer part inside a 64-bit
      --  integer with headroom.
      if Value /= Value then
         return;
      end if;
      Abs_Value := abs Value;
      --  The sign guard states what `abs` guarantees; without it the
      --  float-to-integer conversion below has no provable lower bound.
      if Abs_Value < 0.0 then
         return;
      end if;
      if Abs_Value > 1.0E18 then
         return;
      end if;

      Int_Part := Truncate_To_Integer (Abs_Value);
      pragma Assert (Abs_Value <= 1.0E18);
      pragma Assert (Long_Float (Int_Part) >= 0.0);
      pragma Assert (Long_Float (Int_Part) <= 1.0E18);
      Frac := Abs_Value - Long_Float (Int_Part);
      --  Truncation is exact and never exceeds the value, so Frac is in
      --  [0, 1). The guards state that fact to the prover instead of
      --  asking it to re-derive a floating-point inequality.
      if Frac < 0.0 then
         Frac := 0.0;
      end if;
      if Frac >= 1.0 then
         Frac := 0.0;
      end if;

      --  Round the fraction to Eff_Max digits once, in floating point
      --  (half away from zero, the Intl default), then work in integer
      --  digits. Scaling after the integer split keeps the product
      --  below 10**18 even for 18 fraction digits.
      Scale := Power_Of_Ten (Eff_Max);
      Frac_Scaled := Rounded_Scale (Frac, Scale);
      if Frac_Scaled = Scale then
         Int_Part := Int_Part + 1;
         Frac_Scaled := 0;
      end if;

      --  `Copy_Sign` has no Why3 counterpart (the prover crashes on
      --  it), so a negative zero formats as "0". No upstream case
      --  exercises -0.
      if Value < 0.0 then
         Put ('-');
      end if;

      --  Integer digits, most significant first, with grouping and the
      --  minimum-integer-digit padding Intl applies.
      declare
         Digit_Buf : String (1 .. Max_Integer_Digits) := [others => '0'];
         Count  : Natural;
         Rest   : Long_Long_Integer := Int_Part;
         Total  : Natural;
      begin
         --  10**18 has 19 digits and the buffer holds 21, so the fixed
         --  bound is always enough; the exit handles small values.
         for D in 1 .. Max_Integer_Digits - 1 loop
            Digit_Buf (D) :=
              Character'Val
                (Character'Pos ('0') + Natural (Rest mod 10));
            Count := D;
            Rest := Rest / 10;
            exit when Rest = 0;
         end loop;
         Total :=
           (if Count >= Options.Minimum_Integer_Digits
            then Count
            else Options.Minimum_Integer_Digits);
         for I in reverse 1 .. Total loop
            pragma Loop_Invariant (I <= Total);
            pragma Loop_Invariant (Pos <= Into'Length);
            if I <= Count then
               Put (Digit_Buf (I));
            else
               Put ('0');
            end if;
            if Options.Use_Grouping
              and then I > 1
              and then (I - 1) mod 3 = 0
            then
               Put (',');
            end if;
         end loop;
      end;

      --  Fraction digits, padded to Eff_Max, trailing zeros trimmed but
      --  never below Eff_Min.
      if Eff_Max > 0 then
         declare
            Frac_Buf : String (1 .. Max_Fraction_Digits) := [others => '0'];
            Rest   : Long_Long_Integer := Frac_Scaled;
            Last   : Natural := Eff_Max;
         begin
            for K in reverse 1 .. Eff_Max loop
               pragma Loop_Invariant (K <= Max_Fraction_Digits);
               Frac_Buf (K) :=
                 Character'Val
                   (Character'Pos ('0') + Natural (Rest mod 10));
               Rest := Rest / 10;
            end loop;
            while Last > Eff_Min and then Frac_Buf (Last) = '0' loop
               pragma Loop_Invariant (Last <= Eff_Max);
               pragma Loop_Variant (Decreases => Last);
               Last := Last - 1;
            end loop;
            if Last > 0 then
               Put ('.');
               for K in 1 .. Last loop
                  pragma Loop_Invariant (Pos <= Into'Length);
                  Put (Frac_Buf (K));
               end loop;
            end if;
         end;
      end if;

      Length := Pos;
      Ok := Wrote_Any;
   end Format_Number;

end Fluent.Locale;
