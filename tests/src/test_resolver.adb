--  Copyright 2026 Ryan
--  SPDX-License-Identifier: Apache-2.0

with AUnit;
with AUnit.Assertions;
with AUnit.Test_Cases;
with Fluent.Bundle;
with Fluent.Errors;
with Fluent.Locale;
with Fluent.Pattern;
with Fluent.Syntax;

package body Test_Resolver is

   use Fluent.Bundle;
   use Fluent.Syntax;
   use Fluent.Errors;

   Tag : constant Fluent.Locale.Locale_Tag :=
     Fluent.Locale.Make_Tag ("en-US");

   No_Args : constant Argument_Array (1 .. 0) := (others => <>);

   ------------------------------------------------------------------
   --  Harness
   ------------------------------------------------------------------

   procedure Load
     (Source    : String;
      B         : out Bundle;
      Isolating : Boolean := False)
   is
      Entries : Entry_Array (1 .. Fluent.Syntax.Max_Entries);
      Count   : Natural := 0;
      Junks   : Natural := 0;
      Status  : Create_Status;
   begin
      Parse_Resource (Source, Entries, Count, Junks);
      Fluent.Pattern.Validate_Resource (Source, Entries, Count);
      Create (Tag, Source, Entries, Count, B, Status);
      AUnit.Assertions.Assert (Status = Ok, "bundle creation failed");
      Set_Isolating (B, Isolating);
   end Load;

   procedure Expect
     (B           : Bundle;
      Id          : String;
      Args        : Argument_Array;
      Want        : String;
      Want_Errors : Natural;
      Name        : String)
   is
      Buf  : String (1 .. Max_Output);
      Len  : Natural;
      Errs : Error_State;
   begin
      Clear (Errs);
      Format (B, Id, Args, Buf, Len, Errs);
      AUnit.Assertions.Assert
        (Buf (1 .. Len) = Want,
         Name & ": got """ & Buf (1 .. Len) & """ want """ & Want & """");
      AUnit.Assertions.Assert
        (Errs.Count = Want_Errors,
         Name & ": errors" & Errs.Count'Image & " want"
         & Want_Errors'Image);
   end Expect;

   procedure Expect
     (B           : Bundle;
      Id          : String;
      Want        : String;
      Want_Errors : Natural;
      Name        : String)
   is
   begin
      Expect (B, Id, No_Args, Want, Want_Errors, Name);
   end Expect;

   procedure Expect_Attribute
     (B           : Bundle;
      Id          : String;
      Attribute   : String;
      Args        : Argument_Array;
      Want        : String;
      Want_Errors : Natural;
      Name        : String)
   is
      Buf  : String (1 .. Max_Output);
      Len  : Natural;
      Errs : Error_State;
   begin
      Clear (Errs);
      Format_Attribute (B, Id, Attribute, Args, Buf, Len, Errs);
      AUnit.Assertions.Assert
        (Buf (1 .. Len) = Want,
         Name & ": got """ & Buf (1 .. Len) & """ want """ & Want & """");
      AUnit.Assertions.Assert
        (Errs.Count = Want_Errors,
         Name & ": errors" & Errs.Count'Image & " want"
         & Want_Errors'Image);
   end Expect_Attribute;

   procedure Expect_First_Error
     (B : Bundle; Id : String; Args : Argument_Array;
      Kind : Error_Kind; Name : String)
   is
      Buf  : String (1 .. Max_Output);
      Len  : Natural;
      Errs : Error_State;
   begin
      Clear (Errs);
      Format (B, Id, Args, Buf, Len, Errs);
      AUnit.Assertions.Assert (Errs.Count > 0, Name & ": no error reported");
      AUnit.Assertions.Assert
        (Errs.Items (1).Kind = Kind, Name & ": first error mismatch");
   end Expect_First_Error;

   function Text_Arg (Name, Text : String) return Argument is
      Result : Argument;
   begin
      Result.Name_Len := Name'Length;
      for K in 1 .. Name'Length loop
         Result.Name (K) := Name (Name'First + (K - 1));
      end loop;
      Result.Item := Make_Text (Text);
      return Result;
   end Text_Arg;

   ------------------------------------------------------------------
   --  patterns_test.js
   ------------------------------------------------------------------

   procedure Check_Patterns
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      B : Bundle;
   begin
      Load ("foo = Foo" & ASCII.LF, B);
      Expect (B, "foo", "Foo", 0, "simple value");

      Load ("foo = Foo" & ASCII.LF
            & "-bar = Bar" & ASCII.LF & ASCII.LF
            & "ref-message = { foo }" & ASCII.LF
            & "ref-term = { -bar }" & ASCII.LF & ASCII.LF
            & "ref-missing-message = { missing }" & ASCII.LF
            & "ref-missing-term = { -missing }" & ASCII.LF, B);
      Expect (B, "ref-message", "Foo", 0, "resolve message reference");
      Expect (B, "ref-term", "Bar", 0, "resolve term reference");
      Expect (B, "ref-missing-message", "{missing}", 1,
              "missing message reference");
      Expect (B, "ref-missing-term", "{-missing}", 1,
              "missing term reference");
      Expect_First_Error (B, "ref-missing-message", No_Args,
                          Unknown_Message, "missing message kind");
      Expect_First_Error (B, "ref-missing-term", No_Args,
                          Unknown_Term, "missing term kind");

      Load ("foo =" & ASCII.LF
            & "    .attr = Foo Attr" & ASCII.LF
            & "bar = { foo } Bar" & ASCII.LF, B);
      Expect (B, "foo", "{???}", 1, "null value");
      Expect (B, "bar", "{foo} Bar", 1, "reference to null value");

      Load ("foo = { bar }" & ASCII.LF & "bar = { foo }" & ASCII.LF, B);
      Expect (B, "foo", "{???}", 1, "cyclic reference");
      Expect_First_Error (B, "foo", No_Args, Cyclic_Reference,
                          "cyclic kind");

      Load ("foo = { foo }" & ASCII.LF, B);
      Expect (B, "foo", "{???}", 1, "cyclic self-reference");

      Load ("foo =" & ASCII.LF
            & "    { $sel ->" & ASCII.LF
            & "       *[a] { foo }" & ASCII.LF
            & "        [b] Bar" & ASCII.LF
            & "    }" & ASCII.LF, B);
      Expect (B, "foo", (1 => Text_Arg ("sel", "a")), "{???}", 1,
              "cyclic in a member");
      Expect (B, "foo", (1 => Text_Arg ("sel", "b")), "Bar", 0,
              "other member");

      Load ("-foo =" & ASCII.LF
            & "    { -bar.attr ->" & ASCII.LF
            & "       *[a] Foo" & ASCII.LF
            & "    }" & ASCII.LF
            & "-bar = Bar" & ASCII.LF
            & "    .attr = { -foo }" & ASCII.LF & ASCII.LF
            & "foo = { -foo }" & ASCII.LF, B);
      Expect (B, "foo", "Foo", 1, "cyclic reference in a selector");
   end Check_Patterns;

   ------------------------------------------------------------------
   --  values_ref_test.js
   ------------------------------------------------------------------

   procedure Check_Values_Ref
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      B : Bundle;
   begin
      Load
        ("key1 = Value 1" & ASCII.LF
         & "-key2 = { $sel ->" & ASCII.LF
         & "    [a] A2" & ASCII.LF
         & "   *[b] B2" & ASCII.LF
         & "}" & ASCII.LF
         & "key3 = Value { 3 }" & ASCII.LF
         & "-key4 = { $sel ->" & ASCII.LF
         & "    [a] A{ 4 }" & ASCII.LF
         & "   *[b] B{ 4 }" & ASCII.LF
         & "}" & ASCII.LF
         & "key5 =" & ASCII.LF
         & "    .a = A5" & ASCII.LF
         & "    .b = B5" & ASCII.LF & ASCII.LF
         & "ref1 = { key1 }" & ASCII.LF
         & "ref2 = { -key2 }" & ASCII.LF
         & "ref3 = { key3 }" & ASCII.LF
         & "ref4 = { -key4 }" & ASCII.LF
         & "ref5 = { key5 }" & ASCII.LF & ASCII.LF
         & "ref6 = { -key2(sel: ""a"") }" & ASCII.LF
         & "ref7 = { -key2(sel: ""b"") }" & ASCII.LF & ASCII.LF
         & "ref8 = { -key4(sel: ""a"") }" & ASCII.LF
         & "ref9 = { -key4(sel: ""b"") }" & ASCII.LF & ASCII.LF
         & "ref10 = { key5.a }" & ASCII.LF
         & "ref11 = { key5.b }" & ASCII.LF
         & "ref12 = { key5.c }" & ASCII.LF & ASCII.LF
         & "ref13 = { key6 }" & ASCII.LF
         & "ref14 = { key6.a }" & ASCII.LF & ASCII.LF
         & "ref15 = { -key6 }" & ASCII.LF
         & "ref16 = { -key6.a ->" & ASCII.LF
         & "   *[a] A" & ASCII.LF
         & "}" & ASCII.LF, B);

      Expect (B, "ref1", "Value 1", 0, "references the value");
      Expect (B, "ref2", "B2", 0, "references the default variant");
      Expect (B, "ref3", "Value 3", 0, "value as a pattern");
      Expect (B, "ref4", "B4", 0, "default variant as a pattern");
      Expect (B, "ref5", "{key5}", 1, "no value falls back to id");
      Expect (B, "ref6", "A2", 0, "references the variants (a)");
      Expect (B, "ref7", "B2", 0, "references the variants (b)");
      Expect (B, "ref8", "A4", 0, "variant patterns (a)");
      Expect (B, "ref9", "B4", 0, "variant patterns (b)");
      Expect (B, "ref10", "A5", 0, "references attribute a");
      Expect (B, "ref11", "B5", 0, "references attribute b");
      Expect (B, "ref12", "{key5.c}", 1, "missing attribute");
      Expect (B, "ref13", "{key6}", 1, "missing message");
      Expect (B, "ref14", "{key6}", 1, "missing message attribute");
      Expect (B, "ref15", "{-key6}", 1, "missing term");
      Expect (B, "ref16", "A", 1, "missing term attribute selector");
   end Check_Values_Ref;

   ------------------------------------------------------------------
   --  values_format_test.js
   ------------------------------------------------------------------

   procedure Check_Values_Format
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      B : Bundle;
   begin
      Load
        ("key1 = Value 1" & ASCII.LF
         & "key2 = { $sel ->" & ASCII.LF
         & "    [a] A2" & ASCII.LF
         & "   *[b] B2" & ASCII.LF
         & "}" & ASCII.LF
         & "key3 = Value { 3 }" & ASCII.LF
         & "key4 = { $sel ->" & ASCII.LF
         & "    [a] A{ 4 }" & ASCII.LF
         & "   *[b] B{ 4 }" & ASCII.LF
         & "}" & ASCII.LF
         & "key5 =" & ASCII.LF
         & "    .a = A5" & ASCII.LF
         & "    .b = B5" & ASCII.LF, B);

      Expect (B, "key1", "Value 1", 0, "returns the value");
      Expect (B, "key2", "B2", 1, "returns the default variant");
      Expect (B, "key3", "Value 3", 0, "pattern value");
      Expect (B, "key4", "B4", 1, "default variant pattern");
      Expect (B, "key5", "{???}", 1, "null value");
      Expect_Attribute (B, "key5", "a", No_Args, "A5", 0,
                        "attribute a directly");
      Expect_Attribute (B, "key5", "b", No_Args, "B5", 0,
                        "attribute b directly");
   end Check_Values_Format;

   ------------------------------------------------------------------
   --  attributes_test.js
   ------------------------------------------------------------------

   procedure Check_Attributes
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      B : Bundle;
   begin
      Load
        ("foo = Foo" & ASCII.LF
         & "bar = Bar" & ASCII.LF
         & "    .attr = Bar Attribute" & ASCII.LF
         & "baz = { foo } Baz" & ASCII.LF
         & "qux = { foo } Qux" & ASCII.LF
         & "    .attr = Qux Attribute" & ASCII.LF & ASCII.LF
         & "ref-foo = { foo.missing }" & ASCII.LF
         & "ref-bar = { bar.missing }" & ASCII.LF
         & "ref-baz = { baz.missing }" & ASCII.LF
         & "ref-qux = { qux.missing }" & ASCII.LF, B);
      Expect (B, "ref-foo", "{foo.missing}", 1, "missing attr (string)");
      Expect (B, "ref-bar", "{bar.missing}", 1, "missing attr (attrs)");
      Expect (B, "ref-baz", "{baz.missing}", 1, "missing attr (pattern)");
      Expect (B, "ref-qux", "{qux.missing}", 1, "missing attr (pattern+)");

      Load
        ("foo = Foo" & ASCII.LF
         & "    .attr = Foo Attribute" & ASCII.LF
         & "bar = { foo } Bar" & ASCII.LF
         & "    .attr = Bar Attribute" & ASCII.LF & ASCII.LF
         & "ref-foo = { foo.attr }" & ASCII.LF
         & "ref-bar = { bar.attr }" & ASCII.LF, B);
      Expect (B, "ref-foo", "Foo Attribute", 0, "string attr reference");
      Expect_Attribute (B, "foo", "attr", No_Args, "Foo Attribute", 0,
                        "string attr direct");
      Expect (B, "ref-bar", "Bar Attribute", 0, "pattern attr reference");
      Expect_Attribute (B, "bar", "attr", No_Args, "Bar Attribute", 0,
                        "pattern attr direct");

      Load
        ("foo = Foo" & ASCII.LF
         & "bar = Bar" & ASCII.LF
         & "    .attr = { foo } Attribute" & ASCII.LF
         & "baz = { foo } Baz" & ASCII.LF
         & "    .attr = { foo } Attribute" & ASCII.LF
         & "qux = Qux" & ASCII.LF
         & "    .attr = { qux } Attribute" & ASCII.LF & ASCII.LF
         & "ref-bar = { bar.attr }" & ASCII.LF
         & "ref-baz = { baz.attr }" & ASCII.LF
         & "ref-qux = { qux.attr }" & ASCII.LF, B);
      Expect (B, "ref-bar", "Foo Attribute", 0, "attr ref (string value)");
      Expect_Attribute (B, "bar", "attr", No_Args, "Foo Attribute", 0,
                        "attr direct (string value)");
      Expect (B, "ref-baz", "Foo Attribute", 0, "attr ref (simple pattern)");
      Expect_Attribute (B, "baz", "attr", No_Args, "Foo Attribute", 0,
                        "attr direct (simple pattern)");
      Expect (B, "ref-qux", "Qux Attribute", 0, "self-reference attr");
      Expect_Attribute (B, "qux", "attr", No_Args, "Qux Attribute", 0,
                        "self-reference attr direct");

      Load
        ("foo = Foo" & ASCII.LF
         & "    .attr = { ""a"" ->" & ASCII.LF
         & "                [a] A" & ASCII.LF
         & "               *[b] B" & ASCII.LF
         & "            }" & ASCII.LF & ASCII.LF
         & "ref-foo = { foo.attr }" & ASCII.LF, B);
      Expect (B, "ref-foo", "A", 0, "select in attribute");
      Expect_Attribute (B, "foo", "attr", No_Args, "A", 0,
                        "select in attribute direct");
   end Check_Attributes;

   ------------------------------------------------------------------
   --  Extra helpers
   ------------------------------------------------------------------

   function Number_Arg
     (Name : String; N : Long_Float; Min_Fraction : Natural := 0)
      return Argument
   is
      Result : Argument;
   begin
      Result.Name_Len := Name'Length;
      for K in 1 .. Name'Length loop
         Result.Name (K) := Name (Name'First + (K - 1));
      end loop;
      Result.Item := Make_Number (N, Min_Fraction);
      return Result;
   end Number_Arg;

   procedure Identity (Args : Call; Result : out Value) is
   begin
      for K in 1 .. Args.Count loop
         if not Args.Items (K).Is_Named then
            Result := Args.Items (K).Item;
            return;
         end if;
      end loop;
      Result := Make_None ("IDENTITY()");
   end Identity;

   procedure Concat (Args : Call; Result : out Value) is
      Buf : String (1 .. Max_Argument_Text) := [others => ' '];
      Len : Natural := 0;
   begin
      for K in 1 .. Args.Count loop
         if not Args.Items (K).Is_Named
           and then Args.Items (K).Item.Kind = Text_Value
         then
            declare
               T : constant String :=
                 String (Args.Items (K).Item.Text
                           (1 .. Args.Items (K).Item.Len));
            begin
               for C of T loop
                  if Len < Max_Argument_Text then
                     Len := Len + 1;
                     Buf (Len) := C;
                  end if;
               end loop;
            end;
         end if;
      end loop;
      Result := Make_Text (Buf (1 .. Len));
   end Concat;

   procedure Sum (Args : Call; Result : out Value) is
      Total : Long_Float := 0.0;
   begin
      for K in 1 .. Args.Count loop
         if not Args.Items (K).Is_Named
           and then Args.Items (K).Item.Kind = Number_Value
         then
            Total := Total + Args.Items (K).Item.Number;
         end if;
      end loop;
      Result := Make_Number (Total);
   end Sum;

   procedure Platform (Args : Call; Result : out Value) is
      pragma Unreferenced (Args);
   begin
      Result := Make_Text ("windows");
   end Platform;

   procedure Upper_A (Text : String; Into : out String; Length : out Natural)
   is
      Len : Natural := 0;
   begin
      for C of Text loop
         if Len < Into'Length then
            Len := Len + 1;
            Into (Len) := (if C = 'a' then 'A' else C);
         end if;
      end loop;
      Length := Len;
   end Upper_A;

   ------------------------------------------------------------------
   --  arguments_test.js
   ------------------------------------------------------------------

   procedure Check_Arguments
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      B : Bundle;
   begin
      Load
        ("foo = Foo { $num }" & ASCII.LF
         & "bar = { foo }" & ASCII.LF
         & "baz =" & ASCII.LF
         & "    .attr = Baz Attribute { $num }" & ASCII.LF
         & "qux = { ""a"" ->" & ASCII.LF
         & "   *[a]     Baz Variant A { $num }" & ASCII.LF
         & "}" & ASCII.LF, B);
      Expect (B, "foo", (1 => Number_Arg ("num", 3.0)), "Foo 3", 0,
              "used in the message value");
      Expect (B, "bar", (1 => Number_Arg ("num", 3.0)), "Foo 3", 0,
              "used in a referenced value");
      Expect_Attribute (B, "baz", "attr", (1 => Number_Arg ("num", 3.0)),
                        "Baz Attribute 3", 0, "used in an attribute");
      Expect (B, "qux", (1 => Number_Arg ("num", 3.0)),
              "Baz Variant A 3", 0, "used in a variant");

      Load
        ("foo = { $num -> " & ASCII.LF
         & "   *[3] Foo" & ASCII.LF
         & "}" & ASCII.LF, B);
      Expect (B, "foo", (1 => Number_Arg ("num", 3.0)), "Foo", 0,
              "used as a selector");

      Load ("foo = { NUMBER($num) }" & ASCII.LF, B);
      Expect (B, "foo", (1 => Number_Arg ("num", 3.0)), "3", 0,
              "positional argument to NUMBER");

      Load ("foo = { $arg }" & ASCII.LF, B);
      Expect (B, "foo", "{$arg}", 1, "missing argument falls back");
      Expect_First_Error (B, "foo", No_Args, Unknown_Variable,
                          "missing argument is a reference error");
      Expect (B, "foo", (1 => Text_Arg ("arg", "Argument")), "Argument", 0,
              "argument can be a string");
      Expect (B, "foo", (1 => Number_Arg ("arg", 1.0)), "1", 0,
              "argument can be a number");
      Expect (B, "foo", (1 => Number_Arg ("arg", 1.0, 2)), "1.00", 0,
              "argument can be a FluentNumber");
   end Check_Arguments;

   ------------------------------------------------------------------
   --  literals_test.js
   ------------------------------------------------------------------

   procedure Check_Literals
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      B : Bundle;
   begin
      Load ("foo = { ""a"" ->" & ASCII.LF
            & "    [a] A" & ASCII.LF
            & "   *[b] B" & ASCII.LF
            & "}" & ASCII.LF, B);
      Expect (B, "foo", "A", 0, "matching string literal selector");

      Load ("foo = { ""c"" ->" & ASCII.LF
            & "    [a] A" & ASCII.LF
            & "   *[b] B" & ASCII.LF
            & "}" & ASCII.LF, B);
      Expect (B, "foo", "B", 0, "non-matching string literal selector");

      Load ("foo = { 0 ->" & ASCII.LF
            & "    [0] A" & ASCII.LF
            & "   *[1] B" & ASCII.LF
            & "}" & ASCII.LF, B);
      Expect (B, "foo", "A", 0, "matching number literal selector");

      Load ("foo = { 2 ->" & ASCII.LF
            & "    [0] A" & ASCII.LF
            & "   *[1] B" & ASCII.LF
            & "}" & ASCII.LF, B);
      Expect (B, "foo", "B", 0, "non-matching number literal selector");

      Load ("foo = { 1 ->" & ASCII.LF
            & "    [one] A" & ASCII.LF
            & "   *[other] B" & ASCII.LF
            & "}" & ASCII.LF, B);
      Expect (B, "foo", "A", 0, "number literal matches plural category");
   end Check_Literals;

   ------------------------------------------------------------------
   --  primitives_test.js
   ------------------------------------------------------------------

   procedure Check_Primitives
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      B : Bundle;
   begin
      Load ("one     = { 1 }" & ASCII.LF
            & "select  = { 1 ->" & ASCII.LF
            & "   *[0] Zero" & ASCII.LF
            & "    [1] One" & ASCII.LF
            & "}" & ASCII.LF, B);
      Expect (B, "one", "1", 0, "number in a placeable");
      Expect (B, "select", "One", 0, "number as a selector");

      Load
        ("foo               = Foo" & ASCII.LF & ASCII.LF
         & "placeable-literal = { ""Foo"" } Bar" & ASCII.LF
         & "placeable-message = { foo } Bar" & ASCII.LF & ASCII.LF
         & "selector-literal = { ""Foo"" ->" & ASCII.LF
         & "   *[Foo] Member 1" & ASCII.LF
         & "}" & ASCII.LF & ASCII.LF
         & "bar =" & ASCII.LF
         & "    .attr = Bar Attribute" & ASCII.LF & ASCII.LF
         & "placeable-attr   = { bar.attr }" & ASCII.LF & ASCII.LF
         & "-baz = Baz" & ASCII.LF
         & "    .attr = BazAttribute" & ASCII.LF & ASCII.LF
         & "selector-attr    = { -baz.attr ->" & ASCII.LF
         & "   *[BazAttribute] Member 3" & ASCII.LF
         & "}" & ASCII.LF, B);
      Expect (B, "foo", "Foo", 0, "string value");
      Expect (B, "placeable-literal", "Foo Bar", 0, "literal in a placeable");
      Expect (B, "placeable-message", "Foo Bar", 0, "message in a placeable");
      Expect (B, "selector-literal", "Member 1", 0, "literal as a selector");
      Expect_Attribute (B, "bar", "attr", No_Args, "Bar Attribute", 0,
                        "string as an attribute value");
      Expect (B, "placeable-attr", "Bar Attribute", 0,
              "attribute in a placeable");
      Expect (B, "selector-attr", "Member 3", 0,
              "attribute as a selector");

      Load
        ("foo               = Foo" & ASCII.LF
         & "bar               = { foo }Bar" & ASCII.LF & ASCII.LF
         & "placeable-message = { bar }Baz" & ASCII.LF & ASCII.LF
         & "baz =" & ASCII.LF
         & "    .attr = { bar }BazAttribute" & ASCII.LF & ASCII.LF
         & "placeable-attr = { baz.attr }" & ASCII.LF & ASCII.LF
         & "selector-attr = { baz.attr ->" & ASCII.LF
         & "    [FooBarBazAttribute] FooBarBaz" & ASCII.LF
         & "   *[other] Other" & ASCII.LF
         & "}" & ASCII.LF, B);
      Expect (B, "bar", "FooBar", 0, "complex string value");
      Expect (B, "placeable-message", "FooBarBaz", 0,
              "complex value in a placeable");
      Expect_Attribute (B, "baz", "attr", No_Args, "FooBarBazAttribute", 0,
                        "complex attribute value");
      Expect (B, "placeable-attr", "FooBarBazAttribute", 0,
              "complex attribute in a placeable");
      --  Upstream bundles parse with their own laxer parser, which
      --  accepts a message attribute as a selector. fluent-syntax (whose
      --  fixtures this repo pins) rejects it as E0018, so the entry is
      --  Junk here. Recorded as a divergence in tests/parity/MATRIX.md.
      AUnit.Assertions.Assert
        (not Has_Message (B, "selector-attr"),
         "message attribute selector is rejected (E0018)");
   end Check_Primitives;

   ------------------------------------------------------------------
   --  select_expressions_test.js
   ------------------------------------------------------------------

   procedure Check_Select
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      B : Bundle;
   begin
      Load ("select = {$none ->" & ASCII.LF
            & "    [a] A" & ASCII.LF
            & "   *[b] B" & ASCII.LF
            & "}" & ASCII.LF, B);
      Expect (B, "select", "B", 1, "missing selector");
      Expect_First_Error (B, "select", No_Args, Unknown_Variable,
                          "missing selector kind");

      Load ("select = {$selector ->" & ASCII.LF
            & "    [a] A" & ASCII.LF
            & "   *[b] B" & ASCII.LF
            & "}" & ASCII.LF, B);
      Expect (B, "select", (1 => Text_Arg ("selector", "a")), "A", 0,
              "matching string selector");
      Expect (B, "select", (1 => Text_Arg ("selector", "c")), "B", 0,
              "non-matching string selector");

      Load ("select = {$selector ->" & ASCII.LF
            & "    [0] A" & ASCII.LF
            & "   *[1] B" & ASCII.LF
            & "}" & ASCII.LF, B);
      Expect (B, "select", (1 => Number_Arg ("selector", 0.0)), "A", 0,
              "matching number selector");
      Expect (B, "select", (1 => Number_Arg ("selector", 2.0)), "B", 0,
              "non-matching number selector");

      Load ("select = {$selector ->" & ASCII.LF
            & "    [one] A" & ASCII.LF
            & "   *[other] B" & ASCII.LF
            & "}" & ASCII.LF, B);
      Expect (B, "select", (1 => Number_Arg ("selector", 1.0)), "A", 0,
              "matching plural category");
      Expect (B, "select", (1 => Text_Arg ("selector", "one")), "A", 0,
              "matching string against plural key");

      Load ("select = {$selector ->" & ASCII.LF
            & "    [one] A" & ASCII.LF
            & "   *[default] D" & ASCII.LF
            & "}" & ASCII.LF, B);
      Expect (B, "select", (1 => Number_Arg ("selector", 2.0)), "D", 0,
              "non-matching plural category");
      Expect (B, "select", (1 => Text_Arg ("selector", "other")), "D", 0,
              "non-matching string plural key");
   end Check_Select;

   ------------------------------------------------------------------
   --  macros_test.js
   ------------------------------------------------------------------

   procedure Check_Macros
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      B : Bundle;
   begin
      Load ("-bar = Bar" & ASCII.LF
            & "term-ref = {-bar}" & ASCII.LF
            & "term-call = {-bar()}" & ASCII.LF, B);
      Expect (B, "term-ref", "Bar", 0, "terms referenced without parens");
      Expect (B, "term-call", "Bar", 0, "terms parameterized");

      Load ("-foo = Foo {$arg}" & ASCII.LF & ASCII.LF
            & "ref-foo = {-foo}" & ASCII.LF
            & "call-foo-no-args = {-foo()}" & ASCII.LF
            & "call-foo-with-expected-arg = {-foo(arg: 1)}" & ASCII.LF
            & "call-foo-with-other-arg = {-foo(other: 3)}" & ASCII.LF, B);
      Expect (B, "ref-foo", "Foo {$arg}", 0, "unparameterized, no externals");
      Expect (B, "ref-foo", (1 => Number_Arg ("arg", 1.0)),
              "Foo {$arg}", 0, "unparameterized, with externals");
      Expect (B, "call-foo-no-args", "Foo {$arg}", 0,
              "no arguments, no externals");
      Expect (B, "call-foo-no-args", (1 => Number_Arg ("arg", 1.0)),
              "Foo {$arg}", 0, "no arguments, with externals");
      Expect (B, "call-foo-with-expected-arg", "Foo 1", 0,
              "expected argument");
      Expect (B, "call-foo-with-expected-arg", (1 => Number_Arg ("arg", 5.0)),
              "Foo 1", 0, "expected argument overrides external");
      Expect (B, "call-foo-with-other-arg", "Foo {$arg}", 0,
              "other argument");
      Expect (B, "call-foo-with-other-arg", (1 => Number_Arg ("arg", 5.0)),
              "Foo {$arg}", 0, "other argument with externals");

      Load ("foo = Foo {$arg}" & ASCII.LF
            & "-bar = {foo}" & ASCII.LF
            & "ref-bar = {-bar}" & ASCII.LF
            & "call-bar = {-bar()}" & ASCII.LF
            & "call-bar-with-arg = {-bar(arg: 1)}" & ASCII.LF, B);
      Expect (B, "ref-bar", "Foo {$arg}", 0, "nested message, no externals");
      Expect (B, "call-bar-with-arg", "Foo 1", 0,
              "nested message with argument");

      Load ("-foo = Foo {$arg}" & ASCII.LF
            & "-bar = {-foo}" & ASCII.LF
            & "-baz = {-foo()}" & ASCII.LF
            & "-qux = {-foo(arg: 1)}" & ASCII.LF & ASCII.LF
            & "ref-bar = {-bar}" & ASCII.LF
            & "ref-baz = {-baz}" & ASCII.LF
            & "ref-qux = {-qux}" & ASCII.LF & ASCII.LF
            & "call-bar-no-args = {-bar()}" & ASCII.LF
            & "call-qux-no-args = {-qux()}" & ASCII.LF
            & "call-qux-with-arg = {-qux(arg: 2)}" & ASCII.LF
            & "call-qux-with-other = {-qux(other: 3)}" & ASCII.LF, B);
      Expect (B, "ref-bar", "Foo {$arg}", 0, "nested terms, none");
      Expect (B, "ref-baz", "Foo {$arg}", 0, "nested terms, empty call");
      Expect (B, "ref-qux", "Foo 1", 0, "nested terms with argument");
      Expect (B, "call-qux-no-args", "Foo 1", 0,
              "nested terms, outer call does not clear inner args");
      Expect (B, "call-qux-with-other", "Foo 1", 0,
              "nested terms, unexpected outer argument");

      Load ("-ship = Ship" & ASCII.LF
            & "    .gender = {$style ->" & ASCII.LF
            & "       *[traditional] neuter" & ASCII.LF
            & "        [chicago] feminine" & ASCII.LF
            & "    }" & ASCII.LF & ASCII.LF
            & "ref-attr = {-ship.gender ->" & ASCII.LF
            & "   *[masculine] He" & ASCII.LF
            & "    [feminine] She" & ASCII.LF
            & "    [neuter] It" & ASCII.LF
            & "}" & ASCII.LF
            & "call-attr-with-expected-arg = {-ship.gender(style: ""chicago"") ->"
            & ASCII.LF
            & "   *[masculine] He" & ASCII.LF
            & "    [feminine] She" & ASCII.LF
            & "    [neuter] It" & ASCII.LF
            & "}" & ASCII.LF, B);
      Expect (B, "ref-attr", "It", 0, "term attribute, no arguments");
      Expect (B, "ref-attr", (1 => Text_Arg ("style", "chicago")),
              "It", 0, "term attribute ignores externals");
      Expect (B, "call-attr-with-expected-arg", "She", 0,
              "term attribute with expected argument");
   end Check_Macros;

   ------------------------------------------------------------------
   --  functions_test.js and functions_runtime_test.js
   ------------------------------------------------------------------

   procedure Check_Functions
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      B      : Bundle;
      Ok     : Boolean;
      Buf    : String (1 .. Max_Output);
      Len    : Natural;
      Errs   : Error_State;
   begin
      Load ("foo = { MISSING(""Foo"") }" & ASCII.LF, B);
      Expect (B, "foo", "{MISSING()}", 1, "missing function");
      Expect_First_Error (B, "foo", No_Args, Unknown_Function,
                          "missing function kind");

      Load ("foo = Foo" & ASCII.LF
            & "    .attr = Attribute" & ASCII.LF
            & "pass-nothing       = { IDENTITY() }" & ASCII.LF
            & "pass-string        = { IDENTITY(""a"") }" & ASCII.LF
            & "pass-number        = { IDENTITY(1) }" & ASCII.LF
            & "pass-message       = { IDENTITY(foo) }" & ASCII.LF
            & "pass-variable      = { IDENTITY($var) }" & ASCII.LF
            & "pass-function-call = { IDENTITY(IDENTITY(1)) }" & ASCII.LF, B);
      Add_Function (B, "IDENTITY", Identity'Access, Ok);
      AUnit.Assertions.Assert (Ok, "register IDENTITY");
      Expect (B, "pass-string", "a", 0, "functions accept strings");
      Expect (B, "pass-number", "1", 0, "functions accept numbers");
      Expect (B, "pass-message", "Foo", 0, "functions accept entities");
      Expect (B, "pass-variable", (1 => Text_Arg ("var", "Variable")),
              "Variable", 0, "functions accept variables");
      Expect (B, "pass-function-call", "1", 0, "functions accept calls");

      Load ("foo = { CONCAT(""Foo"", ""Bar"") }" & ASCII.LF
            & "bar = { SUM(1, 2) }" & ASCII.LF
            & "pref =" & ASCII.LF
            & "  { PLATFORM() ->" & ASCII.LF
            & "      [windows] Options" & ASCII.LF
            & "     *[other] Preferences" & ASCII.LF
            & "  }" & ASCII.LF, B);
      Add_Function (B, "CONCAT", Concat'Access, Ok);
      Add_Function (B, "SUM", Sum'Access, Ok);
      Add_Function (B, "PLATFORM", Platform'Access, Ok);
      Expect (B, "foo", "FooBar", 0, "runtime function for strings");
      Expect (B, "bar", "3", 0, "runtime function for numbers");
      Expect (B, "pref", "Options", 0, "runtime function as a selector");

      Load ("foo = { $one } and { $two }" & ASCII.LF, B);
      Clear (Errs);
      Format (B, "foo", No_Args, Buf, Len, Errs);
      AUnit.Assertions.Assert (Buf (1 .. Len) = "{$one} and {$two}",
                               "two unknown variables");
      AUnit.Assertions.Assert (Errs.Count = 2, "two errors reported");
      Format (B, "foo", No_Args, Buf, Len, Errs);
      AUnit.Assertions.Assert (Errs.Count = 4,
                               "errors accumulate across calls");
   end Check_Functions;

   ------------------------------------------------------------------
   --  isolating_test.js
   ------------------------------------------------------------------

   procedure Check_Isolating
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      B : Bundle;
      FSI : constant String :=
        Character'Val (16#E2#) & Character'Val (16#81#) & Character'Val (16#A8#);
      PDI : constant String :=
        Character'Val (16#E2#) & Character'Val (16#81#) & Character'Val (16#A9#);
      Expected_Bar : constant String := FSI & FSI & "Foo" & PDI & " Bar" & PDI;
      Expected_Baz : constant String := FSI & FSI & "Arg" & PDI & " Baz" & PDI;
   begin
      Load ("foo = Foo" & ASCII.LF
            & "bar = { foo } Bar" & ASCII.LF
            & "baz = { $arg } Baz" & ASCII.LF
            & "qux = { bar } { baz }" & ASCII.LF, B, Isolating => True);
      Expect (B, "bar", FSI & "Foo" & PDI & " Bar", 0,
              "isolates message references");
      Expect (B, "baz", (1 => Text_Arg ("arg", "Arg")),
              FSI & "Arg" & PDI & " Baz", 0,
              "isolates string variables");
      Expect (B, "baz", (1 => Number_Arg ("arg", 1.0)),
              FSI & "1" & PDI & " Baz", 0,
              "isolates number variables");
      Expect (B, "qux", (1 => Text_Arg ("arg", "Arg")),
              Expected_Bar & " " & Expected_Baz, 0,
              "isolates complex interpolations");

      Load ("-brand-short-name = Amaya" & ASCII.LF
            & "foo = { -brand-short-name }" & ASCII.LF, B, Isolating => True);
      Expect (B, "foo", "Amaya", 0,
              "skips isolation for a lone placeable");
   end Check_Isolating;

   ------------------------------------------------------------------
   --  transform_test.js
   ------------------------------------------------------------------

   procedure Check_Transform
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      B : Bundle;
   begin
      Load ("foo = Faa" & ASCII.LF
            & "    .bar = Bar {foo} Baz" & ASCII.LF
            & "bar = Bar {""Baz""}" & ASCII.LF
            & "qux = {""faa"" ->" & ASCII.LF
            & "    [faa] Faa" & ASCII.LF
            & "   *[bar] Bar" & ASCII.LF
            & "}" & ASCII.LF
            & "arg = Faa {$arg}" & ASCII.LF, B);
      Set_Transform (B, Upper_A'Access);
      Expect (B, "foo", "FAA", 0, "transforms text elements");
      Expect_Attribute (B, "foo", "bar", No_Args, "BAr FAA BAz", 0,
                        "transforms text elements in attributes");
      Expect (B, "bar", "BAr Baz", 0, "does not transform string literals");
      Expect (B, "qux", "FAA", 0, "does not transform variant keys");
      Expect (B, "arg", (1 => Text_Arg ("arg", "aaa")), "FAA aaa", 0,
              "does not transform variables");
   end Check_Transform;

   ------------------------------------------------------------------
   --  object_prototype_test.js
   ------------------------------------------------------------------

   procedure Check_Object_Properties
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      Names : constant array (1 .. 7) of access constant String :=
        (new String'("constructor"),
         new String'("hasOwnProperty"),
         new String'("isPrototypeOf"),
         new String'("propertyIsEnumerable"),
         new String'("toLocaleString"),
         new String'("toString"),
         new String'("valueOf"));
   begin
      for N in Names'Range loop
         declare
            Name_Text : constant String := Names (N).all;
            B   : Bundle;
            Buf : String (1 .. Max_Output);
            Len : Natural;
            Errs : Error_State;
         begin
            Load ("test = {$" & Name_Text & "}" & ASCII.LF, B);
            Clear (Errs);
            Format (B, "test", No_Args, Buf, Len, Errs);
            AUnit.Assertions.Assert
              (Buf (1 .. Len) = "{$" & Name_Text & "}",
               Name_Text & ": falls back to the argument name");
            AUnit.Assertions.Assert
              (Errs.Count = 1, Name_Text & ": one unknown-variable error");

            Clear (Errs);
            Format (B, "test", (1 => Number_Arg (Name_Text, 1.0)),
                    Buf, Len, Errs);
            AUnit.Assertions.Assert
              (Buf (1 .. Len) = "1",
               Name_Text & ": own property is used");
            AUnit.Assertions.Assert
              (Errs.Count = 0, Name_Text & ": no error for an own property");
         end;
      end loop;
   end Check_Object_Properties;

   ------------------------------------------------------------------
   --  bomb_test.js
   ------------------------------------------------------------------

   procedure Check_Bomb
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      B : Bundle;
   begin
      Load ("lol0 = LOL" & ASCII.LF
            & "lol1 = {lol0} {lol0} {lol0} {lol0} {lol0} {lol0} {lol0} {lol0} {lol0} {lol0}"
            & ASCII.LF
            & "lol2 = {lol1} {lol1} {lol1} {lol1} {lol1} {lol1} {lol1} {lol1} {lol1} {lol1}"
            & ASCII.LF
            & "lol3 = {lol2} {lol2} {lol2} {lol2} {lol2} {lol2} {lol2} {lol2} {lol2} {lol2}"
            & ASCII.LF
            & "lol4 = {lol3} {lol3} {lol3} {lol3} {lol3} {lol3} {lol3} {lol3} {lol3} {lol3}"
            & ASCII.LF
            & "lol5 = {lol4} {lol4} {lol4} {lol4} {lol4} {lol4} {lol4} {lol4} {lol4} {lol4}"
            & ASCII.LF
            & "lol6 = {lol5} {lol5} {lol5} {lol5} {lol5} {lol5} {lol5} {lol5} {lol5} {lol5}"
            & ASCII.LF
            & "lol7 = {lol6} {lol6} {lol6} {lol6} {lol6} {lol6} {lol6} {lol6} {lol6} {lol6}"
            & ASCII.LF
            & "lol8 = {lol7} {lol7} {lol7} {lol7} {lol7} {lol7} {lol7} {lol7} {lol7} {lol7}"
            & ASCII.LF
            & "lol9 = {lol8} {lol8} {lol8} {lol8} {lol8} {lol8} {lol8} {lol8} {lol8} {lol8}"
            & ASCII.LF
            & "lolz = {lol9}" & ASCII.LF, B);
      Expect (B, "lolz", "{???}", 1, "does not expand all placeables");
      Expect_First_Error (B, "lolz", No_Args, Too_Large,
                          "bomb reports a range error");
   end Check_Bomb;

   ------------------------------------------------------------------
   --  Number formatting (default shape, rounding, the option surface)
   ------------------------------------------------------------------

   procedure Check_Numbers
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      B : Bundle;
   begin
      Load ("a = { 1 }" & ASCII.LF
            & "b = { 1234.5 }" & ASCII.LF
            & "c = { 1000000 }" & ASCII.LF
            & "d = { 0.5 }" & ASCII.LF
            & "e = { -2.5 }" & ASCII.LF
            & "f = { 1.50 }" & ASCII.LF
            & "g = { 1.234 }" & ASCII.LF
            & "h = { 1234 }" & ASCII.LF
            & "i = { 1.2345 }" & ASCII.LF, B);
      Expect (B, "a", "1", 0, "integer");
      Expect (B, "b", "1,234.5", 0, "grouping and one fraction digit");
      Expect (B, "c", "1,000,000", 0, "grouping");
      Expect (B, "d", "0.5", 0, "leading zero");
      Expect (B, "e", "-2.5", 0, "negative");
      Expect (B, "f", "1.50", 0, "literal precision keeps trailing zero");
      Expect (B, "g", "1.234", 0, "literal precision above the default");
      Expect (B, "h", "1,234", 0, "grouped integer");
      --  M2b: the old three-digit cap is gone, so a four-digit literal
      --  keeps its precision instead of being refused.
      Expect (B, "i", "1.2345", 0, "four fraction digits are formatted");

      --  Rounding is half away from zero, as Intl's default.
      Load ("a = { NUMBER($arg, maximumFractionDigits: 2) }" & ASCII.LF
            & "b = { NUMBER($arg, maximumFractionDigits: 2) }" & ASCII.LF
            & "c = { NUMBER($arg, maximumFractionDigits: 0) }" & ASCII.LF, B);
      Expect (B, "a", (1 => Number_Arg ("arg", 1.239)), "1.24", 0,
              "maximumFractionDigits rounds up");
      Expect (B, "b", (1 => Number_Arg ("arg", 1.236)), "1.24", 0,
              "maximumFractionDigits rounds down");
      Expect (B, "c", (1 => Number_Arg ("arg", 2.6)), "3", 0,
              "rounding to zero fraction digits carries");

      --  The decimal range the formatter promises, including the full
      --  eighteen-digit surface a caller can set (a literal is capped
      --  at 18 significant digits by the parser, a caller value is not).
      Load ("a = { 0 }" & ASCII.LF
            & "b = { -0.5 }" & ASCII.LF
            & "c = { 9.999 }" & ASCII.LF
            & "d = { NUMBER($arg) }" & ASCII.LF, B);
      Expect (B, "a", "0", 0, "zero");
      Expect (B, "b", "-0.5", 0, "negative fraction");
      Expect (B, "c", "9.999", 0, "three fraction digits");
      Expect (B, "d", (1 => Number_Arg ("arg", 1.0E-18, 18)),
              "0.000000000000000001", 0, "eighteen fraction digits");
      Expect (B, "d", (1 => Number_Arg ("arg", 1.5, 18)),
              "1.500000000000000000", 0, "eighteen padded digits");
      Expect (B, "d",
              (1 => Number_Arg ("arg", 123456789.5, 9)),
              "123,456,789.500000000", 0, "nine fraction digits");
   end Check_Numbers;

   ------------------------------------------------------------------
   --  functions_builtin_test.js — NUMBER
   ------------------------------------------------------------------

   procedure Check_Builtin_Number
     (T : in out AUnit.Test_Cases.Test_Case'Class)
   is
      pragma Unreferenced (T);
      B : Bundle;
   begin
      Load
        ("num-bare = { NUMBER($arg) }" & ASCII.LF
         & "num-fraction-valid = { NUMBER($arg, minimumFractionDigits: 1) }"
         & ASCII.LF
         & "num-fraction-bad = "
         & "{ NUMBER($arg, minimumFractionDigits: ""oops"") }" & ASCII.LF
         & "num-style = { NUMBER($arg, style: ""percent"") }" & ASCII.LF
         & "num-currency = { NUMBER($arg, currency: ""EUR"") }" & ASCII.LF
         & "num-unknown = { NUMBER($arg, unknown: ""unknown"") }" & ASCII.LF
         & "num-grouping-off = { NUMBER($arg, useGrouping: ""false"") }"
         & ASCII.LF
         & "num-max-fraction = "
         & "{ NUMBER($arg, maximumFractionDigits: 2) }" & ASCII.LF
         & "num-min-integer = "
         & "{ NUMBER($arg, minimumIntegerDigits: 4) }" & ASCII.LF
         & "num-min-gt-max = { NUMBER($arg, "
         & "minimumFractionDigits: 4, maximumFractionDigits: 2) }"
         & ASCII.LF
         & "num-literal-4 = { 1.2345 }" & ASCII.LF
         & "num-literal-trail = { 1.0300 }" & ASCII.LF, B);

      --  Missing argument: the variable error is the only one, and
      --  NUMBER propagates the none image.
      Expect (B, "num-bare", "{NUMBER($arg)}", 1, "NUMBER missing arg");
      Expect_First_Error (B, "num-bare", No_Args, Unknown_Variable,
                          "NUMBER missing arg kind");
      Expect (B, "num-fraction-valid", "{NUMBER($arg)}", 1,
              "NUMBER missing arg with option");
      Expect (B, "num-fraction-bad", "{NUMBER($arg)}", 1,
              "NUMBER missing arg with bad option");

      --  Integer argument: types and the allowed option list.
      Expect (B, "num-bare", (1 => Number_Arg ("arg", 1234.0)),
              "1,234", 0, "NUMBER bare");
      Expect (B, "num-fraction-valid", (1 => Number_Arg ("arg", 1234.0)),
              "1,234.0", 0, "NUMBER minimumFractionDigits");
      Expect (B, "num-fraction-bad", (1 => Number_Arg ("arg", 1234.0)),
              "1234", 1, "NUMBER invalid option falls back raw");
      Expect_First_Error
        (B, "num-fraction-bad", (1 => Number_Arg ("arg", 1234.0)),
         Invalid_Option, "NUMBER invalid option kind");
      Expect (B, "num-style", (1 => Number_Arg ("arg", 1234.0)),
              "1,234", 0, "NUMBER ignores style");
      Expect (B, "num-currency", (1 => Number_Arg ("arg", 1234.0)),
              "1,234", 0, "NUMBER ignores currency");
      Expect (B, "num-unknown", (1 => Number_Arg ("arg", 1234.0)),
              "1,234", 0, "NUMBER ignores an unknown option");
      Expect (B, "num-grouping-off", (1 => Number_Arg ("arg", 1234.0)),
              "1234", 0, "NUMBER useGrouping false");
      Expect (B, "num-max-fraction", (1 => Number_Arg ("arg", 1234.0)),
              "1,234", 0, "NUMBER maximumFractionDigits on an integer");
      Expect (B, "num-min-integer", (1 => Number_Arg ("arg", 42.0)),
              "0,042", 0, "NUMBER minimumIntegerDigits");
      Expect (B, "num-min-gt-max", (1 => Number_Arg ("arg", 1234.0)),
              "1234", 1, "NUMBER minimum above maximum");
      Expect_First_Error
        (B, "num-min-gt-max", (1 => Number_Arg ("arg", 1234.0)),
         Invalid_Option, "NUMBER minimum above maximum kind");

      --  A FluentNumber argument carries its own minimum precision; a
      --  call option replaces only the option it names.
      Expect (B, "num-bare", (1 => Number_Arg ("arg", 1234.0, 3)),
              "1,234.000", 0, "FluentNumber argument precision");
      Expect (B, "num-fraction-valid",
              (1 => Number_Arg ("arg", 1234.0, 3)),
              "1,234.0", 0, "call minimum overrides argument minimum");
      Expect (B, "num-style", (1 => Number_Arg ("arg", 1234.0, 3)),
              "1,234.000", 0, "FluentNumber argument ignores style");

      --  A JS Date / FluentDateTime is a millisecond number in the Ada
      --  API; NUMBER formats it as a number (the reference coerces it
      --  to the same value).
      Expect (B, "num-bare",
              (1 => Number_Arg ("arg", 1_475_107_200_000.0)),
              "1,475,107,200,000", 0, "datetime as epoch milliseconds");
      Expect (B, "num-fraction-valid",
              (1 => Number_Arg ("arg", 1_475_107_200_000.0)),
              "1,475,107,200,000.0", 0,
              "datetime with minimumFractionDigits");
      Expect (B, "num-fraction-bad",
              (1 => Number_Arg ("arg", 1_475_107_200_000.0)),
              "1475107200000", 1,
              "datetime with an invalid option falls back raw");

      --  A string argument is the reference's TypeError.
      Expect (B, "num-bare", (1 => Text_Arg ("arg", "Foo")),
              "{NUMBER()}", 1, "NUMBER string argument");
      Expect_First_Error
        (B, "num-bare", (1 => Text_Arg ("arg", "Foo")),
         Unsupported_Type, "NUMBER string argument kind");

      --  Literal precision beyond the old three-digit cap.
      Expect (B, "num-literal-4", "1.2345", 0,
              "literal with four fraction digits");
      Expect (B, "num-literal-trail", "1.0300", 0,
              "literal keeps trailing fraction digits");

      --  A caller can hand a number explicit options (the reference's
      --  `new FluentNumber(n, opts)` shape).
      Load ("a = { $arg }" & ASCII.LF, B);
      declare
         Opts : constant Fluent.Locale.Number_Options :=
           (Use_Grouping            => False,
            Minimum_Integer_Digits  => 1,
            Minimum_Fraction_Digits => 2,
            Maximum_Fraction_Digits => 4);
         A : Argument := Number_Arg ("arg", 0.0);
      begin
         A.Item := Make_Number (1234.5, Opts);
         Expect (B, "a", (1 => A), "1234.50", 0,
                 "caller number options");
      end;
   end Check_Builtin_Number;

   ------------------------------------------------------------------
   --  AUnit plumbing
   ------------------------------------------------------------------

   type Case_Type is new AUnit.Test_Cases.Test_Case with null record;

   overriding procedure Register_Tests (T : in out Case_Type);

   overriding function Name (T : Case_Type) return AUnit.Message_String;

   overriding procedure Register_Tests (T : in out Case_Type) is
      use AUnit.Test_Cases.Registration;
   begin
      Register_Routine (T, Check_Patterns'Access, "patterns");
      Register_Routine (T, Check_Values_Ref'Access, "values_ref");
      Register_Routine (T, Check_Values_Format'Access, "values_format");
      Register_Routine (T, Check_Attributes'Access, "attributes");
      Register_Routine (T, Check_Arguments'Access, "arguments");
      Register_Routine (T, Check_Literals'Access, "literals");
      Register_Routine (T, Check_Primitives'Access, "primitives");
      Register_Routine (T, Check_Select'Access, "select");
      Register_Routine (T, Check_Macros'Access, "macros");
      Register_Routine (T, Check_Functions'Access, "functions");
      Register_Routine (T, Check_Isolating'Access, "isolating");
      Register_Routine (T, Check_Transform'Access, "transform");
      Register_Routine (T, Check_Object_Properties'Access, "object_properties");
      Register_Routine (T, Check_Bomb'Access, "bomb");
      Register_Routine (T, Check_Numbers'Access, "numbers");
      Register_Routine (T, Check_Builtin_Number'Access, "builtin_number");
   end Register_Tests;

   overriding function Name (T : Case_Type) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return new String'("resolver");
   end Name;

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
      S : constant AUnit.Test_Suites.Access_Test_Suite :=
        AUnit.Test_Suites.New_Suite;
   begin
      AUnit.Test_Suites.Add_Test (S, new Case_Type);
      return S;
   end Suite;

end Test_Resolver;
