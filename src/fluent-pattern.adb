--  Copyright 2026 Ryan
--  SPDX-License-Identifier: Apache-2.0
--
--  Fluent.Pattern body — recursive-descent pattern parser over entry
--  value spans. See the spec for the contract; the EBNF is upstream
--  spec/fluent.ebnf at the pinned fixtures commit.
--
--  Termination note: every loop iteration consumes at least one input
--  character or returns (placeable success consumes two or more), so
--  parsing terminates on input exhaustion. Loops containing
--  subprogram calls carry no Loop_Variant (callee progress is
--  opaque to the prover); local scan loops do.

package body Fluent.Pattern with SPARK_Mode => On is

   Max_Parse_Depth : constant := 8;

   procedure Parse_Pattern
     (Source : String;
      Span   : Syntax.Text_Span;
      Tree   : out Pattern_Tree;
      Valid  : out Boolean)
   is
      --  Cursor over Source (absolute indices, matching span space).
      --  The bounds live in the subtypes, not in a precondition that
      --  nested helpers would have to re-prove: every analysis
      --  context then knows Span.First <= Pos <= Last + 1 and
      --  Last <= Source'Last, so index, range, and overflow checks
      --  discharge locally. Parse_Pattern's precondition supplies the
      --  facts needed to elaborate these two constraints.
      subtype Span_End is Natural
        range Span.First .. Natural'Min (Source'Last, Natural'Last - 1);
      Last : constant Span_End := Span.Last;
      subtype Cursor is Natural range Span.First .. Last + 1;
      Pos  : Cursor := Span.First;

      --  Common indent stripped from continuation lines. Computed
      --  over non-blank continuation lines before parsing.

      --  Brace depth: 0 at pattern top level. A '}' at depth 0 is a
      --  stray closer (invalid); deeper, it closes the placeable.
      Brace_Depth : Natural := 0;

      subtype Parse_Depth is Natural range 0 .. Max_Parse_Depth;
      subtype Scratch_Size is Natural range 0 .. Max_Elements;

      procedure Parse_Elements
        (In_Select  : Boolean;
         Scratch    : in out Element_Ref_Array;
         Scratch_Count : in out Scratch_Size;
         Ok         : out Boolean;
         Depth      : Parse_Depth;
         At_Line_Start : Boolean)
      with Pre => In_Span;
      procedure Parse_Placeable
        (Expr_Id : out Natural; Ok : out Boolean; Depth : Parse_Depth)
      with Pre => In_Span
        and then Pos <= Last
        and then Source (Pos) = '{';
      procedure Parse_Inline_Expression
        (Expr_Id : out Natural; Ok : out Boolean; Depth : Parse_Depth)
      with Pre => In_Span;

      function Is_Id_Start (C : Character) return Boolean is
        ((C in 'a' .. 'z') or else (C in 'A' .. 'Z'));

      function Is_Id_Char (C : Character) return Boolean is
        (Is_Id_Start (C) or else (C in '0' .. '9')
         or else C = '_' or else C = '-');

      function Is_Digit (C : Character) return Boolean is
        (C in '0' .. '9');

      function Is_Hex (C : Character) return Boolean is
        (Is_Digit (C) or else (C in 'a' .. 'f')
         or else (C in 'A' .. 'F'));

      --  Entering fact for the mutually recursive parser group. Those
      --  bodies are analysed separately (recursion), so the enclosing
      --  precondition must be restated; callers inside this body hold
      --  it through the cursor subtypes and loop invariants.
      function Source_Ctx return Boolean is
        (Source'First = 1
         and then Source'Length <= Syntax.Max_Source_Length
         and then Span.First >= 1
         and then Span.First <= Span.Last
         and then Span.First >= Source'First
         and then Span.Last <= Source'Last);

      function In_Span return Boolean is
        (Source_Ctx and then Pos in Span.First .. Last + 1);


      --  Function names are uppercase-led ([A-Z][A-Z0-9_-]*);
      --  anything else in callee position is invalid.
      function Valid_Function_Name (Id : Syntax.Text_Span) return Boolean
      with Pre => In_Span
        and then Syntax.Is_Present (Id)
        and then Id.First >= Span.First
        and then Id.Last <= Span.Last
      is
      begin
         if not Syntax.Is_Present (Id) then
            return False;
         end if;
         for I in Id.First .. Id.Last loop
            pragma Loop_Invariant (I in Id.First .. Id.Last);
            if I = Id.First then
               if Source (I) not in 'A' .. 'Z' then
                  return False;
               end if;
            elsif Source (I) not in 'A' .. 'Z'
              and then Source (I) not in '0' .. '9'
              and then Source (I) /= '_'
              and then Source (I) /= '-'
            then
               return False;
            end if;
         end loop;
         return True;
      end Valid_Function_Name;

      --  Line break at P per M1a's At_Hard_EOL: LF, or CRLF.
      --  A lone CR is content, never a break (the EBNF line_end has
      --  no lone CR, and the reference keeps trailing CRs as text).
      function At_Break (P : Cursor) return Boolean
      with Pre => Source_Ctx
      is
      begin
         if P > Source'Last or else P < Source'First then
            return False;
         end if;
         if Source (P) = ASCII.LF then
            return True;
         end if;
         if P < Source'Last
           and then Source (P) = ASCII.CR
           and then Source (P + 1) = ASCII.LF
         then
            return True;
         end if;
         return False;
      end At_Break;

      function At_Line_End return Boolean is
        (Pos <= Last and then At_Break (Pos))
      with Pre => In_Span,
        Post => At_Line_End'Result = (Pos <= Last and then At_Break (Pos));

      --  Consume one line break (CRLF as a unit).
      procedure Consume_Line_End
      with Pre => In_Span and then Pos <= Last and then At_Break (Pos),
        Post => Pos in Pos'Old + 1 .. Last + 1
      is
      begin
         if Source (Pos) = ASCII.CR then
            Pos := Pos + 1;
            if Pos <= Last and then Source (Pos) = ASCII.LF then
               Pos := Pos + 1;
            end if;
         else
            Pos := Pos + 1;
         end if;
      end Consume_Line_End;

      --  Skip spaces (blank_inline is space-only; tabs are content).
      procedure Skip_Spaces
      with Pre => In_Span,
        Post => Pos >= Pos'Old and then Pos <= Last + 1
      is
         Start : constant Cursor := Pos;
      begin
         while Pos <= Last
           and then Pos >= Source'First
           and then Source (Pos) = ' '
         loop
            pragma Loop_Invariant (Pos in Start .. Last + 1);
            pragma Loop_Variant (Increases => Pos);
            Pos := Pos + 1;
         end loop;
      end Skip_Spaces;



      --  Skip spaces and line breaks (EBNF blank).
      procedure Skip_Blank
      with Pre => In_Span,
        Post => Pos >= Pos'Old and then Pos <= Last + 1
      is
         Start : constant Cursor := Pos;
      begin
         loop
            Skip_Spaces;
            exit when Pos > Last or else not At_Line_End;
            Consume_Line_End;
            pragma Loop_Invariant (Pos in Start .. Last + 1);
            pragma Loop_Variant (Increases => Pos);
         end loop;
      end Skip_Blank;

      --  Pool appends fail closed when the tree is full.
      procedure Append_Element
        (E : Element_Node; Id : out Natural; Ok : out Boolean)
      with Post => (if Ok then Id = Tree.Element_Count
                    and then Id in 1 .. Max_Elements)
      is
      begin
         if Tree.Element_Count = Max_Elements then
            Ok := False;
            Id := 0;
         else
            Tree.Element_Count := Tree.Element_Count + 1;
            Tree.Elements (Tree.Element_Count) := E;
            Id := Tree.Element_Count;
            Ok := True;
         end if;
      end Append_Element;

      procedure Append_Expression
        (E : Expression_Node; Id : out Natural; Ok : out Boolean)
      with Post => (if Ok then Id = Tree.Expression_Count
                    and then Id in 1 .. Max_Expressions)
      is
      begin
         if Tree.Expression_Count = Max_Expressions then
            Ok := False;
            Id := 0;
         else
            Tree.Expression_Count := Tree.Expression_Count + 1;
            Tree.Expressions (Tree.Expression_Count) := E;
            Id := Tree.Expression_Count;
            Ok := True;
         end if;
      end Append_Expression;

      procedure Append_Variant
        (V : Variant_Node; Id : out Natural; Ok : out Boolean)
      with Post => (if Ok then Id = Tree.Variant_Count
                    and then Id in 1 .. Max_Variants)
      is
      begin
         if Tree.Variant_Count = Max_Variants then
            Ok := False;
            Id := 0;
         else
            Tree.Variant_Count := Tree.Variant_Count + 1;
            Tree.Variants (Tree.Variant_Count) := V;
            Id := Tree.Variant_Count;
            Ok := True;
         end if;
      end Append_Variant;

      procedure Append_Argument
        (A : Argument_Node; Id : out Natural; Ok : out Boolean)
      with Post => (if Ok then Id = Tree.Argument_Count
                    and then Id in 1 .. Max_Arguments)
      is
      begin
         if Tree.Argument_Count = Max_Arguments then
            Ok := False;
            Id := 0;
         else
            Tree.Argument_Count := Tree.Argument_Count + 1;
            Tree.Arguments (Tree.Argument_Count) := A;
            Id := Tree.Argument_Count;
            Ok := True;
         end if;
      end Append_Argument;

      --  Append one decoded character to the text pool.
      procedure Pool_Put (C : Character; Ok : out Boolean) is
      begin
         if Tree.Pool_Used = Max_Pooled_Text then
            Ok := False;
         else
            Tree.Pool_Used := Tree.Pool_Used + 1;
            Tree.Pool (Tree.Pool_Used) := C;
            Ok := True;
         end if;
      end Pool_Put;

      --  Identifier scan: [a-zA-Z] [a-zA-Z0-9_-]* within the length
      --  bound ( over-long identifiers fail instead of truncating).
      procedure Scan_Identifier
        (Id : out Syntax.Text_Span; Ok : out Boolean)
      with Pre => In_Span,
        Post => (if Ok then Syntax.Is_Present (Id)
                    and then Id.First >= Span.First
                    and then Id.Last <= Span.Last)
      is
         First : constant Positive := Pos;
      begin
         Ok := False;
         Id := (First => 0, Last => 0);
         if Pos > Last or else not Is_Id_Start (Source (Pos)) then
            return;
         end if;
         Pos := Pos + 1;
         while Pos <= Last and then Is_Id_Char (Source (Pos)) loop
            pragma Loop_Invariant (Pos in Span.First .. Last + 1);
            pragma Loop_Invariant (Pos > First);
            pragma Loop_Variant (Increases => Pos);
            Pos := Pos + 1;
         end loop;
         if Pos - First > Syntax.Max_Identifier_Length then
            return;
         end if;
         Id := (First => First, Last => Pos - 1);
         Ok := True;
      end Scan_Identifier;

      --  NumberLiteral: -? digits (. digits)? with a delimiter check
      --  so "12a" and "1.2.3" fail instead of truncating.
      procedure Scan_Number
        (Id : out Syntax.Text_Span; Ok : out Boolean)
      with Pre => In_Span,
        Post => (if Ok then Syntax.Is_Present (Id)
                    and then Id.First >= Span.First
                    and then Id.Last <= Span.Last)
      is
         First : constant Positive := Pos;
      begin
         Ok := False;
         Id := (First => 0, Last => 0);
         if Pos <= Last and then Source (Pos) = '-' then
            Pos := Pos + 1;
         end if;
         if Pos > Last or else not Is_Digit (Source (Pos)) then
            return;
         end if;
         while Pos <= Last and then Is_Digit (Source (Pos)) loop
            pragma Loop_Invariant (Pos in Span.First .. Last + 1);
            pragma Loop_Invariant (Pos >= First);
            pragma Loop_Variant (Increases => Pos);
            Pos := Pos + 1;
         end loop;
         if Pos <= Last and then Source (Pos) = '.' then
            if Pos >= Last or else not Is_Digit (Source (Pos + 1)) then
               return;
            end if;
            Pos := Pos + 1;
            while Pos <= Last and then Is_Digit (Source (Pos)) loop
               pragma Loop_Invariant (Pos in Span.First .. Last + 1);
               pragma Loop_Invariant (Pos >= First);
               pragma Loop_Variant (Increases => Pos);
               Pos := Pos + 1;
            end loop;
         end if;
         --  Delimiter: end, whitespace, line break, or a structural
         --  character. Anything else means the number runs on.
         if Pos <= Last then
            case Source (Pos) is
               when ' ' | ASCII.HT | ASCII.LF | ASCII.CR | '-' | '>'
                  | ')' | ',' | ']' | '}' | ':' | '(' =>
                  null;
               when others =>
                  return;
            end case;
         end if;
         Id := (First => First, Last => Pos - 1);
         Ok := True;
      end Scan_Number;

      --  StringLiteral with syntactic escape validation. Only \" \\
      --  \uXXXX \UXXXXXX are valid; anything else (including a line
      --  break) fails the pattern. Escapes stay verbatim: the value
      --  is the raw inner slice, quotes excluded.
      procedure Scan_String
        (Image : out Syntax.Text_Span;
         Ok    : out Boolean)
      is
      begin
         Ok := False;
         Image := (First => 0, Last => 0);
         Pos := Pos + 1;  --  opening quote (caller verified)
         declare
            First : constant Positive := Pos;
         begin
            loop
               if Pos > Last then
                  return;
               end if;
               if At_Line_End then
                  return;
               end if;
               if Source (Pos) = '"' then
                  Image := (First => First, Last => Pos - 1);
                  Pos := Pos + 1;
                  Ok := True;
                  return;
               elsif Source (Pos) = '\' then
                  Pos := Pos + 1;
                  if Pos > Last or else At_Line_End then
                     return;
                  end if;
                  case Source (Pos) is
                     when '"' | '\' =>
                        Pos := Pos + 1;
                     when 'u' =>
                        Pos := Pos + 1;
                        if Pos > Last or else Last - Pos < 3 then
                           return;
                        end if;
                        for K in 0 .. 3 loop
                           pragma Loop_Invariant (Pos in Span.First .. Last);
                           if not Is_Hex (Source (Pos + K)) then
                              return;
                           end if;
                        end loop;
                        Pos := Pos + 4;
                     when 'U' =>
                        Pos := Pos + 1;
                        if Pos > Last or else Last - Pos < 5 then
                           return;
                        end if;
                        for K in 0 .. 5 loop
                           pragma Loop_Invariant (Pos in Span.First .. Last);
                           if not Is_Hex (Source (Pos + K)) then
                              return;
                           end if;
                        end loop;
                        Pos := Pos + 6;
                     when others =>
                        return;
                  end case;
               else
                  Pos := Pos + 1;
               end if;
               pragma Loop_Invariant (Pos in Span.First .. Last + 1);
               pragma Loop_Invariant (Pos >= First);
               pragma Loop_Variant (Increases => Pos);
            end loop;
         end;
      end Scan_String;

      --  CallArguments: '(' blank? (Argument blank? ',' blank?)*
      --  Argument? blank? ')'. Named form is `id : literal`;
      --  positional form is any inline expression.
      procedure Parse_Call_Arguments
        (First_Arg : out Natural;
         Arg_Count : out Natural;
         Ok        : out Boolean;
         Depth     : Parse_Depth)
      with Pre => In_Span
        and then Pos <= Last
        and then Source (Pos) = '(',
        Post => First_Arg <= Max_Arguments
          and then Arg_Count <= Max_Arguments;

      procedure Parse_Call_Arguments
        (First_Arg : out Natural;
         Arg_Count : out Natural;
         Ok        : out Boolean;
         Depth     : Parse_Depth)
      is
         Arg        : Argument_Node;
         Id         : Natural;
         Step_Ok    : Boolean;
         Expr_Id    : Natural;
         Name       : Syntax.Text_Span;
         Save       : Cursor;
         Probe      : Cursor := Span.First;
         Seen_Named : Boolean := False;
         --  Scratch holds recorded argument indices (always >= 1,
         --  so re-reading them as pool indices is safe).
         type Scratch_Array is array (Argument_Index)
           of Positive range 1 .. Max_Arguments;
         A_Idx      : Scratch_Array := [others => 1];
         A_Count    : Natural range 0 .. Max_Arguments := 0;
         --  Literal scratch, hoisted out of the argument loop: composite
         --  locals inside the loop are rejected by the prover (object
         --  before loop invariant). Reassigned every use before read.
         Lit_Str    : Expression_Node (String_Literal);
         Lit_Num    : Expression_Node (Number_Literal);
         --  Name-compare scratch, hoisted out of the duplicate-name
         --  loop: a renaming with a variable index is illegal, and a
         --  composite local inside the loop is rejected by the prover
         --  (scalar copies are fine).
         Got_First  : Natural := 0;
         Got_Last   : Natural := 0;

         --  True when a previous named argument of this call has the
         --  same name text (duplicate names are invalid).
         procedure Name_Seen_Before
           (Want : Syntax.Text_Span;
            Seen : out Boolean)
         with Pre => In_Span
           and then Syntax.Is_Present (Want)
           and then Want.First >= Span.First
           and then Want.Last <= Span.Last
         is
         begin
            Seen := False;
            for A in 1 .. A_Count loop
               pragma Loop_Invariant (A in 1 .. A_Count);
               Got_First := Tree.Arguments (A_Idx (A)).Name.First;
               Got_Last := Tree.Arguments (A_Idx (A)).Name.Last;
               if Tree.Arguments (A_Idx (A)).Is_Named
                 and then Got_First >= 1
                 and then Got_First <= Got_Last
                 and then Got_Last <= Span.Last
                 and then Got_Last - Got_First
                   = Want.Last - Want.First
               then
                  declare
                     Same : Boolean := True;
                  begin
                     for K in 0 .. Want.Last - Want.First loop
                        pragma Loop_Invariant
                          (K in 0 .. Want.Last - Want.First);
                        exit when not Same;
                        if Source (Got_First + K)
                          /= Source (Want.First + K)
                        then
                           Same := False;
                        end if;
                     end loop;
                     if Same then
                        Seen := True;
                        return;
                     end if;
                  end;
               end if;
            end loop;
         end Name_Seen_Before;

         --  Commit this call's argument indices contiguously into
         --  Argument_Refs (nested calls interleave the node pool,
         --  so inline ranges would be wrong). Empty calls keep a
         --  null range.
         procedure Commit_Args (Done : out Boolean) is
         begin
            Done := False;
            First_Arg := 0;
            Arg_Count := 0;
            if A_Count = 0 then
               Done := True;
               return;
            end if;
            if A_Count > Max_Arguments - Tree.Argument_Ref_Count then
               return;
            end if;
            First_Arg := Tree.Argument_Ref_Count + 1;
            Arg_Count := A_Count;
            for K in 1 .. A_Count loop
               pragma Loop_Invariant (K in 1 .. A_Count);
               Tree.Argument_Refs (Tree.Argument_Ref_Count + K) :=
                 A_Idx (K);
            end loop;
            Tree.Argument_Ref_Count := Tree.Argument_Ref_Count + A_Count;
            Done := True;
         end Commit_Args;
      begin
         First_Arg := 0;
         Arg_Count := 0;
         Ok := False;
         if Depth = Max_Parse_Depth then
            return;
         end if;
         if Tree.Argument_Count = Max_Arguments then
            return;
         end if;
         Pos := Pos + 1;  --  opening paren (caller verified)
         Skip_Blank;
         if Pos > Last then
            return;
         end if;
         if Source (Pos) = ')' then
            Pos := Pos + 1;
            Ok := True;
            return;
         end if;
         loop
            --  Named-argument probe: identifier followed by ':'.
            --  Scan, look ahead, rewind when it is positional.
            Save := Pos;
            Arg :=
              (Is_Named => False, Name => (First => 0, Last => 0),
               Value    => 0);
            if Pos <= Last and then Is_Id_Start (Source (Pos)) then
               Scan_Identifier (Name, Step_Ok);
               if Step_Ok then
                  Probe := Pos;
                  loop
                     while Probe <= Last and then Source (Probe) = ' '
                     loop
                        pragma Loop_Invariant (Probe in Pos .. Last + 1);
                        pragma Loop_Variant (Increases => Probe);
                        Probe := Probe + 1;
                     end loop;
                     exit when Probe > Last or else not At_Break (Probe);
                     Probe := Probe + 1;
                     if Probe <= Last
                       and then Source (Probe - 1) = ASCII.CR
                       and then Source (Probe) = ASCII.LF
                     then
                        Probe := Probe + 1;
                     end if;
                     pragma Loop_Invariant (Probe in Pos .. Last + 1);
                  end loop;
                  if Probe <= Last and then Source (Probe) = ':' then
                     Arg.Is_Named := True;
                     Arg.Name := Name;
                     Pos := Probe + 1;
                     Skip_Blank;
                     if Pos > Last then
                        return;
                     end if;
                     if Source (Pos) = '"' then
                        Scan_String (Lit_Str.Image, Step_Ok);
                        if not Step_Ok then
                           return;
                        end if;
                        Append_Expression (Lit_Str, Expr_Id, Step_Ok);
                        if not Step_Ok then
                           return;
                        end if;
                        if Expr_Id > Max_Expressions then
                           return;
                        end if;
                        if Expr_Id > Max_Expressions then
                  return;
               end if;
               Arg.Value := Expr_Id;
                     elsif Source (Pos) = '-'
                       or else Is_Digit (Source (Pos))
                     then
                        Scan_Number (Lit_Num.Number, Step_Ok);
                        if not Step_Ok then
                           return;
                        end if;
                        Append_Expression (Lit_Num, Expr_Id, Step_Ok);
                        if not Step_Ok then
                           return;
                        end if;
                        if Expr_Id > Max_Expressions then
                           return;
                        end if;
                        Arg.Value := Expr_Id;
                     else
                        return;
                     end if;
                     --  Named arguments cannot repeat a name, and no
                     --  positional argument may follow a named one.
                     declare
                        Dup : Boolean := False;
                     begin
                        Name_Seen_Before (Arg.Name, Dup);
                        if Dup then
                           return;
                        end if;
                     end;
                     Seen_Named := True;
                  else
                     Pos := Save;
                  end if;
               else
                  Pos := Save;
               end if;
            end if;
            if not Arg.Is_Named then
               if Seen_Named then
                  return;
               end if;
               Pos := Save;
               Parse_Inline_Expression (Expr_Id, Step_Ok, Depth + 1);
               if not Step_Ok then
                  return;
               end if;
               if Expr_Id > Max_Expressions then
                  return;
               end if;
               Arg.Value := Expr_Id;
            end if;
            Append_Argument (Arg, Id, Step_Ok);
            if not Step_Ok then
               return;
            end if;
            if A_Count = Max_Arguments then
               return;
            end if;
            A_Idx (A_Count + 1) := Id;
            A_Count := A_Count + 1;
            Skip_Blank;
            if Pos > Last then
               return;
            end if;
            if Source (Pos) = ',' then
               Pos := Pos + 1;
               Skip_Blank;
               if Pos > Last then
                  return;
               end if;
               --  Trailing commas are accepted by the reference
               --  (e.g. one-argument = {FUN(1,)}) even though the
               --  EBNF does not list them.
               if Source (Pos) = ')' then
                  Pos := Pos + 1;
                  Commit_Args (Step_Ok);
                  Ok := Step_Ok;
                  return;
               end if;
            elsif Source (Pos) = ')' then
               Pos := Pos + 1;
               Commit_Args (Step_Ok);
               Ok := Step_Ok;
               return;
            else
               return;
            end if;
            pragma Loop_Invariant (Pos in Span.First .. Last + 1);
         end loop;
      end Parse_Call_Arguments;

      --  Select validation per the error fixtures: only literals,
      --  variables, function calls, and attributed terms (with no or
      --  empty arguments) are valid selectors. Bare terms,
      --  parameterized terms, plain or parameterized messages,
      --  nested placeables, and select expressions are not.
      function Valid_Selector (Expr_Id : Natural) return Boolean
      with Pre => Expr_Id in 1 .. Tree.Expression_Count
      is
         E : Expression_Node renames Tree.Expressions (Expr_Id);
      begin
         case E.Kind is
            when String_Literal | Number_Literal | Variable_Reference
               | Function_Reference =>
               return True;
            when Message_Reference =>
               return False;
            when Term_Reference =>
               --  fluent-syntax allows an attributed term (with or
               --  without a call) as a selector; the fixture
               --  `term-attr-callee-selector` is valid and covered.
               return E.Has_Term_Attribute;
            when Nested_Placeable | Select_Expression =>
               return False;
         end case;
      end Valid_Selector;

      procedure Parse_Variant_List
        (Selector  : Natural;
         Select_Id : out Natural;
         Ok        : out Boolean;
         Depth     : Parse_Depth)
      with Pre => In_Span
      is
          Has_Default : Boolean := False;
          V_Idx       : Variant_Ref_Array := [others => 0];
          V_Count     : Natural := 0;
          Step_Ok     : Boolean;
          --  Per-variant scratch, hoisted out of the loop body: composite
          --  locals inside the loop are rejected by the prover (object
          --  before loop invariant). All are reassigned every iteration
          --  before use (El_Scratch is explicitly cleared below).
          Loop_Key     : Syntax.Text_Span := (First => 0, Last => 0);
          Loop_V       : Variant_Node;
          Loop_Scratch : Element_Ref_Array := [others => 0];
          --  Select accumulator, hoisted out of Build_Select: a
          --  composite local inside that inlined loop helper is
          --  rejected by the prover (object before loop invariant).
          Sel_Accum   : Expression_Node (Select_Expression);

          --  Commit this select's variant indices contiguously into
          --  Variant_Refs (nested selects interleave the node pool,
          --  so inline ranges would be wrong).
          procedure Build_Select (Done : out Boolean) is
          begin
             Done := False;
             if not Has_Default then
                return;
             end if;
             if V_Count = 0 then
                return;
             end if;
             if V_Count > Max_Variants - Tree.Variant_Ref_Count then
                return;
             end if;
             for K in 1 .. V_Count loop
                pragma Loop_Invariant (K in 1 .. V_Count);
                Tree.Variant_Refs (Tree.Variant_Ref_Count + K) :=
                  V_Idx (K);
             end loop;
             Sel_Accum.Selector := Selector;
             Sel_Accum.First_Variant := Tree.Variant_Ref_Count + 1;
             Sel_Accum.Variant_Count := V_Count;
             Tree.Variant_Ref_Count := Tree.Variant_Ref_Count + V_Count;
             --  Feed Done directly: Step_Ok is a global of this nested
             --  procedure, so passing it as the out actual aliases.
             Append_Expression (Sel_Accum, Select_Id, Done);
          end Build_Select;

         --  Commit a variant value's element indices contiguously
         --  into Element_Refs.
         procedure Commit_Elements
           (Scratch : Element_Ref_Array;
            N       : Natural;
            First   : out Natural;
            Done    : out Boolean)
         is
         begin
            Done := False;
            First := 0;
            if N = 0 then
               return;
            end if;
            if N > Max_Elements - Tree.Element_Ref_Count then
               return;
            end if;
            First := Tree.Element_Ref_Count + 1;
            for K in 1 .. N loop
               Tree.Element_Refs (Tree.Element_Ref_Count + K) :=
                 Scratch (K);
            end loop;
            Tree.Element_Ref_Count := Tree.Element_Ref_Count + N;
            Done := True;
         end Commit_Elements;
      begin
         Select_Id := 0;
         Ok := False;
         if Depth = Max_Parse_Depth then
            return;
         end if;
         if Selector not in 1 .. Tree.Expression_Count then
            return;
         end if;
         Skip_Spaces;
         --  The variant list opens on a fresh line: the EBNF puts a
         --  line_end between "->" and the first variant.
         if Pos > Last or else not At_Line_End then
            return;
         end if;
         loop
            Consume_Line_End;
            Skip_Blank;
            if Pos > Last then
               return;
            end if;
            declare
               Is_Default : Boolean := False;
               Key_Kind   : Variant_Key_Kind := Identifier_Key;
               Id         : Natural;
               El_N       : Natural := 0;
               El_First   : Natural := 0;
            begin
               Loop_Scratch := [others => 0];
               if Source (Pos) = '*' then
                  if Has_Default then
                     return;
                  end if;
                  Has_Default := True;
                  Is_Default := True;
                  Pos := Pos + 1;
                  if Pos > Last then
                     return;
                  end if;
               elsif Source (Pos) = '}' then
                  Build_Select (Step_Ok);
                  Ok := Step_Ok;
                  return;
               elsif Source (Pos) /= '[' then
                  return;
               end if;
               --  VariantKey: '[' blank? (number | identifier)
               --  blank? ']'. The '*' default consumed its marker
               --  above; both forms share the bracket parse.
               if Source (Pos) /= '[' then
                  return;
               end if;
               Pos := Pos + 1;
               Skip_Blank;
               if Pos > Last then
                  return;
               end if;
               if Source (Pos) = '"'
                 or else Source (Pos) = '$'
                 or else Source (Pos) = '{'
               then
                  return;
               elsif Source (Pos) = '-'
                 or else Is_Digit (Source (Pos))
               then
                  Scan_Number (Loop_Key, Step_Ok);
                  if not Step_Ok then
                     return;
                  end if;
                  Key_Kind := Number_Key;
               else
                  Scan_Identifier (Loop_Key, Step_Ok);
                  if not Step_Ok then
                     return;
                  end if;
                  Key_Kind := Identifier_Key;
               end if;
               Skip_Blank;
               if Pos > Last or else Source (Pos) /= ']' then
                  return;
               end if;
               Pos := Pos + 1;
               Skip_Spaces;
               Parse_Elements
                 (In_Select => True, Scratch => Loop_Scratch,
                  Scratch_Count => El_N, Ok => Step_Ok,
                  Depth     => Depth + 1,
                  At_Line_Start => At_Line_End);
               if not Step_Ok or else El_N = 0 then
                  return;
               end if;
               Commit_Elements (Loop_Scratch, El_N, El_First, Step_Ok);
               if not Step_Ok then
                  return;
               end if;
               Loop_V :=
                 (Key_Kind      => Key_Kind, Key => Loop_Key,
                  First_Element => El_First,
                  Element_Count => El_N, Is_Default => Is_Default);
               Append_Variant (Loop_V, Id, Step_Ok);
               if not Step_Ok then
                  return;
               end if;
               if V_Count >= Max_Variants then
                  return;
               end if;
               V_Idx (V_Count + 1) := Id;
               V_Count := V_Count + 1;
               --  The value ran to its last line. The list
               --  continues on a fresh line; a span end stands in
               --  for the entry boundary's final line break.
               if Pos > Last then
                  Build_Select (Step_Ok);
                  Ok := Step_Ok;
                  return;
               elsif not At_Line_End then
                  if Source (Pos) /= '}' then
                     return;
                  end if;
                  --  A '}' here ends the list only after a line
                  --  break (the EBNF variant_list ends with
                  --  line_end); Value} is invalid. Scan back over
                  --  spaces for the break.
                  declare
                     Q         : Natural := Pos;
                     Had_Break : Boolean := False;
                  begin
                     while Q > Span.First and then Source (Q - 1) = ' ' loop
                        pragma Loop_Invariant (Q in Span.First .. Pos);
                        pragma Loop_Variant (Decreases => Q);
                        Q := Q - 1;
                     end loop;
                      if Q > Span.First then
                        if Source (Q - 1) = ASCII.LF then
                           Had_Break := True;
                        end if;
                     end if;
                     if not Had_Break then
                        return;
                     end if;
                  end;
                  Build_Select (Step_Ok);
                  Ok := Step_Ok;
                  return;
               end if;
            end;
            pragma Loop_Invariant (Pos in Span.First .. Last + 1);
            pragma Loop_Invariant (Pos <= Last);
            pragma Loop_Invariant (At_Line_End);
            pragma Loop_Invariant (V_Count <= Max_Variants);
         end loop;
      end Parse_Variant_List;

      procedure Parse_Inline_Expression
        (Expr_Id : out Natural; Ok : out Boolean; Depth : Parse_Depth)
      is
         Step_Ok : Boolean;
      begin
         Expr_Id := 0;
         Ok := False;
         if Depth = Max_Parse_Depth then
            return;
         end if;
         if Pos > Last then
            return;
         end if;
         if Source (Pos) = '"' then
            declare
               Lit : Expression_Node (String_Literal);
            begin
               Scan_String (Lit.Image, Step_Ok);
               if not Step_Ok then
                  return;
               end if;
               Append_Expression (Lit, Expr_Id, Step_Ok);
               Ok := Step_Ok;
               return;
            end;
         elsif Source (Pos) = '-'
           and then Pos < Last
           and then Is_Digit (Source (Pos + 1))
         then
            declare
               Lit : Expression_Node (Number_Literal);
            begin
               Scan_Number (Lit.Number, Step_Ok);
               if not Step_Ok then
                  return;
               end if;
               Append_Expression (Lit, Expr_Id, Step_Ok);
               Ok := Step_Ok;
               return;
            end;
         elsif Is_Digit (Source (Pos)) then
            declare
               Lit : Expression_Node (Number_Literal);
            begin
               Scan_Number (Lit.Number, Step_Ok);
               if not Step_Ok then
                  return;
               end if;
               Append_Expression (Lit, Expr_Id, Step_Ok);
               Ok := Step_Ok;
               return;
            end;
         elsif Source (Pos) = '$' then
            Pos := Pos + 1;
            declare
               Id : Syntax.Text_Span;
               Vr : Expression_Node (Variable_Reference);
            begin
               Scan_Identifier (Id, Step_Ok);
               if not Step_Ok then
                  return;
               end if;
               Vr.Variable := Id;
               Append_Expression (Vr, Expr_Id, Step_Ok);
               Ok := Step_Ok;
               return;
            end;
         elsif Source (Pos) = '-' then
            Pos := Pos + 1;
            declare
               Id  : Syntax.Text_Span;
               Trm : Expression_Node (Term_Reference);
            begin
               Scan_Identifier (Id, Step_Ok);
               if not Step_Ok then
                  return;
               end if;
               Trm.Term := Id;
               if Pos <= Last and then Source (Pos) = '.' then
                  Pos := Pos + 1;
                  Scan_Identifier (Id, Step_Ok);
                  if not Step_Ok then
                     return;
                  end if;
                  Trm.Has_Term_Attribute := True;
                  Trm.Term_Attribute := Id;
               end if;
               if Pos > Last or else Source (Pos) /= '(' then
                  --  Same leading-blank rule as function calls.
                  declare
                     Save_Term_End : constant Positive := Pos;
                  begin
                     Skip_Blank;
                     if Pos > Last or else Source (Pos) /= '(' then
                        Pos := Save_Term_End;
                     end if;
                  end;
               end if;
               if Pos <= Last and then Source (Pos) = '(' then
                  Parse_Call_Arguments
                    (Trm.First_Argument, Trm.Argument_Count, Step_Ok,
                     Depth + 1);
                  if not Step_Ok then
                     return;
                  end if;
                  Trm.Has_Arguments := True;
               end if;
               Append_Expression (Trm, Expr_Id, Step_Ok);
               Ok := Step_Ok;
               return;
            end;
         elsif Is_Id_Start (Source (Pos)) then
            declare
               Id  : Syntax.Text_Span;
               Fn  : Expression_Node (Function_Reference);
               Msg : Expression_Node (Message_Reference);
            begin
               Scan_Identifier (Id, Step_Ok);
               if not Step_Ok then
                  return;
               end if;
               if Pos > Last or else Source (Pos) /= '(' then
                  --  CallArguments allows leading blank (CallArguments
                  --  ::= blank? "("), so a line break may separate
                  --  the name from the paren. Rewind when it does
                  --  not, so message parsing sees the exact input.
                  declare
                     Save_Id_End : constant Positive := Pos;
                  begin
                     Skip_Blank;
                     if Pos > Last or else Source (Pos) /= '(' then
                        Pos := Save_Id_End;
                     end if;
                  end;
               end if;
               if Pos <= Last and then Source (Pos) = '(' then
                  if not Valid_Function_Name (Id) then
                     return;
                  end if;
                  Fn.Function_Name := Id;
                  Parse_Call_Arguments
                    (Fn.First_Function_Argument,
                     Fn.Function_Argument_Count, Step_Ok, Depth + 1);
                  if not Step_Ok then
                     return;
                  end if;
                  Append_Expression (Fn, Expr_Id, Step_Ok);
                  Ok := Step_Ok;
                  return;
               end if;
               Msg.Message := Id;
               if Pos <= Last and then Source (Pos) = '.' then
                  Pos := Pos + 1;
                  Scan_Identifier (Id, Step_Ok);
                  if not Step_Ok then
                     return;
                  end if;
                  Msg.Has_Attribute := True;
                  Msg.Message_Attribute := Id;
               end if;
               if Pos <= Last and then Source (Pos) = '(' then
                  --  Messages cannot be parameterized.
                  return;
               end if;
               Append_Expression (Msg, Expr_Id, Step_Ok);
               Ok := Step_Ok;
               return;
            end;
         elsif Source (Pos) = '{' then
            declare
               Inner : Natural := 0;
               Nest  : Expression_Node (Nested_Placeable);
            begin
               Parse_Placeable (Inner, Step_Ok, Depth + 1);
               if not Step_Ok then
                  return;
               end if;
               if Inner > Max_Expressions then
                  return;
               end if;
               Nest.Inner := Inner;
               Append_Expression (Nest, Expr_Id, Step_Ok);
               Ok := Step_Ok;
               return;
            end;
         else
            return;
         end if;
      end Parse_Inline_Expression;

      procedure Parse_Placeable
        (Expr_Id : out Natural; Ok : out Boolean; Depth : Parse_Depth)
      is
         E       : Natural := 0;
         Sel     : Natural := 0;
         Step_Ok : Boolean;
      begin
         Expr_Id := 0;
         Ok := False;
         if Depth = Max_Parse_Depth then
            return;
         end if;
         Pos := Pos + 1;  --  opening brace (caller verified)
         if Brace_Depth = Natural'Last then
            return;
         end if;
         Brace_Depth := Brace_Depth + 1;
         Skip_Blank;
         if Pos > Last then
            if Brace_Depth > 0 then
               Brace_Depth := Brace_Depth - 1;
            end if;
            return;
         end if;
         --  Inline expressions include nested placeables, which wrap
         --  each level in a Nested_Placeable node.
         Parse_Inline_Expression (E, Step_Ok, Depth + 1);
         if not Step_Ok then
            if Brace_Depth > 0 then
               Brace_Depth := Brace_Depth - 1;
            end if;
            return;
         end if;
         Skip_Blank;
         if Pos > Last then
            if Brace_Depth > 0 then
               Brace_Depth := Brace_Depth - 1;
            end if;
            return;
         end if;
         if Source (Pos) = '-' then
            if Pos >= Last or else Source (Pos + 1) /= '>' then
               if Brace_Depth > 0 then
                  Brace_Depth := Brace_Depth - 1;
               end if;
               return;
            end if;
            Pos := Pos + 2;
            if E not in 1 .. Tree.Expression_Count
              or else not Valid_Selector (E)
            then
               if Brace_Depth > 0 then
                  Brace_Depth := Brace_Depth - 1;
               end if;
               return;
            end if;
            Parse_Variant_List (E, Sel, Step_Ok, Depth + 1);
            if not Step_Ok then
               if Brace_Depth > 0 then
                  Brace_Depth := Brace_Depth - 1;
               end if;
               return;
            end if;
            E := Sel;
         else
            --  Term attributes cannot stand alone in a placeable
            --  (they are selector-only); message attributes can.
            if E in 1 .. Tree.Expression_Count
              and then Tree.Expressions (E).Kind = Term_Reference
              and then Tree.Expressions (E).Has_Term_Attribute
            then
               if Brace_Depth > 0 then
                  Brace_Depth := Brace_Depth - 1;
               end if;
               return;
            end if;
         end if;
         Skip_Blank;
         if Pos > Last or else Source (Pos) /= '}' then
            if Brace_Depth > 0 then
               Brace_Depth := Brace_Depth - 1;
            end if;
            return;
         end if;
         Pos := Pos + 1;
         if Brace_Depth > 0 then
            Brace_Depth := Brace_Depth - 1;
         end if;
         Expr_Id := E;
         Ok := True;
      end Parse_Placeable;

      procedure Parse_Elements
        (In_Select  : Boolean;
         Scratch    : in out Element_Ref_Array;
         Scratch_Count : in out Scratch_Size;
         Ok         : out Boolean;
         Depth      : Parse_Depth;
         At_Line_Start : Boolean)
      is
          Text_Open      : Boolean := False;
          Text_Start     : Natural := 0;
          --  Common indent for the whole value: the minimum indent
          --  over the value's own non-blank lines (first line only
          --  for a fresh start). Shed line by line while parsing, so
          --  the pool already holds dedented text.
          Min_Indent     : Natural := 0;
          Line_Start     : Boolean := At_Line_Start;
          Step_Ok        : Boolean := True;
         E_Id           : Natural := 0;
         El             : Element_Node :=
           (Kind     => Text_Element, Text_Off => 0, Text_Len => 0,
            Expr     => 0);

          procedure Open_Text is
          begin
             if not Text_Open then
                Text_Open := True;
                Text_Start := Tree.Pool_Used;
             end if;
          end Open_Text;

           --  Pre-scan [Pos .. Last] for the value's common indent.
           --  Only the value's own lines vote: lines nested inside
           --  placeables are skipped via brace depth (string-aware),
           --  and a line-start '[', '*' or '}' at depth zero ends the
           --  value, mirroring the main loop's range exits.
           function Scan_Min_Indent (Fresh_First : Boolean) return Natural is
              Q     : Natural := Pos;
              Min   : Natural := Natural'Last;
              Depth : Natural := 0;
              First : Boolean := True;
              Done  : Boolean := False;
           begin
              while Q <= Last and then not Done loop
                 pragma Loop_Invariant (Q in Pos .. Last + 1);
                 pragma Loop_Variant (Increases => Q);
                 declare
                    At_Begin : constant Boolean := (not First) or Fresh_First;
                    Indent   : Natural := 0;
                    R        : Natural := Q;
                 begin
                    if At_Begin then
                       while R <= Last and then Source (R) = ' ' loop
                          pragma Loop_Invariant (R in Q .. Last + 1);
                          pragma Loop_Invariant (Indent = R - Q);
                          pragma Loop_Variant (Increases => R);
                          R := R + 1;
                          Indent := Indent + 1;
                       end loop;
                    end if;
                    if R > Last or else At_Break (R) then
                       --  Blank line: no vote. Skip its break.
                       Q := R;
                       if Q <= Last then
                          if Source (Q) = ASCII.CR then
                             Q := Q + 1;
                             if Q <= Last
                               and then Source (Q) = ASCII.LF
                             then
                                Q := Q + 1;
                             end if;
                          else
                             Q := Q + 1;
                          end if;
                       end if;
                    else
                       if At_Begin and then Depth = 0 then
                          if Source (R) = '[' or else Source (R) = '*' then
                             --  Next variant: not part of this value.
                             Done := True;
                          elsif Source (R) = '}' then
                             --  Closes the enclosing construct.
                             Done := True;
                          elsif Indent < Min then
                             Min := Indent;
                          end if;
                       end if;
                       if not Done then
                          declare
                             S      : Natural := R;
                             In_Str : Boolean := False;
                             Esc    : Natural := 0;
                          begin
                             while S <= Last
                               and then not Done
                               and then not At_Break (S)
                             loop
                                pragma Loop_Invariant (S in R .. Last + 1);
                                pragma Loop_Variant (Increases => S);
                                if Esc > 0 then
                                   Esc := Esc - 1;
                                elsif In_Str then
                                   if Source (S) = '"' then
                                      In_Str := False;
                                   elsif Source (S) = '\' then
                                      if S + 1 <= Last
                                        and then Source (S + 1) = 'u'
                                      then
                                         Esc := 5;
                                      elsif S + 1 <= Last
                                        and then Source (S + 1) = 'U'
                                      then
                                         Esc := 7;
                                      else
                                         Esc := 1;
                                      end if;
                                   end if;
                                elsif Source (S) = '"' and then Depth > 0 then
                                   In_Str := True;
                                elsif Source (S) = '{' then
                                   if Depth = Natural'Last then
                                      Done := True;
                                   else
                                      Depth := Depth + 1;
                                   end if;
                                elsif Source (S) = '}' then
                                   if Depth = 0 then
                                      Done := True;
                                   else
                                      Depth := Depth - 1;
                                   end if;
                                end if;
                                S := S + 1;
                             end loop;
                             Q := S;
                             if Q <= Last and then not Done then
                                if Source (Q) = ASCII.CR then
                                   Q := Q + 1;
                                   if Q <= Last
                                     and then Source (Q) = ASCII.LF
                                   then
                                      Q := Q + 1;
                                   end if;
                                else
                                   Q := Q + 1;
                                end if;
                             end if;
                          end;
                       end if;
                    end if;
                    First := False;
                 end;
              end loop;
              if Min = Natural'Last then
                 Min := 0;
              end if;
              return Min;
           end Scan_Min_Indent;

          --  Emit the open text run. The pool holds already-dedented
          --  text (common indent shed during parsing); this drops
          --  trailing structure unless Keep_Breaks holds (text
          --  continues into a placeable). Always sets Step_Ok. Runs
          --  with no text content are dropped, never emitted.
          procedure Flush_Text (Keep_Breaks : Boolean) is
          begin
             Step_Ok := True;
             if not Text_Open then
                return;
             end if;
             Text_Open := False;
              if not Keep_Breaks then
                 --  Trailing whitespace (breaks, spaces, tabs) is
                 --  structure, not text. One loop: spaces may follow
                 --  the last break (e.g. indentation before '}').
                 while Tree.Pool_Used > Text_Start
                   and then (Tree.Pool (Tree.Pool_Used) = ASCII.LF
                             or else Tree.Pool (Tree.Pool_Used) = ' '
                             or else Tree.Pool (Tree.Pool_Used) = ASCII.HT)
                 loop
                    pragma Loop_Variant (Decreases => Tree.Pool_Used);
                    Tree.Pool_Used := Tree.Pool_Used - 1;
                 end loop;
              end if;
             if Tree.Pool_Used <= Text_Start then
                return;
             end if;
             El :=
               (Kind     => Text_Element, Text_Off => Text_Start,
                Text_Len => Tree.Pool_Used - Text_Start, Expr => 0);
             Append_Element (El, E_Id, Step_Ok);
             if Step_Ok and then Scratch_Count < Max_Elements then
                Scratch (Scratch_Count + 1) := E_Id;
                Scratch_Count := Scratch_Count + 1;
             end if;
          end Flush_Text;

      begin
         Ok := False;
         if Depth = Max_Parse_Depth then
            return;
         end if;
         if Tree.Element_Count = Max_Elements then
            return;
         end if;
          --  Leading blank lines are structural, not text. Unlike
          --  Skip_Blank, the first content line keeps its indent for
          --  the pre-scan; the value's common indent is shed below.
          declare
             Mark          : Positive := Pos;
             Skipped_Break : Boolean := False;
          begin
             while Pos <= Last loop
                pragma Loop_Invariant (Pos in Span.First .. Last + 1);
                pragma Loop_Invariant (Mark in Span.First .. Last + 1);
                pragma Loop_Variant (Increases => Pos);
                Mark := Pos;
                while Pos <= Last and then Source (Pos) = ' ' loop
                   pragma Loop_Invariant (Pos in Mark .. Last + 1);
                   pragma Loop_Variant (Increases => Pos);
                   Pos := Pos + 1;
                end loop;
                exit when Pos > Last or else not At_Line_End;
                Consume_Line_End;
                Skipped_Break := True;
             end loop;
             if Pos <= Last and then Mark <= Last then
                Pos := Mark;
             end if;
             if Pos <= Last then
                declare
                   Fresh   : constant Boolean :=
                     At_Line_Start or Skipped_Break;
                   Skipped : Natural := 0;
                begin
                   Min_Indent := Scan_Min_Indent (Fresh);
                   if Fresh then
                      while Pos <= Last
                        and then Source (Pos) = ' '
                        and then Skipped < Min_Indent
                      loop
                         pragma Loop_Invariant
                           (Pos in Span.First .. Last + 1);
                         pragma Loop_Invariant (Skipped <= Min_Indent);
                         pragma Loop_Variant (Increases => Pos);
                         Pos := Pos + 1;
                         Skipped := Skipped + 1;
                      end loop;
                   end if;
                end;
             end if;
          end;
         loop
            if Pos > Last then
               Flush_Text (Keep_Breaks => False);
               Ok := Step_Ok;
               return;
            end if;
            if Source (Pos) = '{' then
               Flush_Text (Keep_Breaks => True);
               if not Step_Ok then
                  Ok := False;
                  return;
               end if;
               Parse_Placeable (E_Id, Step_Ok, Depth + 1);
               if not Step_Ok then
                  Ok := False;
                  return;
               end if;
               El :=
                 (Kind     => Placeable, Text_Off => 0, Text_Len => 0,
                  Expr => (if E_Id > Max_Expressions
                           then Max_Expressions else E_Id));
               Append_Element (El, E_Id, Step_Ok);
               if not Step_Ok then
                  Ok := False;
                  return;
               end if;
               if Scratch_Count < Max_Elements then
                  Scratch (Scratch_Count + 1) := E_Id;
                  Scratch_Count := Scratch_Count + 1;
               end if;
               Line_Start := False;
            elsif Source (Pos) = '}' then
               if Brace_Depth = 0 then
                  --  Stray closer at pattern top level.
                  Ok := False;
                  return;
               end if;
               --  Closes the enclosing placeable: end this range
               --  with trailing breaks dropped. The caller consumes
               --  the '}'.
               Flush_Text (Keep_Breaks => False);
               Ok := Step_Ok;
               return;
            elsif At_Line_End then
               --  Pure lookahead for a variant terminator: a line
               --  starting with '[' or '*' ends the range, leaving
               --  the break unconsumed for the variant list.
               declare
                  Q         : Natural := Pos;
                  Is_Terminator : Boolean := False;
               begin
                  if Source (Q) = ASCII.CR then
                     Q := Q + 1;
                     if Q <= Last and then Source (Q) = ASCII.LF then
                        Q := Q + 1;
                     end if;
                  else
                     Q := Q + 1;
                  end if;
                  while Q <= Last and then Source (Q) = ' ' loop
                     pragma Loop_Invariant (Q in Pos .. Last + 1);
                     pragma Loop_Variant (Increases => Q);
                     Q := Q + 1;
                  end loop;
                  if In_Select
                    and then Q <= Last
                    and then
                      (Source (Q) = '[' or else Source (Q) = '*')
                  then
                     Is_Terminator := True;
                  end if;
                  if Is_Terminator then
                     Flush_Text (Keep_Breaks => False);
                     Ok := Step_Ok;
                     return;
                  end if;
               end;
                --  Text continuation: the break is a newline in the
                --  text. A blank line sheds all its spaces; a content
                --  line sheds the value's common indent, and any
                --  further spaces are relative indent (text).
                Open_Text;
                Pool_Put (ASCII.LF, Step_Ok);
                if not Step_Ok then
                   Ok := False;
                   return;
                end if;
                Consume_Line_End;
                declare
                   Q : Natural := Pos;
                begin
                   while Q <= Last and then Source (Q) = ' ' loop
                      pragma Loop_Invariant (Q in Pos .. Last + 1);
                      pragma Loop_Variant (Increases => Q);
                      Q := Q + 1;
                   end loop;
                   if Q > Last or else At_Break (Q) then
                      --  Blank line: drop its spaces.
                      Pos := Q;
                   else
                      declare
                         Skipped : Natural := 0;
                      begin
                         while Pos <= Last
                           and then Source (Pos) = ' '
                           and then Skipped < Min_Indent
                         loop
                            pragma Loop_Invariant
                              (Pos in Span.First .. Last + 1);
                            pragma Loop_Invariant (Skipped <= Min_Indent);
                            pragma Loop_Variant (Increases => Pos);
                            Pos := Pos + 1;
                            Skipped := Skipped + 1;
                         end loop;
                      end;
                   end if;
                end;
                Line_Start := True;
            elsif Line_Start
              and then
                (Source (Pos) = '[' or else Source (Pos) = '*'
                 or else Source (Pos) = '.')
            then
               --  Reached only at a range start (the in-loop case
               --  exits above): a variant key where no select is
               --  open, or an attribute line inside a value.
               Ok := False;
               return;
            else
               Open_Text;
               Pool_Put (Source (Pos), Step_Ok);
               if not Step_Ok then
                  Ok := False;
                  return;
               end if;
               Pos := Pos + 1;
               --  Indent spaces keep the line-start status so a
               --  marker after indentation still terminates.
               if Source (Pos - 1) /= ' ' then
                  Line_Start := False;
               end if;
            end if;
            pragma Loop_Invariant (Pos in Span.First .. Last + 1);
         end loop;
      end Parse_Elements;



   begin
      --  Reset the pool counters explicitly: Tree is an out parameter
      --  and Validate_Resource reuses one tree across entries, so the
      --  slots must start at zero without a whole-record aggregate
      --  (the aggregate is prover poison). Slots are written before
      --  they are referenced, so only the counters need clearing.
      Tree.Elements := [others => <>];
      Tree.Expressions := [others => <>];
      Tree.Variants := [others => <>];
      Tree.Arguments := [others => <>];
      Tree.Element_Refs := [others => 0];
      Tree.Variant_Refs := [others => 0];
      Tree.Argument_Refs := [others => 0];
      Tree.Pool := [others => ' '];
      Tree.Element_Count := 0;
      Tree.Expression_Count := 0;
      Tree.Variant_Count := 0;
      Tree.Argument_Count := 0;
      Tree.Element_Ref_Count := 0;
      Tree.Variant_Ref_Count := 0;
      Tree.Argument_Ref_Count := 0;
      Tree.Pool_Used := 0;
      Tree.First_Root_Element := 0;
      Tree.Root_Element_Count := 0;
      Valid := False;
      Pos := Span.First;
      Brace_Depth := 0;
      declare
         Root_Scratch : Element_Ref_Array := [others => 0];
         Root_N       : Natural := 0;
         Step_Ok      : Boolean := False;
      begin
         Parse_Elements
           (In_Select => False, Scratch => Root_Scratch,
            Scratch_Count => Root_N,
            Ok        => Step_Ok, Depth => 0,
            At_Line_Start => Span.First = 1
              or else Source (Span.First - 1) = ASCII.LF);
         if Step_Ok and then Root_N > 0 then
            if Root_N > Max_Elements - Tree.Element_Ref_Count then
               return;
            end if;
            Tree.First_Root_Element := Tree.Element_Ref_Count + 1;
            Tree.Root_Element_Count := Root_N;
            for K in 1 .. Root_N loop
               pragma Loop_Invariant (K in 1 .. Root_N);
               Tree.Element_Refs (Tree.Element_Ref_Count + K) :=
                 Root_Scratch (K);
            end loop;
            Tree.Element_Ref_Count := Tree.Element_Ref_Count + Root_N;
            Valid := True;
         end if;
      end;
   end Parse_Pattern;

   procedure Validate_Resource
     (Source  : String;
      Entries : in out Syntax.Entry_Array;
      Count   : in out Natural)
   is
      --  Facts the contracted helpers need: they are analyzed apart
      --  from this body, so the enclosing precondition does not reach
      --  them.
      function Bounds_Ok return Boolean is
        (Source'First = 1
         and then Source'Length <= Syntax.Max_Source_Length
         and then Source'Last < Natural'Last
         and then Entries'First = 1
         and then Count <= Entries'Length
         and then Entries'Length < Natural'Last);

      --  Line/column of a source index (1-based columns).
      procedure Position_Of
        (Target      : Positive;
         Line        : out Natural;
         Column      : out Natural;
         Line_Begin  : out Natural)
      with Pre => Bounds_Ok
      is
         Cap : constant Positive :=
           Positive'Max (Source'Last, Source'First);
         T : constant Positive :=
           (if Target < Source'First then Source'First
            elsif Target > Cap then Cap
            else Target);
         L : Natural := 1;
         B : Positive := Source'First;
         P : Positive := Source'First;
      begin
         Line := 1;
         Column := 1;
         Line_Begin := Source'First;
         while P < T and then P <= Source'Last loop
            pragma Loop_Invariant (P in Source'First .. Source'Last + 1);
            pragma Loop_Invariant (L >= 1);
            pragma Loop_Invariant (B in Source'First .. P);
            pragma Loop_Invariant (L <= P - Source'First + 2);
            pragma Loop_Variant (Increases => P);
            if Source (P) = ASCII.LF then
               L := L + 1;
               B := P + 1;
            end if;
            P := P + 1;
         end loop;
         Line := L;
         Line_Begin := B;
         Column := T - B + 1;
      end Position_Of;

      --  Source_Span covering a text span's first through last
      --  line (1-based columns).
      function Span_Of (Text : Syntax.Text_Span) return Syntax.Source_Span
      with Pre => Bounds_Ok and then Syntax.Is_Present (Text)
      is
         FL, FC, FB : Natural := 0;
         LL, LC, LB : Natural := 0;
      begin
         --  Position_Of clamps out-of-source targets, so any present
         --  span maps without a caller-side bound; in-range spans map
         --  exactly.
         Position_Of (Text.First, FL, FC, FB);
         Position_Of (Text.Last, LL, LC, LB);
         return (FL, FC, LL, LC);
      end Span_Of;

      Junked : Boolean;
      Tree   : Pattern_Tree;
      Valid  : Boolean;

      procedure Junk_Entry (K : Positive; With_Split : out Boolean)
      with Pre => Bounds_Ok
        and then K in 1 .. Count
        and then Entries (K).Kind in Syntax.Message_Kind,
        Post => Count in Count'Old .. Entries'Length
          and then (if With_Split then Count = Count'Old + 1)
      is
         Has_Comment : constant Boolean :=
           Syntax.Is_Present (Entries (K).Attached_Comment);
         Span_Keep   : Syntax.Source_Span := Entries (K).Span;

         --  Offset of the first character of line N (1-based), or
         --  Source'Last + 1 when line N does not exist. Lines break
         --  on LF (CRLF counts once), matching Syntax line numbers.
         function Line_Offset (N : Positive) return Natural
         with Pre => Bounds_Ok and then Source'Last < Natural'Last,
           Post => Line_Offset'Result in Source'First
             .. Positive'Max (Source'Last, Source'First) + 1
         is
            Off : Natural := Source'First;
            L   : Natural := 1;
         begin
            while L < N and then Off <= Source'Last loop
               pragma Loop_Invariant
                 (Off in Source'First .. Source'Last + 1);
               pragma Loop_Invariant (L in 1 .. N);
               pragma Loop_Invariant (L <= Off - Source'First + 2);
               pragma Loop_Variant (Increases => Off);
               if Source (Off) = ASCII.LF then
                  L := L + 1;
               end if;
               Off := Off + 1;
            end loop;
            return Off;
         end Line_Offset;

         --  Absorb blank lines following the junk content, mirroring
         --  entry-level junk recovery (trailing blanks belong to the
         --  junk, the next entry or comment does not).
         procedure Absorb_Blanks (End_Line : in out Natural)
         with Pre => Bounds_Ok
         is
            Scan_Start : Natural := Source'First;
            Base       : Natural := 1;
            P          : Natural := Source'First;
         begin
            if End_Line < 1 or else End_Line > Source'Length + 1 then
               return;
            end if;
            Scan_Start := Line_Offset (End_Line + 1);
            Base := End_Line;
            P := Scan_Start;
            while P <= Source'Last loop
               pragma Loop_Invariant
                 (P in Scan_Start .. Source'Last + 1);
               pragma Loop_Invariant (End_Line >= Base);
               pragma Loop_Invariant
                 (End_Line <= Base + (P - Scan_Start));
               pragma Loop_Variant (Increases => P);
               declare
                  Q : Natural := P;
               begin
                  while Q <= Source'Last and then Source (Q) = ' ' loop
                     pragma Loop_Invariant (Q in P .. Source'Last + 1);
                     pragma Loop_Variant (Increases => Q);
                     Q := Q + 1;
                  end loop;
                  if Q > Source'Last then
                     --  Trailing spaces at EOF are a final blank line.
                     End_Line := End_Line + 1;
                     return;
                  elsif Source (Q) = ASCII.LF then
                     End_Line := End_Line + 1;
                     P := Q + 1;
                  elsif Source (Q) = ASCII.CR then
                     End_Line := End_Line + 1;
                     P := Q + 1;
                     if P <= Source'Last and then Source (P) = ASCII.LF
                     then
                        P := P + 1;
                     end if;
                  else
                     return;
                  end if;
               end;
            end loop;
         end Absorb_Blanks;
      begin
         With_Split := False;
         Absorb_Blanks (Span_Keep.Last_Line);
         if Has_Comment and then Count < Entries'Length then
            --  Detach the comment ahead of the junk.
            for J in reverse K + 1 .. Count loop
               pragma Loop_Invariant (J in K + 1 .. Count);
               pragma Loop_Invariant (Count < Entries'Length);
               pragma Loop_Invariant (Entries'Length < Natural'Last);
               pragma Loop_Invariant
                 (Fluent.Syntax."=" (Entries (K), Entries'Loop_Entry (K)));
               pragma Loop_Variant (Decreases => J);
               Entries (J + 1) := Entries (J);
            end loop;
            Entries (K) :=
              (Kind => Syntax.Comment,
               Span => Span_Of (Entries (K).Attached_Comment),
               Text => Entries (K).Attached_Comment);
            Entries (K + 1) := (Kind => Syntax.Junk, Span => Span_Keep);
            Count := Count + 1;
            With_Split := True;
         else
            Entries (K) := (Kind => Syntax.Junk, Span => Span_Keep);
         end if;
      end Junk_Entry;

      K : Natural := 1;
      Start_Count : constant Natural := Count;
   begin
      while K <= Count loop
         pragma Loop_Invariant (K in 1 .. Count + 1);
         pragma Loop_Invariant (Count <= Entries'Length);
         pragma Loop_Invariant (Count >= Start_Count);
         pragma Loop_Variant (Increases => K);
         Junked := False;
         if Entries (K).Kind in Syntax.Message_Kind then
            if Syntax.Is_Present (Entries (K).Value)
              and then Entries (K).Value.First >= Source'First
            then
               if Entries (K).Value.Last <= Source'Last then
                  Parse_Pattern
                    (Source, Entries (K).Value, Tree, Valid);
               else
                  Valid := False;
               end if;
               if not Valid then
                  declare
                     Split : Boolean := False;
                  begin
                     Junk_Entry (K, Split);
                     Junked := True;
                     if Split then
                        K := K + 1;
                     end if;
                  end;
               end if;
            end if;
            if not Junked then
               for A in 1 .. Entries (K).Attr_Count loop
                  pragma Loop_Invariant (K in 1 .. Count);
                  pragma Loop_Invariant (Count <= Entries'Length);
                  if Syntax.Is_Present (Entries (K).Attrs (A).Value)
                    and then Entries (K).Attrs (A).Value.First
                      >= Source'First
                  then
                     if Entries (K).Attrs (A).Value.Last <= Source'Last
                     then
                        Parse_Pattern
                          (Source, Entries (K).Attrs (A).Value, Tree,
                           Valid);
                     else
                        Valid := False;
                     end if;
                     if not Valid then
                        declare
                           Split : Boolean := False;
                        begin
                           Junk_Entry (K, Split);
                           Junked := True;
                           if Split then
                              K := K + 1;
                           end if;
                        end;
                        exit;
                     end if;
                  end if;
               end loop;
            end if;
         end if;
         K := K + 1;
      end loop;
   end Validate_Resource;

end Fluent.Pattern;
