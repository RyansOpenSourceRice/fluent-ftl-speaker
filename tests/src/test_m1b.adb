--  Copyright 2026 Ryan
--  SPDX-License-Identifier: Apache-2.0
--
--  M1b differential driver: parses every vendored upstream .ftl
--  fixture and prints a canonical dump (entry kinds/ids, pattern
--  structure, junk content) for diffing against the canonical dump
--  generated from the upstream JSON fixtures. Not a pass/fail test;
--  exit status is always 0. tests/ is outside the proof projects, so
--  plain Ada (heap, Text_IO) is fine here.

with Ada.Streams.Stream_IO;
with Ada.Streams;
with Ada.Text_IO;
with Ada.Text_IO.Text_Streams;
with Fixture_Expectations;
with Fluent.Syntax;
with Fluent.Pattern;

procedure Test_M1b is
   use Fluent.Syntax;
   use Fluent.Pattern;

   --  Raw byte output. GNAT Text_IO maps Character (Latin-1) through
   --  the locale/UTF-8 encoding under -gnatW8, which corrupts a byte
   --  dump; stream attributes write bytes verbatim, so every byte
   --  below goes through Raw/Raw_Line.
   procedure Raw (S : String) is
   begin
      if S'Length > 0 then
         String'Write
           (Ada.Text_IO.Text_Streams.Stream (Ada.Text_IO.Standard_Output),
            S);
      end if;
   end Raw;

   procedure Raw_Line (S : String) is
   begin
      Raw (S & ASCII.LF);
   end Raw_Line;

   --  Escape a slice for line-based diffing. Returned as one String
   --  and emitted with a single Raw. NOTE: do not build it with
   --  Unbounded_String per-Character Append: under -gnatW8 that
   --  transcodes high bytes (Latin-1 to UTF-8). Indexed String
   --  assignment is raw, so the buffer below is.
   function Escaped (S : String) return String
   is
      Buf : String (1 .. 2 * Natural'Max (S'Length, 1));
      N   : Natural := 0;
      procedure Emit (C : Character) is
      begin
         N := N + 1;
         Buf (N) := C;
      end Emit;
   begin
      if S'Length = 0 then
         return "";
      end if;
      for C of S loop
         case C is
            when '\' =>
               Emit ('\');
               Emit ('\');
            when ASCII.LF =>
               Emit ('\');
               Emit ('n');
            when ASCII.CR =>
               Emit ('\');
               Emit ('r');
            when ASCII.HT =>
               Emit ('\');
               Emit ('t');
            when others =>
               Emit (C);
         end case;
      end loop;
      return Buf (1 .. N);
   end Escaped;

   procedure Raw_Indent (N : Natural) is
   begin
      for I in 1 .. N loop
         Raw ("  ");
      end loop;
   end Raw_Indent;

   function Slice
     (Source : String; Span : Text_Span) return String
   is
   begin
      if not Is_Present (Span) then
         return "";
      end if;
      return Source (Span.First .. Span.Last);
   end Slice;

   function Pool_Slice
     (Tree : Pattern_Tree; Off, Len : Natural) return String
   is
   begin
      if Len = 0 then
         return "";
      end if;
      return String (Tree.Pool (Off + 1 .. Off + Len));
   end Pool_Slice;

   procedure Dump_Expression
     (Source : String;
      Tree   : Pattern_Tree;
      Id     : Natural;
      Level  : Natural);

   procedure Dump_Elements
     (Source : String;
      Tree   : Pattern_Tree;
      First  : Natural;
      Count  : Natural;
      Level  : Natural)
   is
   begin
      for K in 0 .. Count - 1 loop
         declare
            E : Element_Node renames
              Tree.Elements (Tree.Element_Refs (First + K));
         begin
            if E.Kind = Text_Element then
               Raw_Indent (Level);
               Raw ("text ");
               Raw (Escaped (Pool_Slice (Tree, E.Text_Off, E.Text_Len)));
               Raw_Line ("");
            else
               Raw_Indent (Level);
               Raw_Line ("placeable");
               Dump_Expression (Source, Tree, E.Expr, Level + 1);
            end if;
         end;
      end loop;
   end Dump_Elements;

   procedure Dump_Arg
     (Source : String;
      Tree   : Pattern_Tree;
      A      : Argument_Node;
      Level  : Natural)
   is
   begin
      Raw_Indent (Level);
      if A.Is_Named then
         Raw ("arg ");
         Raw (Escaped (Slice (Source, A.Name)));
         Raw_Line ("");
      else
         Raw_Line ("arg -");
      end if;
      Dump_Expression (Source, Tree, A.Value, Level + 1);
   end Dump_Arg;

   procedure Dump_Expression
     (Source : String;
      Tree   : Pattern_Tree;
      Id     : Natural;
      Level  : Natural)
   is
      E : Expression_Node renames Tree.Expressions (Id);
   begin
      Raw_Indent (Level);
      case E.Kind is
         when String_Literal =>
            Raw ("expr string ");
            Raw (Escaped (Slice (Source, E.Image)));
            Raw_Line ("");
         when Number_Literal =>
            Raw ("expr number ");
            Raw (Escaped (Slice (Source, E.Number)));
            Raw_Line ("");
         when Variable_Reference =>
            Raw ("expr variable ");
            Raw (Escaped (Slice (Source, E.Variable)));
            Raw_Line ("");
         when Message_Reference =>
            Raw ("expr message ");
            Raw (Escaped (Slice (Source, E.Message)));
            if E.Has_Attribute then
               Raw (".");
               Raw (Escaped (Slice (Source, E.Message_Attribute)));
            end if;
            Raw_Line ("");
         when Term_Reference =>
            Raw ("expr term ");
            Raw (Escaped (Slice (Source, E.Term)));
            if E.Has_Term_Attribute then
               Raw (".");
               Raw (Escaped (Slice (Source, E.Term_Attribute)));
            end if;
            Raw_Line ("");
            if E.Has_Arguments then
               Raw_Indent (Level + 1);
               Raw_Line
                 ("args" & Natural'Image (E.Argument_Count));
               for K in 0 .. E.Argument_Count - 1 loop
                  Dump_Arg
                    (Source, Tree,
                     Tree.Arguments
                       (Tree.Argument_Refs (E.First_Argument + K)),
                     Level + 2);
               end loop;
            end if;
         when Function_Reference =>
            Raw ("expr function ");
            Raw (Escaped (Slice (Source, E.Function_Name)));
            Raw_Line ("");
            Raw_Indent (Level + 1);
            Raw_Line ("args" & Natural'Image (E.Function_Argument_Count));
            for K in 0 .. E.Function_Argument_Count - 1 loop
                  Dump_Arg
                    (Source, Tree,
                     Tree.Arguments
                       (Tree.Argument_Refs
                          (E.First_Function_Argument + K)),
                     Level + 2);
            end loop;
         when Nested_Placeable =>
            Raw_Line ("expr nested");
            Dump_Expression (Source, Tree, E.Inner, Level + 1);
         when Select_Expression =>
            Raw_Line ("expr select");
            Raw_Indent (Level + 1);
            Raw_Line ("selector");
            Dump_Expression (Source, Tree, E.Selector, Level + 2);
            for K in 0 .. E.Variant_Count - 1 loop
               declare
                  V : Variant_Node renames
                    Tree.Variants
                      (Tree.Variant_Refs (E.First_Variant + K));
               begin
                  Raw_Indent (Level + 1);
                  Raw ("variant ");
                  if V.Is_Default then
                     Raw ("*");
                  end if;
                  Raw (if V.Key_Kind = Number_Key then "n:" else "i:");
                  Raw (Escaped (Slice (Source, V.Key)));
                  Raw_Line ("");
                  Dump_Elements
                    (Source, Tree, V.First_Element, V.Element_Count,
                     Level + 2);
               end;
            end loop;
      end case;
   end Dump_Expression;

   procedure Dump_Pattern
     (Source  : String;
      Span    : Text_Span;
      Level   : Natural;
      Verbose : Boolean := True)
   is
      Tree  : Pattern_Tree;
      Valid : Boolean;
   begin
      if not Is_Present (Span) then
         Raw_Indent (Level);
         Raw_Line ("pattern none");
         return;
      end if;
      Parse_Pattern (Source, Span, Tree, Valid);
      Raw_Indent (Level);
      Raw_Line ("pattern " & (if Valid then "ok" else "bad"));
      if Valid and then Verbose then
         Dump_Elements
           (Source, Tree, Tree.First_Root_Element,
            Tree.Root_Element_Count, Level + 1);
      end if;
   end Dump_Pattern;

   --  Whole-line slice for junk spans (line granularity).
   function Junk_Slice
     (Source     : String;
      First_Line : Natural;
      Last_Line  : Natural) return String
   is
      Line  : Natural := 1;
      Start : Positive := Source'First;
      P     : Natural := Source'First;
   begin
      while P <= Source'Last and then Line < First_Line loop
         if Source (P) = ASCII.LF then
            Line := Line + 1;
         end if;
         P := P + 1;
      end loop;
      Start := (if P <= Source'Last then P else Source'Last + 1);
      while P <= Source'Last and then Line <= Last_Line loop
         if Source (P) = ASCII.LF then
            Line := Line + 1;
         end if;
         P := P + 1;
      end loop;
      if Start > Source'Last or else Start > P - 1 then
         return "";
      end if;
      return Source (Start .. P - 1);
   end Junk_Slice;

   procedure Dump_Fixture (Name : String) is
      Path : constant String := "tests/fixtures/" & Name & ".ftl";
      F    : Ada.Streams.Stream_IO.File_Type;
      File_Size : Natural;
   begin
      Raw_Line ("=== " & Name);
      Ada.Streams.Stream_IO.Open (F, Ada.Streams.Stream_IO.In_File, Path);
      File_Size := Natural (Ada.Streams.Stream_IO.Size (F));
      declare
         Buf     : String (1 .. Natural'Max (File_Size, 1));
         Entries : Entry_Array (1 .. Max_Entries);
         Count   : Natural := 0;
         Junk_N  : Natural := 0;
         use Ada.Streams.Stream_IO;
         use Ada.Streams;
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
         Parse_Resource (Buf (1 .. File_Size), Entries, Count, Junk_N);
         Validate_Resource (Buf (1 .. File_Size), Entries, Count);
         for K in 1 .. Count loop
            begin
               case Entries (K).Kind is
                  when Message | Term =>
                     Raw ("entry "
                          & (if Entries (K).Kind = Message then "message "
                             else "term "));
                     declare
                        L : constant Natural := Entries (K).Id_Len;
                        S : String (1 .. Natural'Max (L, 1));
                     begin
                        for C in 1 .. L loop
                           S (C) := Entries (K).Id (C);
                        end loop;
                        Raw (Escaped (S (1 .. L)));
                     end;
                     Raw_Line ("");
                     Dump_Pattern (Buf, Entries (K).Value, 0);
                     for A in 1 .. Entries (K).Attr_Count loop
                        Raw ("attribute ");
                        declare
                           AL : constant Natural :=
                             Entries (K).Attrs (A).Id_Len;
                           AS : String (1 .. Natural'Max (AL, 1));
                        begin
                           for C in 1 .. AL loop
                              AS (C) := Entries (K).Attrs (A).Id (C);
                           end loop;
                           Raw (Escaped (AS (1 .. AL)));
                        end;
                        Raw_Line ("");
                        Dump_Pattern
                          (Buf, Entries (K).Attrs (A).Value, 0);
                     end loop;
                  when Comment | Group_Comment | Resource_Comment =>
                     Raw_Line ("entry "
                               & (if Entries (K).Kind = Comment
                                  then "comment"
                                  elsif Entries (K).Kind = Group_Comment
                                  then "group-comment"
                                  else "resource-comment"));
                  when Blank =>
                     null;
                  when Junk =>
                     Raw_Line ("entry junk");
                     Raw ("junk-content ");
                     Raw (Escaped
                       (Junk_Slice (Buf, Entries (K).Span.First_Line,
                                   Entries (K).Span.Last_Line)));
                     Raw_Line ("");
               end case;
            end;
         end loop;
      end;
   end Dump_Fixture;

begin
   for I in 1 .. Fixture_Expectations.Fixture_Count loop
      Dump_Fixture (Fixture_Expectations.Fixture_Name (I));
   end loop;
end Test_M1b;
