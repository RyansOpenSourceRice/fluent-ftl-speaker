--  Copyright 2026 Ryan
--  SPDX-License-Identifier: Apache-2.0

with AUnit;
with AUnit.Assertions;
with AUnit.Test_Cases;
with Fluent.Locale;
with Fluent.Resource;
with Fluent.Syntax;

package body Test_Units is

   type Case_Type is new AUnit.Test_Cases.Test_Case with null record;

   overriding procedure Register_Tests (T : in out Case_Type);

   overriding function Name (T : Case_Type) return AUnit.Message_String;

   procedure Check_Entry_Counting
     (T : in out AUnit.Test_Cases.Test_Case'Class);

   procedure Check_Crlf_Helper
     (T : in out AUnit.Test_Cases.Test_Case'Class);

   procedure Check_Locale_Tags
     (T : in out AUnit.Test_Cases.Test_Case'Class);

   procedure Check_Plural_Fallback
     (T : in out AUnit.Test_Cases.Test_Case'Class);

   procedure Check_Empty_Chain
     (T : in out AUnit.Test_Cases.Test_Case'Class);

   overriding procedure Register_Tests (T : in out Case_Type) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Check_Entry_Counting'Access, "entry counting");
      Register_Routine (T, Check_Crlf_Helper'Access, "CRLF helper");
      Register_Routine (T, Check_Locale_Tags'Access, "locale tags");
      Register_Routine (T, Check_Plural_Fallback'Access, "plural fallback");
      Register_Routine (T, Check_Empty_Chain'Access, "empty chain");
   end Register_Tests;

   overriding function Name (T : Case_Type) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return new String'("units");
   end Name;

   procedure Check_Entry_Counting
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use AUnit.Assertions;
      Two : constant String :=
        "hello = Hi" & ASCII.LF & "bye = Bye" & ASCII.LF;
   begin
      Assert (Fluent.Syntax.Count_Entries ("") = 0,
              "empty source has no entries");
      Assert (Fluent.Syntax.Count_Entries (Two) = 2,
              "two message lines count as two entries");
   end Check_Entry_Counting;

   procedure Check_Crlf_Helper
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use AUnit.Assertions;
      Source : constant String := "a" & ASCII.LF;
   begin
      Assert (not Fluent.Syntax.Has_Cr_At_End_Of_Line (Source, 1),
              "LF-only line has no CR before the break");
   end Check_Crlf_Helper;

   procedure Check_Locale_Tags
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use AUnit.Assertions;
      En : constant Fluent.Locale.Locale_Tag :=
        Fluent.Locale.Make_Tag ("en-US");
      Fr : constant Fluent.Locale.Locale_Tag :=
        Fluent.Locale.Make_Tag ("fr");
   begin
      Assert (En.Len = 5, "en-US has five characters");
      Assert (not Fluent.Locale.Tags_Equal (En, Fr),
              "en-US and fr are different tags");
   end Check_Locale_Tags;

   procedure Check_Plural_Fallback
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use AUnit.Assertions;
      use Fluent.Locale;
      En : constant Fluent.Locale.Locale_Tag :=
        Fluent.Locale.Make_Tag ("en-US");
   begin
      Assert (Fluent.Locale.Plural_Of (En, 1) = Fluent.Locale.One,
              "English one for 1");
      Assert (Fluent.Locale.Plural_Of (En, 2) = Fluent.Locale.Other,
              "English other for 2");
   end Check_Plural_Fallback;

   procedure Check_Empty_Chain
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      use AUnit.Assertions;
      En    : constant Fluent.Locale.Locale_Tag :=
        Fluent.Locale.Make_Tag ("en-US");
      Chain : constant Fluent.Resource.Fallback_Chain :=
        Fluent.Resource.Empty_Chain;
   begin
      Assert (Fluent.Resource.Best_Match (Chain, En) = 0,
              "empty chain matches nothing");
   end Check_Empty_Chain;

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
      S : constant AUnit.Test_Suites.Access_Test_Suite :=
        AUnit.Test_Suites.New_Suite;
   begin
      AUnit.Test_Suites.Add_Test (S, new Case_Type);
      return S;
   end Suite;

end Test_Units;
