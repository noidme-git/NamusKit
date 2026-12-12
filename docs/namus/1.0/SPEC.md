# The Namus language, version 1.0 (draft)

**Status: draft.** Any part of this document may change before version 1.0 is final. The format that ships
today is Namus 0.1, defined in [../SPEC.md](../SPEC.md). Version 1.0 keeps that format as its IR (chapter 11).

## Contents

1. Introduction and scope
2. Conformance
3. Notation
4. Lexical grammar
5. Syntactic grammar
6. Canonical format
7. Diagnostics
8. Static semantics of the M1 subset
9. Lowering to the IR
10. Constructs whose meaning comes later
11. The IR
12. Appendices

## 1. Introduction and scope

### 1.1 What Namus is

Namus is a language for app screens. A Namus project says what each screen shows, the state it keeps, what
happens when a person acts, the data it loads, and the prompts that draft or run parts of it. Source files
have the extension `.nms`.

A **compiler** checks a project and writes an **IR bundle**: the format of Namus 0.1, extended as chapter 11
describes. A **runtime** on the device loads the bundle, verifies it again, and draws the screens with the
host app's native components. A **formatter** prints every source file in one canonical layout.

### 1.2 What this document is for

This document defines the language precisely enough that a person who reads only this document can build a
conforming compiler, formatter or runtime. Two conforming implementations agree on every input: they accept
and refuse the same files, report the same first error at the same place, print the same canonical format
and write the same IR.

### 1.3 Scope

This revision of the draft defines:

- the lexical grammar (chapter 4) and the syntactic grammar (chapter 5) of all of version 1.0;
- the canonical format (chapter 6);
- the diagnostics (chapter 7);
- the static semantics of the M1 subset (chapter 8) and its lowering to the IR (chapter 9);
- the IR (chapter 11).

The **M1 subset** is the set of constructs whose static semantics and lowering this revision defines. It is
named after the first milestone of the reference implementation. Chapter 10 lists every other construct the
grammar accepts, and says what a compiler of this revision does with it. Later revisions move constructs
from chapter 10 into chapters 8 and 9.

Run-time behaviour is the behaviour the 0.1 format defines, with the changes chapter 11 states.

### 1.4 Design principles

These principles decide every case this document does not foresee. Such a case is a defect in this
document: report it, and until it is fixed, follow the principles.

| # | Principle | What it settles |
|---|---|---|
| P1 | **One way per concern.** Where two spellings mean the same, the formatter prints one of them. Where two spellings could mean different things, the language accepts one and refuses the other. | Whether to allow a second form. |
| P2 | **Unknown words are errors.** A word the compiler does not know is an error that names the nearest valid words. It is never ignored and never replaced by a default. | Typos that would do nothing. |
| P3 | **Source declares; the host provides.** Components drawn by native code (atoms), capabilities and backends are registered by the host app in its native code. No construct in a source file creates one. | Whether a file can add a verb, an atom or a capability. |
| P4 | **Pure code, named effects.** Expressions and functions have no effects. Effects are a closed list the host registers, and they occur only in actions. | Where an effect may be written. |
| P5 | **Every bound is finite.** No limit is zero, infinite or "unlimited". Each is a positive integer with a ceiling set by the language version. | Settings that switch a limit off. |
| P6 | **Safe to paste.** Braces close what they open. Indentation carries no meaning. No character in a source file is hidden or reorders the text around it. | Text that reads one way and parses another. |
| P7 | **Familiar to read, simple to parse.** Views are calls with trailing blocks, and modifiers go on the lines below. The parser decides each construct from at most three tokens and never backtracks. | Syntax that needs backtracking. |
| P8 | **The device verifies again.** The runtime checks every bundle before it uses it. It does not trust the compiler. | Compiler defects becoming device defects. |

### 1.5 What the language does not do

These are choices, not gaps.

- No source construct defines an atom, a capability or a backend (P3). A file uses what the host registered.
- No code arrives after the bundle is built. There is no way to evaluate text as code, and a runtime holds
  no compiler.
- Version 1.0 has no loop without a bound and no recursion. A `for` runs over a finite collection. The calls
  between functions, and between components, form no cycle.
- A screen sets no colours, fonts, sizes or radii. The theme owns them.
- Keywords are English words. In version 1.0, diagnostics are written in English.
- Names are ASCII. Text for people (string literals) and comments may use any script, Indic scripts
  included (4.5).

### 1.6 Terms

| Term | Meaning |
|---|---|
| project | the files a compiler checks together: a manifest and the source files it covers |
| app | a project whose manifest is `app.nms` |
| package | a project whose manifest is `package.nms`, used by other projects |
| source file | a file with the extension `.nms` |
| declaration | a top-level construct of a source file: a screen, component, model, record type, enumeration, function, prompt, endpoint, manifest or test |
| member | a construct directly inside a declaration's braces, such as a property, a state, an action or a clause |
| statement | a construct inside a block of a view, an action, a function or a test |
| expression | a pure computation of a value |
| component | a declaration headed `molecule`, `organism` or `template`; the head word is its level |
| atom | a component drawn by the host's native code and registered with the runtime |
| vocabulary | what the host registered, as the compiler reads it: atoms with their properties, events and modifiers, and capabilities |
| action | a named block of statements that runs when something happens; the only place an effect occurs |
| effect | an operation whose result is seen outside the evaluation, such as a network call, a navigation or an alert |
| mark | `sensitive` or `plain`, written after a type to say whether its values are personal data |
| edition | the integer in a manifest that says which edition of the language its files are written in (2.5) |
| IR bundle | the files a compiler writes and a runtime loads |
| host | the app that embeds the runtime and registers atoms, capabilities and backends |

### 1.7 How to read this document

