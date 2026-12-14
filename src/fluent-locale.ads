--  Copyright 2026 Ryan
--  SPDX-License-Identifier: Apache-2.0
--
--  Fluent.Locale — locale-services interface (ECMA-402 surface, pure Ada).
--  No ICU4C/host FFI: plural categories and number/date formatting are
--  implemented against a vendored CLDR subset in later milestones.
--  M0 exposes the interface + English-only fallback so the resolver
--  never pretends ASCII formatting is full internationalization.

package Fluent.Locale
  with SPARK_Mode => On
is

   Max_Locale_Tag_Length : constant := 32;
   subtype Locale_Tag_Length is Natural range 0 .. Max_Locale_Tag_Length;
   type Locale_Tag_Text is array (1 .. Max_Locale_Tag_Length) of Character;

   type Locale_Tag is record
      Text : Locale_Tag_Text := [others => ' '];
      Len  : Locale_Tag_Length := 0;
   end record;

   function Make_Tag (Text : String) return Locale_Tag
     with Pre => Text'Length <= Max_Locale_Tag_Length
       and then Text'First <= Positive'Last - Max_Locale_Tag_Length;

   --  CLDR plural categories used by Fluent select expressions.
   type Plural_Category is (Zero, One, Two, Few, Many, Other);

   --  Minimal English-only plural rule (M0 fallback). Full CLDR tables
   --  land in M3 behind this same function contract.
   function Plural_Of (Tag : Locale_Tag; N : Long_Long_Integer)
     return Plural_Category;

   --  Same rule for a real value: the reference resolver selects on the
   --  numeric value, so 1.0 is One under en-US and 1.5 is Other.
   function Plural_Of_Number (Tag : Locale_Tag; N : Long_Float)
     return Plural_Category;

   function Tags_Equal (A, B : Locale_Tag) return Boolean;

   --  Number formatting (M2b: the ECMA-402 decimal subset).
   --
   --  `Format_Number` writes ASCII bytes: a sign, grouped integer
   --  digits, a locale decimal separator, and fraction digits rounded
   --  half away from zero (the Intl default) and padded to at least
   --  `Minimum_Fraction_Digits`. `Ok` is False when the value is not
   --  finite or is outside the range this pure-Ada formatter represents
   --  (the caller reports that as a RangeError); `Length` is then 0.
   --
   --  Significant digits, currency and unit styles are deliberately not
   --  modelled here: in the reference they belong to the caller-side
   --  `Intl.NumberFormat` option bag, not to the FTL `NUMBER()` surface
   --  (whose allowed list the formatter does not see). They remain a
   --  host-text concern; see SPECIFICATION.md.
   Max_Fraction_Digits : constant := 18;
   Max_Integer_Digits  : constant := 21;

   type Number_Options is record
      Use_Grouping : Boolean := True;
      --  At least one integer digit; Intl allows 1 .. 21.
      Minimum_Integer_Digits : Natural range 0 .. Max_Integer_Digits := 1;
      Minimum_Fraction_Digits : Natural range 0 .. Max_Fraction_Digits := 0;
      Maximum_Fraction_Digits : Natural range 0 .. Max_Fraction_Digits := 3;
   end record;

   function Default_Number_Options return Number_Options is
     ((Use_Grouping => True,
       Minimum_Integer_Digits => 1,
       Minimum_Fraction_Digits => 0,
       Maximum_Fraction_Digits => 3));

   procedure Format_Number
     (Tag     : Locale_Tag;
      Value   : Long_Float;
      Options : Number_Options;
      Into    : out String;
      Length  : out Natural;
      Ok      : out Boolean)
     with Pre => Into'First = 1
       and then Options.Minimum_Fraction_Digits
         <= Options.Maximum_Fraction_Digits,
          Post => Length <= Into'Length;

end Fluent.Locale;
