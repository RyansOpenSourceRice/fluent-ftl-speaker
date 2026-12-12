--  Copyright 2026 Ryan
--  SPDX-License-Identifier: Apache-2.0
--
--  Fluent.Pattern — FTL pattern-level AST + pattern parser (M1b).
--  Parses the Text_Span values M1a entry parsing produces into bounded
--  pattern trees per upstream spec/fluent.ebnf: text elements,
--  placeables, inline expressions (literals, variables, message/term
--  references, function calls, nested placeables), and select
--  expressions with variants. Invalid patterns fail closed (Valid =
--  False); the caller reclassifies the entry as Junk.
--
--  Zero-copy where the source suffices: text elements keep decoded
--  bytes in the tree pool while numbers, identifiers, variant keys,
--  and string literals stay Text_Spans into the caller's Source.
--  Trees are caller-sized records; a tree is tens of kilobytes, so
--  callers heap-allocate it, never put one on a default-size stack.
--
--  Index lists: nested parsing interleaves pool appends, so child
--  ranges are never contiguous. Ordered child lists live in
--  append-only ref pools instead; every node is referenced exactly
--  once, so each ref pool is sized by its node pool.

with Fluent.Syntax;

package Fluent.Pattern
  with SPARK_Mode => On
is

   Max_Elements   : constant := 64;
   Max_Expressions : constant := 128;
   Max_Variants   : constant := 32;
   Max_Arguments  : constant := 32;

   --  Shared text pool ceiling. Text elements accumulate decoded
   --  lines (indentation stripped, line breaks kept, whitespace-only
   --  lines kept as bare breaks), so multiline text cannot stay a
   --  source span; every element slices this pool instead. The suite
   --  peaks near 130 characters per element; one page per tree is
   --  ample for messages while keeping the tree heap-sized, never
   --  stack-sized.
   Max_Pooled_Text : constant := 4_096;

   subtype Element_Index is Positive range 1 .. Max_Elements;
   subtype Expression_Index is Positive range 1 .. Max_Expressions;
   subtype Variant_Index is Positive range 1 .. Max_Variants;
   subtype Argument_Index is Positive range 1 .. Max_Arguments;

   type Element_Kind is (Text_Element, Placeable);

   type Element_Node is record
      Kind : Element_Kind := Text_Element;
      --  Text_Element: Text is the decoded element slice
      --  Pool (Text_Off + 1 .. Text_Off + Text_Len). Placeable:
      --  Expr is the placeable's expression.
      Text_Off : Natural range 0 .. Max_Pooled_Text := 0;
      Text_Len : Natural range 0 .. Max_Pooled_Text := 0;
      Expr : Natural range 0 .. Max_Expressions := 0;
   end record;

   type Expression_Kind is
     (String_Literal,
      Number_Literal,
      Variable_Reference,
      Message_Reference,
      Term_Reference,
      Function_Reference,
      Nested_Placeable,
      Select_Expression);

   type Expression_Node (Kind : Expression_Kind := String_Literal) is record
      case Kind is
         when String_Literal =>
            --  Raw inner text between the quotes (escapes kept
            --  verbatim: the reference preserves \" \\ \uXXXX and
            --  \UXXXXXX as written, including lone surrogates).
            Image : Syntax.Text_Span;
         when Number_Literal =>
            Number : Syntax.Text_Span;
         when Variable_Reference =>
            Variable : Syntax.Text_Span;
         when Message_Reference =>
            Message    : Syntax.Text_Span;
            Has_Attribute : Boolean := False;
            Message_Attribute : Syntax.Text_Span;
         when Term_Reference =>
            Term    : Syntax.Text_Span;
            Has_Term_Attribute : Boolean := False;
            Term_Attribute : Syntax.Text_Span;
            --  Has_Arguments marks an explicit call (even empty `()`).
            --  The range below indexes Argument_Refs, not Arguments.
            Has_Arguments : Boolean := False;
            First_Argument : Natural range 0 .. Max_Arguments := 0;
            Argument_Count : Natural range 0 .. Max_Arguments := 0;
         when Function_Reference =>
            Function_Name : Syntax.Text_Span;
            --  Indexes Argument_Refs, not Arguments.
            First_Function_Argument : Natural
              range 0 .. Max_Arguments := 0;
            Function_Argument_Count : Natural
              range 0 .. Max_Arguments := 0;
         when Nested_Placeable =>
            Inner : Natural range 0 .. Max_Expressions := 0;
         when Select_Expression =>
            Selector : Natural range 0 .. Max_Expressions := 0;
            --  Indexes Variant_Refs, not Variants.
            First_Variant : Natural range 0 .. Max_Variants := 0;
            Variant_Count : Natural range 0 .. Max_Variants := 0;
      end case;
   end record;

   type Variant_Key_Kind is (Number_Key, Identifier_Key);

   type Variant_Node is record
      Key_Kind  : Variant_Key_Kind := Identifier_Key;
      Key       : Syntax.Text_Span;
      --  Value is the variant pattern as element indices into
      --  Element_Refs (ranges are never contiguous under nesting).
      First_Element : Natural range 0 .. Max_Elements := 0;
      Element_Count : Natural range 0 .. Max_Elements := 0;
      Is_Default : Boolean := False;
   end record;

   type Argument_Node is record
      --  Named arguments carry Name; positional arguments do not.
      Is_Named : Boolean := False;
      Name     : Syntax.Text_Span;
      Value    : Natural range 0 .. Max_Expressions := 0;
   end record;

   type Element_Array is array (Element_Index) of Element_Node;
   type Expression_Array is array (Expression_Index) of Expression_Node;
   type Variant_Array is array (Variant_Index) of Variant_Node;
   type Argument_Array is array (Argument_Index) of Argument_Node;
   type Text_Pool is array (1 .. Max_Pooled_Text) of Character;

   type Element_Ref_Array is array (Element_Index) of Natural
     range 0 .. Max_Elements;
   type Variant_Ref_Array is array (Variant_Index) of Natural
     range 0 .. Max_Variants;
   type Argument_Ref_Array is array (Argument_Index) of Natural
     range 0 .. Max_Arguments;

   --  One parsed pattern: Root is the top-level element list; the
   --  pools hold every nested pattern, expression, variant, argument,
   --  and decoded text slice, and the ref pools hold the ordered
   --  child lists. Counts tally used slots.
   type Pattern_Tree is record
      Elements   : Element_Array := [others => <>];
      Element_Count : Natural range 0 .. Max_Elements := 0;
      Expressions : Expression_Array := [others => <>];
      Expression_Count : Natural range 0 .. Max_Expressions := 0;
      Variants   : Variant_Array := [others => <>];
      Variant_Count : Natural range 0 .. Max_Variants := 0;
      Arguments  : Argument_Array := [others => <>];
      Argument_Count : Natural range 0 .. Max_Arguments := 0;
      Element_Refs : Element_Ref_Array := [others => 0];
      Element_Ref_Count : Natural range 0 .. Max_Elements := 0;
      Variant_Refs : Variant_Ref_Array := [others => 0];
      Variant_Ref_Count : Natural range 0 .. Max_Variants := 0;
      Argument_Refs : Argument_Ref_Array := [others => 0];
      Argument_Ref_Count : Natural range 0 .. Max_Arguments := 0;
      Pool       : Text_Pool := [others => ' '];
      Pool_Used  : Natural range 0 .. Max_Pooled_Text := 0;
      First_Root_Element : Natural range 0 .. Max_Elements := 0;
      Root_Element_Count : Natural range 0 .. Max_Elements := 0;
   end record;

   --  Parse the pattern Source(Span.First .. Span.Last). On success
   --  Valid is True and Tree holds the pattern with Root set. On any
   --  malformed or semantically invalid input (unclosed placeable,
   --  bad escapes/numbers, bad callee/selector, variant-list syntax,
   --  missing default) Valid is False and Tree is unspecified.
   --  Empty patterns are invalid: the EBNF requires PatternElement+.
   procedure Parse_Pattern
     (Source : String;
      Span   : Syntax.Text_Span;
      Tree   : out Pattern_Tree;
      Valid  : out Boolean)
     with
       Pre => Source'First = 1
         and then Source'Length <= Syntax.Max_Source_Length
         and then Syntax.Is_Present (Span)
         and then Span.First >= 1
         and then Span.First <= Span.Last
         and then Span.First >= Source'First
         and then Span.Last <= Source'Last;

   --  Reclassify entries whose value or attribute patterns are
   --  invalid as Junk (entry-level recovery). An attached comment
   --  detaches into its own Comment entry ahead of the junk when the
   --  table has room; when the table is full the entry still becomes
   --  Junk and the comment is dropped. Counts only grow.
   --  Entries'Length < Natural'Last is an environmental bound the
   --  prover needs for the in-place tail shift; any allocatable entry
   --  table satisfies it.
   procedure Validate_Resource
     (Source  : String;
      Entries : in out Syntax.Entry_Array;
      Count   : in out Natural)
     with
       Pre => Source'First = 1
         and then Source'Length <= Syntax.Max_Source_Length
         and then Entries'First = 1
         and then Entries'Length < Natural'Last
         and then Count <= Entries'Length,
       Post => Count >= Count'Old
         and then Count <= Entries'Length;

end Fluent.Pattern;