Chapters 2 to 11 are normative, except examples, counter-examples and notes. An **example** shows a valid
input. A **counter-example** shows the smallest invalid input for a rule, with the diagnostic it must give;
every counter-example is also a conformance vector (2.6). A **note** explains intent. Examples,
counter-examples and notes are not normative.

Source text in examples is in canonical format (chapter 6), unless it is a counter-example or the text says
otherwise.

## 2. Conformance

### 2.1 Requirement words

The key words MUST, MUST NOT, REQUIRED, SHALL, SHALL NOT, SHOULD, SHOULD NOT, RECOMMENDED, NOT RECOMMENDED,
MAY and OPTIONAL in this document are to be interpreted as described in BCP 14 (RFC 2119 and RFC 8174) when,
and only when, they appear in all capitals, as shown here.

### 2.2 Normative text

Everything in chapters 2 to 11 is normative except examples, counter-examples and notes (1.7). A rule given
as a grammar production, an algorithm or a table binds as much as a sentence with MUST.

### 2.3 Conformance classes

This document defines three classes of implementation. One program may belong to more than one.

**A conforming compiler:**

1. MUST accept every project this document accepts, and refuse every project it refuses.
2. For a refused file, MUST report first, with the code and span this document defines: if the file has a
   lexical or syntax error (chapters 4 and 5), the one with the earliest detection point (4.6); otherwise,
   the error whose span starts first, and of errors whose spans start at the same byte, the one with the
   lowest code. A span may point earlier than its detection point: an unclosed bracket is detected at the
   end of the file and points at the bracket (4.7). The size and encoding checks of 4.1 come before all
   others.
3. After a syntax error in a file, MAY stop reporting for that file; which further diagnostics it reports
   is not specified. For a file that parses, it SHOULD report every static error in one pass.
4. MUST lower every accepted project to the IR this document defines, and MUST write byte-identical output
   for byte-identical input.
5. MUST NOT run code from a source file, read the network, or call a language model while it checks or
   builds a project. Drafting a body from a prompt is the work of a separate tool; what that tool writes
   is source, which the compiler checks like any other.
6. MUST enforce every limit this document states, and MUST NOT offer a way to raise one.
7. MUST refuse a project with no edition, and a project whose edition it does not implement.
8. MUST NOT accept a construct this document does not define, not even as an extension (P2).

**A conforming formatter:**

1. MUST print every file the lexical and syntactic grammars accept in the canonical format of chapter 6,
   and MUST have the four format properties (6.1).
2. MUST refuse a file the lexical or syntactic grammar refuses, with the diagnostic chapter 4 or 5
   defines, and MUST leave that file unchanged.
3. MUST NOT read the vocabulary, any other file or any setting. It has no options.
4. MUST NOT refuse a file because of a value check (4.1), a structure check (5.12) or a static error
   (chapter 8). Formatting needs only the grammar.

**A conforming runtime:**

1. MUST verify every IR bundle with the rules of chapter 11 before it uses any part of it, and MUST refuse
   a bundle that fails (P8).
2. MUST refuse an IR version it does not implement.
3. MUST NOT accept source text, compile, or evaluate text as code.
4. MUST enforce every run-time limit, and MUST NOT offer a way to raise one.

### 2.4 Observable equivalence

An implementation MAY use any method, provided what it produces matches this document: the inputs it accepts,
the codes and spans of the diagnostics it must report, the bytes the formatter writes, the bytes of the IR,
and the behaviour at run time. The algorithms in this document define results, not how to compute them.

### 2.5 Versions

Three versions exist. They are independent of each other.

| Version | Where it is written | Form | Who checks it |
|---|---|---|---|
| language version | the title of this document | `major.minor`; this document is 1.0 | people and tools |
| edition | the manifest of each app or package: `edition: 1` | a positive integer | the compiler |
| IR version | every IR file the compiler writes | given in chapter 11 | the runtime |

- **Source files carry no version.** Every file of a project is read under the edition its manifest
  declares. A manifest with no edition is an error: there is no default (P2).
- **Language version 1.0 defines edition 1.** Every language version 1.x implements edition 1.
- **Inside an edition, nothing breaks.** A later language version of the same edition MUST accept every file
  an earlier one accepted, and MUST give it the same meaning. It MAY add constructs, only in the ways 4.10.4
  allows. It MAY raise a limit. It MUST NOT lower one.
- **The document wins.** If a compiler accepts a file this document refuses, that is a defect in the
  compiler. Fixing the defect may make the compiler refuse the file.
- **A new edition MAY remove or change a construct.** A compiler that implements edition N MUST also
  implement every earlier edition. Projects of different editions MAY be built together; each file keeps
  the edition of its own project.
- **The canonical format belongs to the language version, not to the edition.** A later language version
  MAY change a layout rule of chapter 6. A layout change never changes meaning (FP2 in 6.1).
- **Diagnostic codes are stable.** A code always names the same rule. When a rule is withdrawn, its code is
  retired and never given to another rule.

### 2.6 Conformance vectors

The conformance corpus is a set of vectors. A vector is one source file, or a small project, with its
expected outcome. The outcome is either "accepted", with the canonical format of each file and, for the M1
subset, the IR; or "refused", with the code and span of the first diagnostic. Every counter-example in this
document is a vector. An appendix gives the file layout of the corpus.

A conforming compiler and a conforming formatter MUST give the expected outcome for every vector of the
language version they implement.

## 3. Notation

### 3.1 Two grammars

The lexical grammar (chapter 4) turns characters into tokens. The syntactic grammar (chapter 5) turns tokens
into a syntax tree. They use different symbols, so a reader always knows which one a production belongs to.

| | Lexical grammar | Syntactic grammar |
|---|---|---|
| Defines | the shape of one token, character by character | the structure of a file, token by token |
| Production symbol | `::` | `:` |
| Between the parts of a production | nothing: no white space, no comment | any white space and comments (4.6); a `NEWLINE` token only where the production names one |
| Terminals | characters | tokens |

