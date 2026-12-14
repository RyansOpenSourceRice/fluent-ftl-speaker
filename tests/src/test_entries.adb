--  Copyright 2026 Ryan
--  SPDX-License-Identifier: Apache-2.0

with Ada.Streams;
with Ada.Streams.Stream_IO;
with AUnit;
with AUnit.Assertions;
with AUnit.Test_Cases;
with Fixture_Expectations;
with Fluent.Pattern;
with Fluent.Syntax;

package body Test_Entries is

   type Case_Type is new AUnit.Test_Cases.Test_Case with null record;

   overriding procedure Register_Tests (T : in out Case_Type);

   overriding function Name (T : Case_Type) return AUnit.Message_String;

   procedure Check_Fixtures
     (T : in out AUnit.Test_Cases.Test_Case'Class);

   overriding procedure Register_Tests (T : in out Case_Type) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Check_Fixtures'Access, "fixture entries");
   end Register_Tests;

   overriding function Name (T : Case_Type) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return new String'("entries");
   end Name;

   function Kind_Image (K : Fluent.Syntax.Entry_Kind) return String is
   begin
      case K is
         when Fluent.Syntax.Message          => return "Message";
         when Fluent.Syntax.Term             => return "Term";
         when Fluent.Syntax.Comment          => return "Comment";
         when Fluent.Syntax.Group_Comment    => return "GroupComment";
         when Fluent.Syntax.Resource_Comment => return "ResourceComment";
         when Fluent.Syntax.Blank            => return "Blank";
         when Fluent.Syntax.Junk             => return "Junk";
      end case;
   end Kind_Image;

   procedure Check_Fixture (Index : Positive) is
      use AUnit.Assertions;
      use Fluent.Syntax;

      Name : constant String :=
        Fixture_Expectations.Fixture_Name (Index);
      Path : constant String := "tests/fixtures/" & Name & ".ftl";
      F    : Ada.Streams.Stream_IO.File_Type;
      File_Size : Natural;
   begin
      Ada.Streams.Stream_IO.Open (F, Ada.Streams.Stream_IO.In_File, Path);
      File_Size := Natural (Ada.Streams.Stream_IO.Size (F));
      Assert (File_Size <= Max_Source_Length,
              Name & ": fixture larger than Max_Source_Length");

      declare
         Buf     : String (1 .. Natural'Max (File_Size, 1));
         Entries : Entry_Array (1 .. Max_Entries);
         Count   : Natural := 0;
         Junks   : Natural := 0;
      begin
         if File_Size > 0 then
            declare
               Data : Ada.Streams.Stream_Element_Array
                 (1 .. Ada.Streams.Stream_Element_Offset (File_Size));
               Last : Ada.Streams.Stream_Element_Offset;
            begin
               Ada.Streams.Stream_IO.Read (F, Data, Last);
               for K in 1 .. File_Size loop
                  Buf (K) :=
                    Character'Val
                      (Data (Ada.Streams.Stream_Element_Offset (K)));
               end loop;
            end;
         end if;
         Ada.Streams.Stream_IO.Close (F);

         --  Validating first makes entry boundaries exact for patterns
         --  that turn their entry into Junk, so all fixtures are checked
         --  (the M1a driver deferred those 18 to the M1b dump).
         Parse_Resource (Buf (1 .. File_Size), Entries, Count, Junks);
         Fluent.Pattern.Validate_Resource
           (Buf (1 .. File_Size), Entries, Count);

         Assert
           (Count = Fixture_Expectations.Fixture_Length (Index),
            Name & ": entry count" & Count'Image & " /= expected"
            & Fixture_Expectations.Fixture_Length (Index)'Image);

         for K in 1 .. Count loop
            Assert
              (Entries (K).Kind = Fixture_Expectations.Fixture_Kind (Index, K),
               Name & ": entry" & K'Image & " kind "
               & Kind_Image (Entries (K).Kind) & " /= expected "
               & Kind_Image (Fixture_Expectations.Fixture_Kind (Index, K)));

            declare
               Want : constant String :=
                 Fixture_Expectations.Fixture_Id (Index, K);
            begin
               if (Entries (K).Kind = Message or else Entries (K).Kind = Term)
                 and then Want /= ""
               then
                  declare
                     Len : constant Natural := Entries (K).Id_Len;
                     Got : String (1 .. Len);
                  begin
                     for C in 1 .. Len loop
                        Got (C) := Entries (K).Id (C);
                     end loop;
                     Assert (Got = Want,
                             Name & ": entry" & K'Image & " id """ & Got
                             & """ /= """ & Want & """");
                  end;
               end if;
            end;
         end loop;
      end;
   end Check_Fixture;

   procedure Check_Fixtures
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
   begin
      for I in 1 .. Fixture_Expectations.Fixture_Count loop
         Check_Fixture (I);
      end loop;
   end Check_Fixtures;

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
      S : constant AUnit.Test_Suites.Access_Test_Suite :=
        AUnit.Test_Suites.New_Suite;
   begin
      AUnit.Test_Suites.Add_Test (S, new Case_Type);
      return S;
   end Suite;

end Test_Entries;
