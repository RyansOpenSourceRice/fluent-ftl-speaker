--  Copyright 2026 Ryan
--  SPDX-License-Identifier: Apache-2.0

package body Fluent.Syntax
  with SPARK_Mode => On
is

   function Has_Cr_At_End_Of_Line (Source : String; Pos : Natural) return Boolean
   is
   begin
      if Pos < Source'First or Pos > Source'Last then
         return False;
      end if;
      return Source (Pos) = ASCII.CR;
   end Has_Cr_At_End_Of_Line;

   function Count_Entries (Source : String) return Natural
   is
      Count   : Natural := 0;
      At_Col0 : Boolean := True;
   begin
      for I in Source'Range loop
         pragma Loop_Invariant (Count <= Max_Entries);
         if Source (I) = ASCII.LF then
            At_Col0 := True;
         elsif At_Col0
           and then Source (I) /= ' '
           and then Source (I) /= ASCII.HT
           and then Source (I) /= ASCII.CR
         then
            --  A non-indented, non-blank line starts a new entry candidate.
            if Count < Max_Entries then
               Count := Count + 1;
            end if;
            At_Col0 := False;
         elsif Source (I) /= ASCII.LF and Source (I) /= ASCII.CR then
            At_Col0 := False;
         end if;
      end loop;
      return Count;
   end Count_Entries;

   function Is_Id_Start (C : Character) return Boolean is
     (C in 'A' .. 'Z' | 'a' .. 'z');

   function Is_Id_Char (C : Character) return Boolean is
     (Is_Id_Start (C) or else C in '0' .. '9' | '_' | '-');

   function Is_Entry_Start (C : Character) return Boolean is
     (Is_Id_Start (C) or else C = '-' or else C = '#');

   --  Source length bound with headroom: Len + 1 never overflows.
   subtype Len_Bound is Natural range 0 .. Max_Source_Length + 1;

   --  Hard line ending at Pos: LF, CRLF, or EOF. A lone CR is content,
   --  except a CR at EOF which ends the line (stripped).
   function At_Hard_EOL (Source : String; Pos : Natural; Len : Len_Bound) return Boolean is
     (Pos > Len
      or else Source (Pos) = ASCII.LF
      or else (Source (Pos) = ASCII.CR
               and then Pos < Len
               and then Source (Pos + 1) = ASCII.LF))
   --  A lone CR is content, not a line break (matches the reference:
   --  trailing lone CRs belong to the value, and the M1b pattern
   --  parser treats them as text).
     with Pre => Source'First = 1
       and then Source'Length = Len
       and then Pos in 1 .. Len + 1;

   --  Index of the first hard-EOL character at or after Pos, or Len + 1.
   function Line_Ends_At (Source : String; Pos : Natural; Len : Len_Bound) return Natural
     with Pre => Source'First = 1
       and then Source'Length = Len
       and then Pos in 1 .. Len + 1,
       Post => Line_Ends_At'Result in Pos .. Len + 1
         and then (Line_Ends_At'Result > Len
                   or else At_Hard_EOL (Source, Line_Ends_At'Result, Len))
   is
      P : Natural := Pos;
   begin
      while P <= Len and then not At_Hard_EOL (Source, P, Len) loop
         pragma Loop_Invariant (P in Pos .. Len);
         pragma Loop_Variant (Increases => P);
         P := P + 1;
      end loop;
      return P;
   end Line_Ends_At;

   function Line_Is_Blank (Source : String; Pos : Natural; Len : Len_Bound) return Boolean
     with Pre => Source'First = 1
       and then Source'Length = Len
       and then Pos in 1 .. Len + 1
   is
      L : Natural := Pos;
   begin
      while L <= Len and then Source (L) = ' ' loop
         pragma Loop_Invariant (L in Pos .. Len);
         pragma Loop_Variant (Increases => L);
         L := L + 1;
      end loop;
      return At_Hard_EOL (Source, L, Len);
   end Line_Is_Blank;

   --  True when an attribute (indent "." Identifier "=") starts at the
   --  indented line beginning at Pos. Never consumes input. Total:
   --  returns False unless Pos begins blank space followed by the
   --  attribute shape, so callers need no space precondition.
   function Attribute_Starts_At
     (Source : String; Pos : Natural; Len : Len_Bound) return Boolean
     with Pre => Source'First = 1
       and then Source'Length = Len
       and then Pos in 1 .. Len
   is
      P : Natural := Pos;
   begin
      while P <= Len and then Source (P) = ' ' loop
         pragma Loop_Invariant (P in Pos .. Len);
         pragma Loop_Variant (Increases => P);
         P := P + 1;
      end loop;
      if P > Len or else Source (P) /= '.' then
         return False;
      end if;
      P := P + 1;
      if P > Len or else not Is_Id_Start (Source (P)) then
         return False;
      end if;
      while P <= Len and then Is_Id_Char (Source (P)) loop
         pragma Loop_Invariant (P in Pos .. Len);
         pragma Loop_Variant (Increases => P);
         P := P + 1;
      end loop;
      while P <= Len and then Source (P) = ' ' loop
         pragma Loop_Invariant (P in Pos .. Len);
         pragma Loop_Variant (Increases => P);
         P := P + 1;
      end loop;
      return P <= Len and then Source (P) = '=';
   end Attribute_Starts_At;

   --  First non-space character of the line at Pos; NUL when the line has
   --  no content (blank, EOL, or EOF).
   function First_Content_Char
     (Source : String; Pos : Natural; Len : Len_Bound) return Character
     with Pre => Source'First = 1
       and then Source'Length = Len
       and then Pos in 1 .. Len + 1
   is
      P : Natural := Pos;
   begin
      while P <= Len and then Source (P) = ' ' loop
         pragma Loop_Invariant (P in Pos .. Len);
         pragma Loop_Variant (Increases => P);
         P := P + 1;
      end loop;
      if P > Len or else At_Hard_EOL (Source, P, Len) then
         return ASCII.NUL;
      end if;
      return Source (P);
   end First_Content_Char;

   procedure Parse_Resource
     (Source     : String;
      Entries    : out Entry_Array;
      Count      : out Natural;
      Junk_Count : out Natural)
   is
      Len        : constant Len_Bound := Source'Length;
      Pos        : Natural;
      Line       : Natural;
      Line_Start : Natural;
      N          : Natural;
      J          : Natural;

      --  Placeable nesting depth for raw value spans. Braces inside
      --  string literals do not count; strings never span lines.
      subtype Depth_Count is Natural range 0 .. Max_Source_Length;

      procedure Skip_Spaces
        with Pre  => Source'First = 1
          and then Pos in 1 .. Len + 1
          and then Line >= 1
          and then Line_Start in 1 .. Len + 1
          and then Line_Start <= Pos,
             Post => Pos in 1 .. Len + 1
               and then Pos >= Pos'Old
               and then Line >= 1
               and then Line_Start in 1 .. Len + 1
               and then Line_Start <= Pos
      is
         Entry_Pos : constant Natural := Pos;
      begin
         while Pos <= Len and then Source (Pos) = ' ' loop
            pragma Loop_Invariant (Pos in 1 .. Len + 1);
            pragma Loop_Invariant (Pos >= Entry_Pos);
            pragma Loop_Invariant (Line_Start <= Pos);
            pragma Loop_Variant (Increases => Pos);
            Pos := Pos + 1;
         end loop;
      end Skip_Spaces;

      --  Consume the line ending at E (a Line_Ends_At result for Pos).
      procedure Consume_Line (E : Natural)
        with Pre  => Source'First = 1
          and then Pos in 1 .. Len
          and then E in Pos .. Len + 1
          and then (E > Len or else At_Hard_EOL (Source, E, Len))
          and then Line >= 1
          and then Line_Start in 1 .. Len + 1
          and then Line_Start <= Pos,
             Post => Pos > Pos'Old
               and then Pos <= Len + 1
               and then Line_Start = Pos
               and then Line_Start <= Pos
               and then Line >= 1
               and then Line >= Line'Old
      is
      begin
         if E > Len then
            Pos := Len + 1;
         elsif Source (E) = ASCII.LF then
            Pos := E + 1;
         elsif E = Len then
            --  Lone CR at EOF: consume the single character.
            Pos := Len + 1;
         else
            Pos := E + 2;
         end if;
         Line_Start := Pos;
         if Pos <= Len and then Line < Natural'Last then
            Line := Line + 1;
         end if;
      end Consume_Line;

      procedure Skip_Blank_Lines
        with Pre  => Source'First = 1
          and then Pos in 1 .. Len + 1
          and then Line >= 1
          and then Line_Start in 1 .. Len + 1
          and then Line_Start <= Pos,
             Post => Pos in 1 .. Len + 1
               and then Pos >= Pos'Old
               and then Line >= 1
               and then Line_Start in 1 .. Len + 1
               and then Line_Start <= Pos
      is
         E : Natural;
         Entry_Pos : constant Natural := Pos;
      begin
         while Pos <= Len and then Line_Is_Blank (Source, Pos, Len) loop
            pragma Loop_Invariant (Pos >= Entry_Pos);
            pragma Loop_Invariant (Pos in 1 .. Len + 1);
            pragma Loop_Invariant (Line >= 1);
            pragma Loop_Invariant (Line_Start in 1 .. Len + 1);
            pragma Loop_Invariant (Line_Start <= Pos);
            pragma Loop_Variant (Increases => Pos);
            E := Line_Ends_At (Source, Pos, Len);
            Consume_Line (E);
         end loop;
      end Skip_Blank_Lines;

      procedure Parse_Identifier
        (Id     : in out Identifier_Text;
         Id_Len : out Identifier_Length;
         Ok     : out Boolean)
        with Pre  => Source'First = 1
          and then Pos in 1 .. Len
          and then Is_Id_Start (Source (Pos))
          and then Line >= 1
          and then Line_Start in 1 .. Len + 1
          and then Line_Start <= Pos,
             Post => Pos in 1 .. Len + 1
               and then Pos > Pos'Old
               and then Line >= 1
               and then Line_Start in 1 .. Len + 1
               and then Line_Start <= Pos
               and then (if Ok then Id_Len >= 1)
      is
         L     : Identifier_Length := 0;
         First : Natural := 1;
         Cap   : Identifier_Length := Max_Identifier_Length;
         Remaining : Natural := 1;
      begin
         Ok := False;
         Id_Len := 0;
         First := Pos;
         L := 1;
         Pos := Pos + 1;
         Remaining := Len - First + 1;
         if Remaining >= Max_Identifier_Length then
            Cap := Max_Identifier_Length;
         else
            Cap := Remaining;
         end if;
         --  Scan the identifier without touching Id, so the strictness
         --  proof never reasons about arrays. L counts consumed characters
         --  and never exceeds the remaining input, which the copy below
         --  relies on.
         while Pos <= Len
           and then Is_Id_Char (Source (Pos))
           and then L < Cap
         loop
            pragma Loop_Invariant (Pos in First + 1 .. Len + 1);
            pragma Loop_Invariant (L in 1 .. Cap);
            pragma Loop_Invariant (L = Pos - First);
            pragma Loop_Variant (Increases => Pos);
            L := L + 1;
            Pos := Pos + 1;
         end loop;
         if Pos <= Len and then Is_Id_Char (Source (Pos)) then
            return;
         end if;
         Ok := True;
         Id_Len := L;
         for I in 1 .. L loop
            pragma Loop_Invariant (I in 1 .. L);
            Id (I) := Source (First + I - 1);
         end loop;
      end Parse_Identifier;

      --  Scan First .. Last, tracking placeable nesting depth. Double
      --  quotes toggle string mode; a backslash skips the next character.
      procedure Scan_Depth
        (First, Last : Natural;
         Depth      : in out Depth_Count)
        with Pre => Source'First = 1
          and then Source'Length = Len
          and then First in 1 .. Len + 1
          and then Last in 0 .. Len
      is
         In_Str    : Boolean := False;
         Skip_Next : Boolean := False;
         C         : Character;
      begin
         for I in First .. Last loop
            C := Source (I);
            if Skip_Next then
               Skip_Next := False;
            elsif In_Str then
               if C = '\' then
                  Skip_Next := True;
               elsif C = '"' then
                  In_Str := False;
               end if;
            elsif C = '"' then
               In_Str := True;
            elsif C = '{' then
               if Depth < Depth_Count'Last then
                  Depth := Depth + 1;
               end if;
            elsif C = '}' then
               if Depth > 0 then
                  Depth := Depth - 1;
               end if;
            end if;
         end loop;
      end Scan_Depth;

      --  Consume the non-blank line at Pos into Span, updating End_Line /
      --  End_Col and scanning brace depth over the whole line. Tolerant of
      --  blank lines (yields an absent span); callers only pass content.
      --  The span starts at Pos even mid-indent: M1b needs the original
      --  indentation for its common-indent rule (same-line spaces after
      --  '=' are already skipped by callers, so only continuation
      --  indents are newly kept).
      procedure Consume_Content_Line
        (Span     : in out Text_Span;
         Depth    : in out Depth_Count;
         End_Line : in out Natural;
         End_Col  : in out Natural)
        with Pre  => Source'First = 1
          and then Pos in 1 .. Len
          and then Line >= 1
          and then Line_Start in 1 .. Len + 1
          and then Line_Start <= Pos,
             Post => Pos in 1 .. Len + 1
               and then Pos > Pos'Old
               and then Line >= 1
               and then Line_Start in 1 .. Len + 1
               and then Line_Start <= Pos
      is
         E : Natural;
      begin
         if not Is_Present (Span) then
            Span.First := Pos;
         end if;
         E := Line_Ends_At (Source, Pos, Len);
         Span.Last := E - 1;
         End_Line := Line;
         End_Col := (if E >= Line_Start then E - Line_Start else 0);
         Scan_Depth (Pos, E - 1, Depth);
         Consume_Line (E);
      end Consume_Content_Line;

      --  Consume indented continuation lines into Span, stopping before
      --  attributes, dot-lines, dedents, comments inside placeables, and
      --  EOF. A "{" line at column 0 joins the span (reference behavior
      --  for multi-line placeables); while brace depth is open, every
      --  line but a column-0 comment joins. Gap blank lines are consumed
      --  but never touch the span.
      procedure Consume_Continuation
        (Span     : in out Text_Span;
         Depth    : in out Depth_Count;
         End_Line : in out Natural;
         End_Col  : in out Natural)
        with Pre  => Source'First = 1
          and then Pos in 1 .. Len + 1
          and then Line >= 1
          and then Line_Start in 1 .. Len + 1
          and then Line_Start <= Pos,
             Post => Pos in 1 .. Len + 1
               and then Pos >= Pos'Old
               and then Line >= 1
               and then Line_Start in 1 .. Len + 1
               and then Line_Start <= Pos
      is
         Entry_Pos  : constant Natural := Pos;
         C          : Character;
      begin
         loop
            pragma Loop_Invariant (Pos in Entry_Pos .. Len + 1);
            pragma Loop_Invariant (Line >= 1);
            pragma Loop_Invariant (Line_Start in 1 .. Len + 1);
            pragma Loop_Invariant (Line_Start <= Pos);
            pragma Loop_Variant (Increases => Pos);
            Skip_Blank_Lines;
            exit when Pos > Len;
            if Depth = 0 then
               exit when Source (Pos) /= ' '
                 and then Source (Pos) /= '{';
               exit when Source (Pos) = ' '
                 and then Attribute_Starts_At (Source, Pos, Len);
               --  Block text cannot start with ".", "[", or "*" (EBNF
               --  indented_char); those lines end the value. Placeable
               --  lines inside selects are covered by Depth > 0 instead.
               C := First_Content_Char (Source, Pos, Len);
               exit when C = '.' or else C = '[' or else C = '*'
                 or else C = ASCII.NUL;
            else
               exit when Source (Pos) = '#';
               --  An unindented column-0 line needs a continuation
               --  reason: an open call paren or variant-list bracket
               --  (tracked below), or a structural opener/closer.
               --  Anything else (text, new entries, attributes)
               --  ends the span here instead of joining it.
               if Source (Pos) /= ' ' then
                  declare
                     Parens   : Natural := 0;
                     Brackets : Natural := 0;
                     P        : Natural;
                     Is_Arrow : Boolean := False;
                  begin
                     if Is_Present (Span) and then Span.First < Pos then
                        P := Span.First;
                        while P < Pos and then P <= Len loop
                           pragma Loop_Invariant (P in Span.First .. Pos);
                           pragma Loop_Invariant (Parens <= P);
                           pragma Loop_Invariant (Brackets <= P);
                           pragma Loop_Variant (Increases => P);
                           if Source (P) = '(' then
                              Parens := Parens + 1;
                           elsif Source (P) = ')' then
                              if Parens > 0 then
                                 Parens := Parens - 1;
                              end if;
                           elsif Source (P) = '[' then
                              Brackets := Brackets + 1;
                           elsif Source (P) = ']' then
                              if Brackets > 0 then
                                 Brackets := Brackets - 1;
                              end if;
                           end if;
                           P := P + 1;
                        end loop;
                     end if;
                     if Parens = 0 and then Brackets = 0 then
                        Is_Arrow :=
                          Source (Pos) = '-'
                          and then Pos < Len
                          and then Source (Pos + 1) = '>';
                        if not Is_Arrow
                          and then Source (Pos) /= '{'
                          and then Source (Pos) /= '}'
                          and then Source (Pos) /= '['
                          and then Source (Pos) /= '*'
                          and then Source (Pos) /= '$'
                        then
                           exit;
                        end if;
                     end if;
                  end;
               end if;
            end if;
            Consume_Content_Line (Span, Depth, End_Line, End_Col);
         end loop;
      end Consume_Continuation;

      procedure Parse_Attribute
        (Attr     : in out Attribute_Node;
         End_Line : in out Natural;
         End_Col  : in out Natural;
         Ok       : out Boolean)
        with Pre  => Source'First = 1
          and then Pos in 1 .. Len
          and then Attribute_Starts_At (Source, Pos, Len)
          and then Line >= 1
          and then Line_Start in 1 .. Len + 1
          and then Line_Start <= Pos,
             Post => Pos in 1 .. Len + 1
               and then (if Ok then Pos > Pos'Old)
               and then Line >= 1
               and then Line_Start in 1 .. Len + 1
               and then Line_Start <= Pos
      is
        L         : Identifier_Length := 0;
        Span      : Text_Span := (First => 0, Last => 0);
        Depth     : Depth_Count := 0;
        Start_Pos : constant Natural := Pos;
      begin
        Ok := False;
        Attr.Id_Len := 0;
         while Pos <= Len and then Source (Pos) = ' ' loop
            pragma Loop_Invariant (Pos in 1 .. Len);
            pragma Loop_Invariant (Pos >= Start_Pos);
            pragma Loop_Invariant (Line_Start <= Pos);
            Pos := Pos + 1;
         end loop;
         --  Pre guarantees the shape below; re-check defensively.
         if Pos > Len or else Source (Pos) /= '.' then
            return;
         end if;
        Pos := Pos + 1;
        if Pos > Len or else not Is_Id_Start (Source (Pos)) then
           return;
        end if;
        --  Identifier start verified: consume it first so every path
        --  below has advanced Pos. Attr.Id comes initialized from the
        --  caller; only elements 1 .. L are written here.
        Attr.Id (1) := Source (Pos);
        L := 1;
        Pos := Pos + 1;
        while Pos <= Len
          and then Is_Id_Char (Source (Pos))
          and then L < Max_Identifier_Length
        loop
           pragma Loop_Invariant (Pos >= 1);
           pragma Loop_Invariant (Pos <= Len + 1);
           pragma Loop_Invariant (Pos >= Start_Pos + 2);
           pragma Loop_Invariant (Line_Start <= Pos);
           pragma Loop_Variant (Increases => Pos);
           L := L + 1;
           Attr.Id (L) := Source (Pos);
           Pos := Pos + 1;
        end loop;
         if Pos <= Len and then Is_Id_Char (Source (Pos)) then
            return;
         end if;
         Skip_Spaces;
         if Pos > Len or else Source (Pos) /= '=' then
            return;
         end if;
         Pos := Pos + 1;
         Skip_Spaces;
         if not At_Hard_EOL (Source, Pos, Len) then
            Consume_Content_Line (Span, Depth, End_Line, End_Col);
         end if;
         Consume_Continuation (Span, Depth, End_Line, End_Col);
         if Pos = Start_Pos then
            --  No input consumed: cannot be a valid attribute.
            return;
         end if;
         if Depth /= 0 then
            --  Unclosed placeable: the attribute value is invalid.
            return;
         end if;
        if not Is_Present (Span) then
           return;
        end if;
        Attr.Id_Len := L;
        Attr.Value := Span;
        Ok := True;
      end Parse_Attribute;

      procedure Try_Entry
        (Is_Term : Boolean;
         Attach  : Text_Span;
         Node    : in out Entry_Node;
         Ok      : out Boolean)
        with Pre  => Source'First = 1
          and then Pos in 1 .. Len
          and then Line >= 1
          and then Line_Start in 1 .. Len + 1
          and then Line_Start <= Pos
          and then not Node'Constrained
          and then (if Is_Term then
                      Source (Pos) = '-'
                      and then Pos < Len
                      and then Is_Id_Start (Source (Pos + 1))
                    else Is_Id_Start (Source (Pos))),
             Post => Pos in 1 .. Len + 1
               and then (if Ok then Pos > Pos'Old)
               and then Line >= 1
               and then Line_Start in 1 .. Len + 1
               and then Line_Start <= Pos
      is
         Start_Pos   : constant Natural := Pos;
         Start_Line  : constant Natural := Line;
         End_Line    : Natural := Line;
         End_Col     : Natural := 1;
         Buf         : Identifier_Text := [others => ' '];
         L           : Identifier_Length := 0;
         Id_Ok       : Boolean;
         Value       : Text_Span := (First => 0, Last => 0);
         Depth       : Depth_Count := 0;
         Local_Attrs : Attribute_Array (1 .. Max_Attributes_Per_Entry);
         AC          : Natural range 0 .. Max_Attributes_Per_Entry := 0;
         Attr        : Attribute_Node :=
           (Id      => [others => ' '],
            Id_Len  => 0,
            Value   => (First => 0, Last => 0));
         Attr_Ok     : Boolean;
      begin
         Ok := False;
         if Is_Term then
            Pos := Pos + 1;
         end if;
         Parse_Identifier (Buf, L, Id_Ok);
         if not Id_Ok then
            return;
         end if;
         Skip_Spaces;
         if Pos > Len or else Source (Pos) /= '=' then
            return;
         end if;
         Pos := Pos + 1;
         Skip_Spaces;
         if not At_Hard_EOL (Source, Pos, Len) then
            Consume_Content_Line (Value, Depth, End_Line, End_Col);
         end if;
         loop
            pragma Loop_Invariant (Pos in Start_Pos + 1 .. Len + 1);
            pragma Loop_Invariant (Line >= 1);
            pragma Loop_Invariant (Line_Start in 1 .. Len + 1);
            pragma Loop_Invariant (Line_Start <= Pos);
            pragma Loop_Variant (Increases => Pos);
            Consume_Continuation (Value, Depth, End_Line, End_Col);
            exit when Pos > Len;
            if Source (Pos) = ' ' then
               --  Indented line: attribute or entry end.
               exit when not Attribute_Starts_At (Source, Pos, Len);
               if AC = Max_Attributes_Per_Entry then
                  return;
               end if;
               Parse_Attribute (Attr, End_Line, End_Col, Attr_Ok);
               if not Attr_Ok then
                  return;
               end if;
               AC := AC + 1;
               Local_Attrs (AC) := Attr;
            elsif Source (Pos) = '.'
              and then Attribute_Starts_At (Source, Pos, Len)
            then
               --  Column-0 attribute attaches to this entry.
               if AC = Max_Attributes_Per_Entry then
                  return;
               end if;
               Parse_Attribute (Attr, End_Line, End_Col, Attr_Ok);
               if not Attr_Ok then
                  return;
               end if;
               AC := AC + 1;
               Local_Attrs (AC) := Attr;
            elsif Source (Pos) = '.'
              and then not Is_Present (Value)
              and then AC = 0
            then
               --  Valueless entry whose value starts with '.'
               --  (e.g. key18's `.Value`): value content, not junk.
               Consume_Content_Line (Value, Depth, End_Line, End_Col);
            else
               exit;
            end if;
         end loop;
         if Pos = Start_Pos then
            --  No input consumed: cannot be a valid entry.
            return;
         end if;
         if Depth /= 0 then
            --  Unclosed placeable: the pattern is invalid.
            return;
         end if;
         if not Is_Present (Value) and then (Is_Term or else AC = 0) then
            return;
         end if;
         Node :=
           (Kind       => Message_Kind'(if Is_Term then Term else Message),
            Span       => (Start_Line, 1, End_Line, End_Col),
            Id         => Buf,
            Id_Len     => L,
            Value      => Value,
            Attached_Comment => Attach,
            Attrs      => Local_Attrs,
            Attr_Count => AC);
         Ok := True;
      end Try_Entry;

      procedure Parse_Comments
        (G_Kind    : in out Comment_Kind;
         G_Text    : in out Text_Span;
         G_First   : in out Natural;
         G_End     : in out Natural;
         G_End_Col : in out Natural;
         Ok        : out Boolean)
        with Pre  => Source'First = 1
          and then Pos in 1 .. Len
          and then Source (Pos) = '#'
          and then Line >= 1
          and then Line_Start in 1 .. Len + 1
          and then Line_Start <= Pos,
             Post => Pos in 1 .. Len + 1
               and then (if Ok then Pos > Pos'Old else Pos = Pos'Old)
               and then Line >= 1
               and then Line_Start in 1 .. Len + 1
               and then Line_Start <= Pos
      is
         H  : Natural := 0;
         Start_Pos : constant Natural := Pos;
         Q  : Natural;
         H2 : Natural;
         Q2 : Natural;
         E  : Natural;
      begin
         Ok := False;
         while H < 4 and then Pos + H <= Len
           and then Source (Pos + H) = '#'
         loop
            pragma Loop_Invariant (H <= 4);
            H := H + 1;
         end loop;
         if H = 0 or else H > 3 then
            return;
         end if;
         Q := Pos + H;
         if Q <= Len
           and then not At_Hard_EOL (Source, Q, Len)
           and then Source (Q) /= ' '
         then
            return;
         end if;
         G_Text.First := Pos;
         G_First := Line;
         E := Line_Ends_At (Source, Pos, Len);
         G_Text.Last := E - 1;
         G_End := Line;
         G_End_Col := (if E >= Line_Start then E - Line_Start else 0);
         Consume_Line (E);
         G_Kind :=
           (if H = 1 then Comment
            elsif H = 2 then Group_Comment
            else Resource_Comment);
         --  First Consume_Line strictly advanced Pos; cut history so the
         --  loop and post reason from this single point.
         pragma Assert_And_Cut (Pos in Start_Pos + 1 .. Len + 1
           and then Line >= 1
           and then Line_Start in 1 .. Len + 1
           and then Line_Start = Pos
           and then H in 1 .. 3);
         while Pos <= Len and then Source (Pos) = '#' loop
            pragma Loop_Invariant (Pos in Start_Pos + 1 .. Len);
            pragma Loop_Invariant (Line >= 1);
            pragma Loop_Invariant (Line_Start in 1 .. Len + 1);
            pragma Loop_Invariant (Line_Start <= Pos);
            pragma Loop_Variant (Increases => Pos);
            H2 := 0;
            while H2 < 4 and then Pos + H2 <= Len
              and then Source (Pos + H2) = '#'
            loop
               pragma Loop_Invariant (H2 <= 4);
               H2 := H2 + 1;
            end loop;
            exit when H2 /= H;
            Q2 := Pos + H2;
            exit when Q2 <= Len
              and then not At_Hard_EOL (Source, Q2, Len)
              and then Source (Q2) /= ' ';
            E := Line_Ends_At (Source, Pos, Len);
            G_Text.Last := E - 1;
            G_End := Line;
            G_End_Col := (if E >= Line_Start then E - Line_Start else 0);
            Consume_Line (E);
         end loop;
         Ok := True;
      end Parse_Comments;

      procedure Emit_Junk
        with Pre  => Source'First = 1
          and then Pos in 1 .. Len
          and then Entries'First = 1
          and then N < Entries'Length
          and then J <= N
          and then Line >= 1
          and then Line_Start in 1 .. Len + 1
          and then Line_Start <= Pos,
             Post => Pos in 1 .. Len + 1
               and then Pos > Pos'Old
               and then N = N'Old + 1
               and then J = J'Old + 1
               and then Line >= 1
               and then Line_Start in 1 .. Len + 1
               and then Line_Start <= Pos
      is
         E       : Natural;
         Start_Pos : constant Natural := Pos;
         N_Entry : constant Natural := N;
         J_Entry : constant Natural := J;
          J_First : constant Natural := Line;
          J_Col   : Natural;
          --  Last consumed line: the loop below may stop before an
          --  unconsumed entry/comment line or at end of input.
          J_End   : Natural := J_First;
       begin
          E := Line_Ends_At (Source, Pos, Len);
          J_Col := (if E >= Line_Start then E - Line_Start else 0);
          Consume_Line (E);
         --  First Consume_Line strictly advanced Pos and left Line_Start
         --  = Pos; cut history so the loop and post reason from here.
          pragma Assert_And_Cut (Pos in Start_Pos + 1 .. Len + 1
            and then Line >= 1
            and then Line_Start in 1 .. Len + 1
            and then Line_Start = Pos
            and then N = N_Entry
            and then J = J_Entry
            and then N < Entries'Length
            and then J <= N
            and then J_First <= Line);
          while Pos <= Len loop
             pragma Loop_Invariant (Pos in Start_Pos + 1 .. Len + 1);
             pragma Loop_Invariant (Line >= 1);
             pragma Loop_Invariant (Line_Start in 1 .. Len + 1);
             pragma Loop_Invariant (Line_Start <= Pos);
             pragma Loop_Invariant (J_End in J_First .. Line);
             pragma Loop_Variant (Increases => Pos);
             if Source (Pos) = '#' then
                --  A comment starts a new entry; it is not junk
                --  content (M1b: fixtures with invalid patterns keep
                --  their trailing comments separate).
                exit;
             elsif Line_Is_Blank (Source, Pos, Len) then
                --  Stamp the line before consuming: after Consume_Line,
                --  Line points past it, so Line - 1 reasoning needs a
                --  strict increase the prover cannot see here.
                J_End := Line;
                E := Line_Ends_At (Source, Pos, Len);
                J_Col := (if E >= Line_Start then E - Line_Start else 0);
                Consume_Line (E);
             elsif Is_Entry_Start (Source (Pos)) then
                exit;
             else
                J_End := Line;
                E := Line_Ends_At (Source, Pos, Len);
                J_Col := (if E >= Line_Start then E - Line_Start else 0);
                Consume_Line (E);
             end if;
          end loop;
          N := N + 1;
          J := J + 1;
          Entries (N) := (Kind => Junk, Span => (J_First, 1, J_End, J_Col));
      end Emit_Junk;

      C        : Character;
      Node     : Entry_Node := (Kind => Blank, Span => (0, 0, 0, 0));
      Entry_Ok : Boolean;
      G_Kind   : Comment_Kind := Comment;
      G_Text   : Text_Span := (First => 0, Last => 0);
      G_First  : Natural := 0;
      G_End    : Natural := 0;
      G_Col    : Natural := 0;
      G_Ok     : Boolean;
      S_Pos    : Natural;
      S_Line   : Natural;
      S_Start  : Natural;
   begin
      for I in Entries'Range loop
         Entries (I) := (Kind => Blank, Span => (0, 0, 0, 0));
      end loop;
      N := 0;
      J := 0;
      Pos := 1;
      Line := 1;
      Line_Start := 1;
      Skip_Blank_Lines;
      while Pos <= Len loop
         pragma Loop_Invariant (Pos in 1 .. Len);
         pragma Loop_Invariant (Line >= 1);
         pragma Loop_Invariant (Line_Start in 1 .. Len + 1);
         pragma Loop_Invariant (Line_Start <= Pos);
         pragma Loop_Invariant (N <= Entries'Length);
         pragma Loop_Invariant (J <= N);
         pragma Loop_Variant (Increases => Pos);
         exit when N = Entries'Length;
         C := Source (Pos);
         if C = '#' then
            Parse_Comments (G_Kind, G_Text, G_First, G_End, G_Col, G_Ok);
            if not G_Ok then
               Emit_Junk;
            elsif G_Kind = Comment
              and then Pos <= Len
              and then (Is_Id_Start (Source (Pos))
                        or else Source (Pos) = '-')
            then
               if Source (Pos) = '-'
                 and then (Pos = Len
                           or else not Is_Id_Start (Source (Pos + 1)))
               then
                  N := N + 1;
                  Entries (N) :=
                    (Kind => G_Kind,
                     Span => (G_First, 1, G_End, G_Col),
                     Text => G_Text);
                  exit when N = Entries'Length;
                  Emit_Junk;
               else
                  S_Pos := Pos;
                  S_Line := Line;
                  S_Start := Line_Start;
                  Try_Entry
                    (Is_Term => Source (Pos) = '-',
                     Attach  => G_Text,
                     Node    => Node,
                     Ok      => Entry_Ok);
                  if Entry_Ok then
                     N := N + 1;
                     Entries (N) := Node;
                  else
                     Pos := S_Pos;
                     Line := S_Line;
                     Line_Start := S_Start;
                     N := N + 1;
                     Entries (N) :=
                       (Kind => G_Kind,
                        Span => (G_First, 1, G_End, G_Col),
                        Text => G_Text);
                     exit when N = Entries'Length;
                     Emit_Junk;
                  end if;
               end if;
            else
               N := N + 1;
               Entries (N) :=
                 (Kind => G_Kind,
                  Span => (G_First, 1, G_End, G_Col),
                  Text => G_Text);
            end if;
         elsif Is_Id_Start (C) then
            S_Pos := Pos;
            S_Line := Line;
            S_Start := Line_Start;
            Try_Entry
              (Is_Term => False, Attach => (First => 0, Last => 0),
               Node    => Node, Ok => Entry_Ok);
            if Entry_Ok then
               N := N + 1;
               Entries (N) := Node;
            else
               Pos := S_Pos;
               Line := S_Line;
               Line_Start := S_Start;
               Emit_Junk;
            end if;
         elsif C = '-'
           and then Pos < Len
           and then Is_Id_Start (Source (Pos + 1))
         then
            S_Pos := Pos;
            S_Line := Line;
            S_Start := Line_Start;
            Try_Entry
              (Is_Term => True, Attach => (First => 0, Last => 0),
               Node    => Node, Ok => Entry_Ok);
            if Entry_Ok then
               N := N + 1;
               Entries (N) := Node;
            else
               Pos := S_Pos;
               Line := S_Line;
               Line_Start := S_Start;
               Emit_Junk;
            end if;
         else
            Emit_Junk;
         end if;
         Skip_Blank_Lines;
      end loop;
      Count := N;
      Junk_Count := J;
   end Parse_Resource;

end Fluent.Syntax;