### 3.2 Productions

A production names a non-terminal and defines it. A non-terminal with one definition is written on one line:

```
Sign :: `+`
```

A non-terminal with several definitions lists them, one per line, each after `-`:

```
Digit ::
  - `0`
  - NonZeroDigit
```

- Terminal characters and words are written in backticks: `` `{` ``, `` `screen` ``.
- A character with no visible form is written as its code point, `U+` followed by four to six hexadecimal
  digits, and its Unicode name: U+000A (LINE FEED).
- In the syntactic grammar, a word in backticks is a Name token with that spelling (4.9), and a symbol in
  backticks is a Punctuator token (4.12).
- `NEWLINE` is the token the newline rule produces (4.7).
- A token class from chapter 4 is written by its name: `Identifier`, `TypeName`, `IntegerLiteral`,
  `StringLiteral`, and so on.

### 3.3 Shorthands

| Form | Meaning |
|---|---|
| `X?` | `X`, or nothing |
| `X*` | zero or more `X` |
| `X+` | one or more `X` |
| `X{n}` | exactly n of `X`; `X{m,n}` is from m to n of `X` |
| `( X Y )` | a group |
| `one of a b c` | any one of the listed terminals |
| `a`..`z` inside `one of` | every character from the first to the last, by code point |
| `X but not Y` | any sequence that matches `X` and does not match `Y` |
| `[lookahead = T]`, `[lookahead != T]`, `[lookahead ∉ {T, U}]` | a condition on the next character (lexical grammar) or the next token (syntactic grammar); it is not consumed |
| `X[C]` | a production with a context. `Statement[View]`, `Statement[Action]`, `Statement[Func]` and `Statement[Test]` are four productions that differ where the grammar says |
| `LinesOf(X)` | `X ( NEWLINE X )* NEWLINE?`: one or more `X`, each on its own line |
| `CommaList(X)` | `X ( `,` X )* `,`?`: one or more `X` separated by commas, with an optional comma at the end; used inside brackets |
| `CommaChain(X)` | `X ( `,` X )*`: one or more `X` separated by commas, with no comma at the end; used where no bracket closes the list |

Each shorthand expands to plain context-free productions, except lookahead, which only removes choices.

Where characters can form tokens more than one way, the lexical grammar takes the longest token (4.6). The
syntactic grammar never matches one input two ways; 5.11 lists every place that looks ambiguous and says how
the grammar settles it.

### 3.4 Algorithms

Rules that a grammar cannot state are written as named algorithms with numbered steps.

```
Larger(a, b):
  1. If a > b, return a.
  2. Otherwise, return b.
```

- Steps run in order. "Let" names a value. "If" and "Otherwise" branch. "For each" visits a list in order.
- "Return" ends the algorithm with a value. "Raise" ends it with the diagnostic it names. Nothing runs after
  a raise.
- Every path through an algorithm ends in Return or Raise.
- An algorithm that calls another names it; every algorithm called is defined in this document.

### 3.5 Collections

Algorithms use these abstract collections. Order matters only where a collection is called ordered.

| Collection | Order | Duplicates |
|---|---|---|
| list | ordered; a new value goes at the end | allowed |
| set | none | none |
| ordered set | the order values were added in | none |
| map | none; each key appears once | not applicable |
| ordered map | the order keys were added in | not applicable |

### 3.6 Positions

| Measure | What it counts | First value |
|---|---|---|
| byte offset | bytes of the file, as UTF-8 | 0 |
| line | line terminators (4.1) before the position, plus one | 1 |
| column | Unicode scalar values between the start of the line and the position, plus one | 1 |

A **span** is a start byte offset and an end byte offset (the end not included), with the line and column of
the start. A tab counts as one column. A tool that needs other units, such as UTF-16 code units, converts at
its own edge.

### 3.7 Examples and counter-examples

Examples and counter-examples are fenced code blocks. Each counter-example names the diagnostic code it must
give, and the line and column where that diagnostic's span starts.

## 4. Lexical grammar

### 4.1 Source text

```
SourceFile :: SourceCharacter*
SourceCharacter :: any Unicode scalar value but not ForbiddenCharacter
LineTerminator ::
  - U+000A (LINE FEED)
  - U+000D (CARRIAGE RETURN) U+000A (LINE FEED)
```

- **Order of checks.** A compiler and a formatter check a file's size first, then its encoding, then read its
  tokens from the first byte to the last.
- **Size.** A source file is at most 65,536 bytes. A larger file is N1002; the span is the byte at offset
  65,536.
- **Encoding.** A source file is UTF-8 as RFC 3629 defines it. A file that is not well-formed UTF-8 is N1001;
  the span is the first byte of the first ill-formed sequence. A byte order mark is refused (4.2).
- **Line terminators.** A line ends with LF, or with CR followed by LF. A CR not followed by LF is N1003. A
  file may use both forms; the formatter writes LF.
- **Unicode version.** The character properties this chapter uses, Default_Ignorable_Code_Point and
  Normalization Form C, are those of the Unicode Standard, version 16.0.0.
- **Lexical errors and value checks.** Every error of this chapter is a lexical error, and a lexical error
  is a syntax error in the sense of 2.3: the formatter refuses the file. The four exceptions are value
  checks: N1004, N1006, N1008 and N1021. A compiler applies a value check to a token after reading it, and
  goes on reading. A value check is a static error in the sense of 2.3, and the formatter does not apply it
  (it fixes N1004, 6.9).

### 4.2 Forbidden characters

```
ForbiddenCharacter :: one of
  U+0000..U+0008  U+000B  U+000C  U+000E..U+001F  U+007F..U+009F
  U+061C  U+200E  U+200F  U+202A..U+202E  U+2066..U+2069
  U+2028  U+2029  U+FEFF  U+FFF9..U+FFFB
```

- These characters are refused everywhere: in white space, names, comments and string literals. Each is
  N1003, with the span of the character and its code point in the message.
- They are: the C0 controls except tab, line feed and carriage return; DEL and the C1 controls; the bidi
  marks, embeddings, overrides and isolates (U+061C, U+200E, U+200F, U+202A..U+202E, U+2066..U+2069); the
  line and paragraph separators; the byte order mark; and the interlinear annotation characters.
- Tab (U+0009) is white space between tokens. Inside a string literal it is written `\t` (4.11.4).
- A string value that needs one of these characters writes it as an escape (4.11.4), where it can be seen.
  The value is then held to the text rule (4.11.6), which refuses most of them.

Note: control characters and bidi controls can make text display in an order other than the order a
compiler reads it (the "Trojan Source" class of attacks, CVE-2021-42574). Line and paragraph separators can
make one line display as two.

### 4.3 Invisible characters

A default-ignorable code point is one with the Default_Ignorable_Code_Point property. It draws nothing. Each
is allowed raw only where text needs it:

| Where | Allowed raw | Any other default-ignorable code point |
|---|---|---|
| string literal | U+200C (ZERO WIDTH NON-JOINER) and U+200D (ZERO WIDTH JOINER); the variation selectors U+FE00..U+FE0F and U+E0100..U+E01EF; the tag characters U+E0020..U+E007F | N1003 |
| comment | the variation selectors U+FE00..U+FE0F and U+E0100..U+E01EF | N1003 |
| anywhere else | none | N1003 |

- A string value that needs another one, such as U+00AD (SOFT HYPHEN), writes it as an escape, `\u{ad}`, so
  it can be seen in the source. The value is held to the text rule (4.11.6).
- The characters allowed raw are still held to the text rule: for example, a joiner stands beside a drawn
  character.

Note: in Unicode 16.0.0 the default-ignorable code points are U+00AD, U+034F, U+061C, U+115F..U+1160,
U+17B4..U+17B5, U+180B..U+180F, U+200B..U+200F, U+202A..U+202E, U+2060..U+206F, U+3164, U+FE00..U+FE0F,
U+FEFF, U+FFA0, U+FFF0..U+FFF8, U+1BCA0..U+1BCA3, U+1D173..U+1D17A and U+E0000..U+E0FFF. Some of them are
also forbidden by 4.2. The property in the Unicode data files is normative; this list is not.

### 4.4 Normalization

- The text of every comment, and each text segment of a string literal's value (the text between
  interpolations, after escapes are replaced), MUST be in Normalization Form C (NFC) as Unicode Standard
  Annex #15 defines it.
- A comment or a literal that is not is N1004, a value check, with the span of the comment or the literal.
  The formatter rewrites both to NFC (6.9).
- Names, keywords and punctuators are ASCII, and ASCII text is always in NFC.

Note: text that looks the same must be the same bytes, because the IR and its lock compare bytes. The 0.1
format already refuses two keys that differ only in their normalization form.

Counter-example: the value ends with U+0065 followed by U+0301, which NFC composes into U+00E9.

```
screen Menu() {
  body {
    Text("cafe\u{301}")
  }
}
```

N1004 at line 3, column 10. `namus fmt` rewrites the literal to `"café"`.

### 4.5 Text in Indic scripts

- String literals and comments may hold text in any script. For Indic scripts this includes the letters,
  the vowel signs, the virama, the nukta and the other combining marks. None of these is a default-ignorable
  code point, so 4.3 does not touch them.
- U+200C and U+200D change how letters join, for example to keep a half form in Devanagari. They are allowed
  raw in string literals. Comments refuse them (4.3): a comment never reaches a person's screen, so it gives
  up the joiners and in exchange holds no invisible character at all.
- NFC changes some Indic text that looks unchanged. Several letters with a nukta have a precomposed code
  point that NFC replaces with the base letter and U+093C (DEVANAGARI SIGN NUKTA): U+0958 (DEVANAGARI LETTER
  QA) becomes U+0915 U+093C, and likewise U+0959..U+095F. Bengali, Gurmukhi and Odia have letters of the same
  kind. In Tamil, a vowel sign typed in two parts, U+0BC6 U+0BBE, becomes U+0BCA. A keyboard that writes the
  other form gives N1004, and `namus fmt` fixes it.
- Names stay ASCII (4.9). Text for people goes in string literals.
- Columns and widths count Unicode scalar values (3.6). A conjunct written with three code points counts as
  three columns.

### 4.6 Tokens

```
Token ::
  - Name
  - IntegerLiteral
  - DecimalLiteral
  - DurationLiteral
  - StringLiteral
  - BlockStringLiteral
  - GenHash
  - Punctuator
Ignored ::
  - WhiteSpace
  - LineTerminator
  - Comment
WhiteSpace :: one of U+0020 (SPACE) U+0009 (CHARACTER TABULATION)
```

- The lexer reads from the start of the file. At each point it skips Ignored text, then reads the longest
  Token that starts there. If no token starts there, the error is the one this chapter names for that
  character or sequence; if it names none, N1007.
- A line terminator is Ignored, but it may also produce a NEWLINE token (4.7).
- Two tokens need white space between them only where the longest match would join them: `a+b` is three
  tokens, `ab` is one.
- **Detection point.** Every lexical and syntax error has a detection point: the byte offset where reading
  finds it. For a lexical error it is the character or sequence this chapter names, except that N1011 is
  detected at the line end or file end the string reaches, N1014 at the line it names, and N1022 at the end
  of the file. For a syntax error (chapter 5) it is the start of the first token the parser cannot accept,
  or the end of the file. When a lexical error and a syntax error have the same detection point, the
  lexical error comes first. So the first error of a file does not depend on how far ahead a parser looks.

### 4.7 Line ends, brackets and the NEWLINE token

A line end ends a statement, a member or a declaration. So the lexer turns some line terminators into
`NEWLINE` tokens. It also keeps a stack of the brackets that are open.

A **statement end** is a token after which a statement can be complete:

- a Name, except the hard keywords `await`, `case`, `catch`, `do`, `else`, `finally`, `for`, `if`, `in`,
  `let`, `match` and `try`;
- an IntegerLiteral, DecimalLiteral, DurationLiteral, StringLiteral, BlockStringLiteral or GenHash;
- one of the punctuators `)` `]` `}` `?` `>` `_`.

```
LineEnd(terminator):
  1. If the bracket stack is not empty and its top is `(` or `[`, return nothing.
  2. Let last be the last token read before terminator. If there is none, return nothing.
  3. If last is a NEWLINE token, return nothing.
  4. If last is not a statement end, return nothing.
  5. Return a NEWLINE token with the span of terminator.
```

Comments are not tokens, so a comment at the end of a line does not change the result, and lines that hold
only white space and comments produce nothing.

The bracket stack:

- An opening `(`, `[` or `{` is pushed. If the stack then holds more than 64 brackets, it is N1018 at that
  bracket.
- A closing `)`, `]` or `}` pops the top of the stack if the top is its opening bracket. If the stack is empty
  or its top is another bracket, it is N1023 at the closing bracket.
- At the end of the file, if the stack is not empty, it is N1022 with the span of the bracket on top of the
  stack: the most recent opening bracket that is still open.
- Brackets inside a string literal or a comment are part of that token, not of the stack.

Note: so a statement goes on to the next line only after a token that cannot end it (an operator, `,`, `=`,
`:`, `=>`, `->`, `.`, `(`, `[`, `{`, or a hard keyword such as `in`), and anywhere inside `( )` and `[ ]`.
Because `>` ends a statement (it closes type arguments, as in `list<Product>`), a comparison cannot be broken
after `>`; break it after `&&` or `||`. Because `?` ends a statement (it ends an optional type), a
conditional cannot be broken after `?`.

Counter-example: the screen's block never closes.

```
screen Cart() {
  state quantity: integer plain = 1
```

N1022 at line 1, column 15. The parser also fails at the end of the file; the lexical error comes first (4.6).

### 4.8 Comments

```
Comment ::
  - DocComment
  - LineComment
DocComment :: `///` CommentCharacter*
LineComment :: `//` [lookahead != `/`] CommentCharacter*
CommentCharacter :: SourceCharacter but not one of U+000A U+000D
```

- A comment runs to the end of its line. There are no block comments: one form is enough (P1), and a block
  comment cannot nest.
- The syntactic grammar ignores comments. The formatter keeps every comment, and 6.8 says where a comment may
  stand (N1035).
- A doc comment documents the declaration, member, field, enumeration case or parameter on the line below it.
- Comments are held to 4.3 (invisible characters) and 4.4 (NFC).

### 4.9 Names

```
Name ::
  - LowerName
  - UpperName
LowerName :: LowerLetter NamePart* [lookahead ∉ {Letter, Digit, `_`}]
UpperName :: UpperLetter NamePart* [lookahead ∉ {Letter, Digit, `_`}]
NamePart ::
  - Letter
  - Digit
Letter ::
  - LowerLetter
  - UpperLetter
LowerLetter :: one of `a`..`z`
UpperLetter :: one of `A`..`Z`
Digit :: one of `0`..`9`
```

- An UpperName is a `TypeName` token. It names a record, enumeration, model, component, screen or app.
- An `Identifier` is a LowerName that is neither a hard keyword (4.10.1) nor a reserved word (4.10.3). It
  names a value, field, state, action, function, prompt, endpoint, parameter, event, module or property.
  Contextual keywords are Identifiers; the syntactic grammar matches them by spelling, in the positions it
  names (4.10.2).
- Case is significant: `price` and `Price` are different names.
- A name has 1 to 48 characters. A longer name is N1008, a value check.
- A `_` directly before, inside or after a name, as in `unit_price`, `_price` or `price_`, is N1019 at the
  `_`: names are written in camel case, `unitPrice`. A `_` that touches no letter, digit or `_` is the
  wildcard punctuator (4.12).
- A character that is not ASCII, outside a string literal and a comment, is N1005, unless 4.2 or 4.3 already
  refuses it. Names use the letters `a`..`z` and `A`..`Z` and the digits `0`..`9`. Text in another script goes
  in a string literal.

Note: names are ASCII for three reasons. The IR, its string keys, the lock and file names are ASCII, so a name
lowers unchanged. No two names can look alike while being different characters, as Latin `a` (U+0061) and
Cyrillic `а` (U+0430) do, in a language where a lookalike name could read a different value. And a later
version can widen the set of name characters (G1); it could never narrow it.

Counter-examples:

```
screen Shop() {
  state कीमत: money plain = money(0.00, "INR")
}
```

N1005 at line 2, column 9.

```
screen Shop() {
  state unit_price: integer plain = 1
}
```

N1019 at line 2, column 13.

### 4.10 Keywords

#### 4.10.1 Hard keywords

```
await  case  catch  do  else  false  finally  for  if  in  let  match  null  return  true  try
```

A hard keyword is never a name. A hard keyword where the syntactic grammar expects a name is N1016, which the
parser raises.

#### 4.10.2 Contextual keywords

A contextual keyword is a keyword only in the positions listed here. Anywhere else it is an ordinary
Identifier, so a field may be named `state` and a parameter `key`.

| Position | Words |
|---|---|
| start of a declaration | `app` `endpoint` `enum` `func` `import` `model` `molecule` `organism` `prompt` `public` `screen` `template` `test` `type` |
| start of a member | `action` `alert` `asks` `body` `bottom` `derived` `event` `example` `gen` `instructions` `limits` `may` `must` `needs` `never` `on` `persist` `preview` `says` `source` `state` `toolbar` `uses` |
| in a parameter list | `slot` |
| in a component call's block | `on` `slot` |
| in an alert | `button` `role` |
| in an example or a test | `expect` `given` |
| in a `for` head | `key` |
| in a type | `binding` `max` `plain` `sensitive`, and the built-in type names of 4.10.5 |

Property names (such as `title`), the entry words of a manifest (5.4), the check words of a phrase (5.10),
and the names of atoms, modifiers and events are not keywords. They are vocabulary or table entries, and
chapter 8 checks them.

#### 4.10.3 Reserved words

```
async  break  class  const  continue  default  defer  eval  exec  export  extension  guard
impl  internal  loop  macro  module  new  package  private  protocol  self  static  struct
super  switch  this  throw  trait  unsafe  var  where  while  with  yield
```

- A reserved word is never a name. A reserved word where the syntactic grammar expects a name is N1015, which
  the parser raises; the message says the word is kept for a later version.
- The grammar uses two reserved words, each in one named position: `package` at the start of a package
  manifest (5.3), and `with` after `.` in a record update (5.9). Because they are reserved, nothing a person
  declares can take either name, so `p.with(...)` can never mean a field called `with`.

#### 4.10.4 How the language grows

| # | Rule |
|---|---|
| G1 | New syntax, in a later language version or edition, uses only a reserved word, a new contextual keyword at a position where today every word is an error, or a punctuator or character sequence that is an error today. |
| G2 | A new keyword at the start of a member or a statement is followed by a name, a string literal or `{`. It is never followed by `:`, `=`, `.`, `(`, `NEWLINE` or `}`, so the two-token decisions of 5.11 never change for an existing file. |
| G3 | A new member keyword is never an existing manifest entry word, and a new entry word is never a member keyword. |
| G4 | New atoms, properties, modifiers, events, capabilities, check words, test steps, manifest properties and entry words are vocabulary or table entries, not syntax. Adding one changes no grammar. |
| G5 | A limit may be raised by a later language version. It is never lowered. |
| G6 | Removing a construct, or changing its meaning, needs a new edition and a tool that rewrites files mechanically. |
| G7 | Keywords are English words in every edition. |

#### 4.10.5 Built-in type names

```
bool  date  decimal  duration  id  image  integer  list  loadable  map  money  number  result  string  text
```

These names are recognised in a type (5.5). The constraint words `equatable`, `keyable`, `numeric` and
`ordered` are recognised after `:` in a type parameter. Everywhere else all of them are ordinary
Identifiers. Chapter 8 gives their meaning.

### 4.11 Literals

#### 4.11.1 Integer literals

```
IntegerLiteral :: IntegerPart [lookahead ∉ {Letter, Digit, `_`}]
IntegerPart ::
  - `0`
  - NonZeroDigit Digit*
NonZeroDigit :: one of `1`..`9`
```

- No leading zeros: a `0` followed by a digit, as in `007`, is N1009.
- Digits followed directly by a letter form a DurationLiteral (4.11.3) or are N1010. Digits followed
  directly by `_` are N1009.
- The value is the decimal integer. A value above 9,007,199,254,740,992 (2^53) is N1021, a value check.
- A literal has no sign. `-5` is the prefix `-` applied to `5` (5.9).

Note: the IR writes integer literals as JSON numbers, which carry integers exactly up to 2^53.

#### 4.11.2 Decimal literals

```
DecimalLiteral :: IntegerPart `.` Digit+ [lookahead ∉ {Letter, Digit, `_`}]
```

- A decimal point has digits on both sides. A `.` token directly after digits and followed by neither a
  digit nor `.` is N1009 (write `1.0`). A `.` token directly followed by a digit is N1009 (write `0.5`).
- There is no exponent and no `_`: in `1e5` the `e` is N1010, and `1_000` is N1009.
- At most 18 digits in all, and at most 8 after the point; more is N1021. These are the bounds of the IR's
  `decimal`.
- The digits are kept as written. `499.00` has two digits after the point, and the formatter never changes
  them.
- Whether a decimal literal is a `decimal`, a `number` or an amount of money depends on where it is used
  (chapter 8).

#### 4.11.3 Duration literals

```
DurationLiteral :: IntegerPart DurationUnit [lookahead ∉ {Letter, Digit, `_`}]
DurationUnit :: one of `s` `m` `h`
```

- `s` is seconds, `m` minutes, `h` hours. The value is a whole number of seconds: `2m` is 120.
- Any other letters directly after digits, as in `5d`, `500ms`, `2min` or `1e5`, are N1010, with the span of
  the letters. These spellings stay free for later units (G1).
- A value above 9,007,199,254,740,992 seconds is N1021.
- `0s` is a valid literal. Where a duration must be positive, chapter 8 refuses it.

#### 4.11.4 String literals

```
StringLiteral :: `"` StringPart* `"`
StringPart ::
  - StringCharacter
  - EscapeSequence
  - Interpolation
StringCharacter :: SourceCharacter but not one of `"` `\` `{` U+0009 U+000A U+000D
EscapeSequence ::
  - `\"`
  - `\\`
  - `\{`
  - `\n`
  - `\t`
  - `\u{` HexDigit{1,6} `}`
HexDigit :: one of `0`..`9` `a`..`f` `A`..`F`
Interpolation :: `{` InterpolationPath `}`
InterpolationPath :: LowerName InterpolationStep*
InterpolationStep ::
  - `.` LowerName
  - `[` IntegerPart `]`
```

- Three `"` in a row always open a block string literal (4.11.5).
- A line terminator or the end of the file before the closing `"` is N1011, with the span of the opening `"`.
- A raw tab is N1012: write `\t`.
- A `\` followed by anything other than the escapes listed is N1012. The value of `\u{…}` MUST be a Unicode
  scalar value: U+D800..U+DFFF and values above U+10FFFF are N1012.
- `{` always starts an interpolation. Its path is one or more lower names joined by `.`, with list positions
  in brackets and no white space: `{count}`, `{product.title}`, `{lines[0].title}`. A `{` that does not
  start such a path followed by `}` is N1013, with the span of the `{`; a literal brace is written `\{`. A
  path segment that is a hard keyword or a reserved word is N1013. A `}` on its own is an ordinary character.
- The value of a string literal is a list of parts: text segments (the characters, with each escape replaced
  by the character it stands for) and interpolations (paths). Chapter 8 says where interpolation is allowed
  and what a path may name.

Counter-example: a brace that does not start a path.

```
screen Help() {
  body {
    Text("Use {} for a set")
  }
}
```

N1013 at line 3, column 15.

#### 4.11.5 Block string literals

```
BlockStringLiteral :: `"""` WhiteSpace* LineTerminator BlockStringLine* BlockStringEnd
BlockStringLine :: BlockStringCharacter* LineTerminator
BlockStringEnd :: U+0020* `"""`
BlockStringCharacter :: SourceCharacter but not one of U+000A U+000D
```

The productions give the shape. BlockStringRead says how the literal is read, and BlockStringValue gives its
value:

```
BlockStringRead(opening):
  1. After the opening `"""`, skip WhiteSpace. If the next character is not a LineTerminator, raise N1014:
     an opening `"""` ends its line.
  2. Let lines be an empty list.
  3. Repeat:
     a. If the file ends, raise N1011 with the span of the opening `"""`.
     b. Let raw be the characters up to the next LineTerminator or the end of the file.
     c. If raw, after its leading U+0020 characters, starts with `"""`:
        i.   Let indent be the leading U+0020 characters of raw.
        ii.  The literal ends after this `"""`. The rest of the line is read as tokens.
        iii. Return BlockStringValue(lines, indent).
     d. If raw contains `"""`, raise N1014: write one of the three quotes as `\"`.
     e. If raw contains U+0009, raise N1012: write `\t`.
     f. If raw ends with U+0020, raise N1014: a line in a block string does not end with a space.
     g. Append raw to lines, and go on after the LineTerminator.

BlockStringValue(lines, indent):
  1. Let texts be an empty list.
  2. For each line in lines:
     a. If line is empty, append the empty text to texts.
     b. Otherwise, if line starts with indent, append line without indent to texts.
     c. Otherwise, raise N1014 at that line: every line of a block string is indented at least as far as
        its closing `"""`.
  3. Read each text in texts as a sequence of StringParts (4.11.4), where `"` is a StringCharacter.
  4. Return the parts of all the texts in order, with a text segment holding U+000A (LINE FEED) between
     each two texts.
```

- The value does not include the line end after the opening `"""` or the one before the closing `"""`. To
  end the value with a line feed, leave an empty line before the closing `"""`.
- The indentation of the closing `"""` is removed from every line, so the formatter can re-indent a block
  string without changing its value (6.9).
- Line ends inside the value are always U+000A, whatever the file uses.
- Escapes and interpolations work as in 4.11.4, inside one line. Neither spans a line end.

Example:

```
says """
  What the buyer pays, large.
  When there is an original price, show it struck through.
  """
```

The value is the two lines `What the buyer pays, large.` and `When there is an original price, show it
struck through.`, joined by one U+000A.

#### 4.11.6 The text rule

- The value of every string literal and block string literal MUST meet the content string rule of the 0.1
  format ([../SPEC.md](../SPEC.md), section 3, "A string"): no control character other than tab, line feed
  and carriage return; no bidi embedding, override or isolate; no invisible character outside the positions
  that rule allows; and at most 4,096 characters, counted as that rule counts them. Interpolations are left
  out of this check; their values are checked when they are used.
- A literal that breaks the rule is N1006, a value check, with the span of the literal.

Note: the 0.1 format's clean-text rule (section 2) refuses control characters, line feed included, in the
strings of a definition file. Chapter 11 says how version 1.0 carries a literal whose value holds one.

#### 4.11.7 Money and dates

There is no money token and no date token. A money value and a date value are written as calls of built-in
functions with literal arguments:

- `money(499.00, "INR")`: an amount, as a decimal or integer literal, and an ISO 4217 currency code, as a
  string literal of three capital letters.
- `date("2026-12-11T09:30:00Z")`: a date and time with an offset, in the form RFC 3339 defines.

The syntactic grammar reads both as ordinary calls (5.9). Chapter 8 says when such a call is a constant and
how its arguments are checked.

Note: a currency sign in the lexer would tie the language to a list of currencies, and a money token would
invite arithmetic on floating-point amounts.

#### 4.11.8 `true`, `false` and `null`

These are hard keywords used as literals (5.9). Chapter 8 gives their types.

#### 4.11.9 Generated-code hashes

```
GenHash :: `@sha256:` LowerHexDigit{64} [lookahead ∉ {Letter, Digit, `_`}]
LowerHexDigit :: one of `0`..`9` `a`..`f`
```

- A GenHash names the content of a generated region (5.10). The drafting tool writes it; chapter 10 gives
  its meaning.
- An `@` that does not start a GenHash is N1020: another algorithm name, capital hexadecimal digits, or a
  number of digits other than 64.

### 4.12 Punctuators

```
Punctuator :: one of
  `(`  `)`  `{`  `}`  `[`  `]`  `,`  `:`  `.`  `...`  `=`  `=>`  `->`  `$`  `?`  `??`  `_`
  `==`  `!=`  `<`  `<=`  `>`  `>=`  `+`  `-`  `*`  `/`  `%`  `!`  `&&`  `||`
```

- The longest match wins: `...` before `.`; `=>` and `==` before `=`; `->` before `-`; `??` before `?`; `<=`
  before `<`; `>=` before `>`; `!=` before `!`.
- `>>` and `<<` are not tokens. Each is two tokens, so `list<list<integer>>` closes two type argument lists.
- `_` is a token only where it touches no letter, digit or `_` (4.9).

The lexer refuses these characters and sequences, each with a fix:

| Written | Error | Fix |
|---|---|---|
| `;` | N1007 | Remove it. A line end ends a statement. |
| `'` | N1007 | Strings use double quotes. |
| `&` or `\|` alone | N1007 | Write `&&` or `\|\|`. |
| `#`, `` ` ``, `~`, `^`, or `\` outside a string | N1007 | Remove it. |
| `?.` | N1017 | There is no optional chaining. Check for `null` first, for example `x != null ? x.y : fallback`. For a conditional, put a space after `?`. |
| `++` or `--` | N1017 | Write `x = x + 1`. For two minus signs, write `a - -b`. |
| `+=`, `-=`, `*=`, `/=` or `%=` | N1017 | Write `x = x + y`. |
| `===` or `!==` | N1017 | Write `==` or `!=`. |
| `..`, not part of `...` | N1017 | A range is written `1...20`. |

### 4.13 Lexical limits

| Limit | Ceiling | Error |
|---|---|---|
| bytes in a source file | 65,536 | N1002 |
| characters in a name | 48 | N1008 |
| brackets open at once | 64 | N1018 |
| value of an integer literal | 9,007,199,254,740,992 | N1021 |
| digits in a decimal literal | 18, at most 8 of them after the point | N1021 |
| seconds in a duration literal | 9,007,199,254,740,992 | N1021 |
| hexadecimal digits in `\u{…}` | 6 | N1012 |
| characters in a string literal's value | 4,096, as the text rule counts | N1006 |

These limits belong to the language version (P5). A later language version may raise one and never lowers
one (G5).

### 4.14 Lexical diagnostics

| Code | Name | Kind | Span | What is wrong, and the fix |
|---|---|---|---|---|
| N1001 | invalidEncoding | lexical | first byte of the first ill-formed sequence | The file is not UTF-8. Save it as UTF-8. |
| N1002 | fileTooLarge | lexical | the byte at offset 65,536 | The file is over 65,536 bytes. Split it. |
| N1003 | forbiddenCharacter | lexical | the character | A control, bidi, separator or invisible character (4.2, 4.3), or a CR without LF. Remove it, or write it as an escape in a string. |
| N1004 | notNormalized | value check | the literal or comment | Not in NFC (4.4). Run `namus fmt`. |
| N1005 | nonASCII | lexical | the character | A character outside ASCII, outside a string and a comment. Rename with `a`..`z`, `A`..`Z`, `0`..`9`; put text in a string. |
| N1006 | textRule | value check | the literal | The value breaks the text rule (4.11.6). |
| N1007 | unknownCharacter | lexical | the character | No token starts with it (table in 4.12). |
| N1008 | nameTooLong | value check | the name | Over 48 characters. Shorten it. |
| N1009 | badNumber | lexical | the number | A leading zero, a point without digits on both sides, or `_` in a number. |
| N1010 | unknownUnit | lexical | the letters after the digits | Not `s`, `m` or `h`. There are no exponents. |
| N1011 | unterminatedString | lexical | the opening quote or quotes | The string does not close before its line, or the file, ends. |
| N1012 | badEscape | lexical | the escape, or the tab | An unknown escape, a bad `\u{…}`, or a raw tab (write `\t`). |
| N1013 | badInterpolation | lexical | the `{` | `{` does not start a path. Write `\{` for a brace. |
| N1014 | badBlockString | lexical | the line or the delimiter | The layout of a block string (4.11.5). |
| N1015 | reservedWord | syntax | the word | A reserved word where a name is expected. Choose another name. |
| N1016 | keywordAsName | syntax | the word | A hard keyword where a name is expected. Choose another name. |
| N1017 | unsupportedOperator | lexical | the sequence | See the table in 4.12. |
| N1018 | nestingTooDeep | lexical | the bracket | More than 64 brackets open at once. |
| N1019 | underscoreInName | lexical | the `_` | Names are camel case: `unitPrice`. |
| N1020 | badHash | lexical | from the `@` to the end of the word | Not `@sha256:` and 64 lowercase hexadecimal digits. |
| N1021 | numberOutOfRange | value check | the literal | Beyond a ceiling of 4.13. |
| N1022 | unclosedBracket | lexical | the opening bracket | The bracket is still open at the end of the file. Close it. |
| N1023 | unmatchedBracket | lexical | the closing bracket | Nothing open matches it. Remove it, or open its block. |

## 5. Syntactic grammar

<!-- Part 1 writes this chapter. -->

## 6. Canonical format

<!-- Part 1 writes this chapter. -->

## 7. Diagnostics

<!-- A later part writes this chapter: the one diagnostic schema (code, name, severity, file, span, rule,
found, allowed, fix, message), the text and JSON forms, and the full code list. The N10 codes are defined
where their rules are, in 4.14 and 5.12; this chapter lists them and adds the other groups. -->

## 8. Static semantics of the M1 subset

<!-- A later part writes this chapter: names and scopes, the type system, marks and labels, and every
validation rule as a named rule with its counter-example. -->

## 9. Lowering to the IR

<!-- A later part writes this chapter: for each M1 construct, the IR it produces, written as algorithms. -->

## 10. Constructs whose meaning comes later

<!-- A later part writes this chapter: each construct the grammar of chapter 5 accepts whose static or
dynamic meaning this revision does not define yet, and what a compiler of this revision does with it. -->

## 11. The IR

<!-- A later part writes this chapter: the 0.1 format as the IR of 1.0, what 1.0 adds and changes, the IR
version, and the launch verifier. -->

## 12. Appendices

<!-- Later parts add the appendices here, among them the format of the conformance vectors (2.6). -->
