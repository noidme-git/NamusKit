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
2. For a refused file, MUST report as the file's first diagnostic the one this document defines for the
   first error that a reading of the file, from its first byte to its last, detects: the same code and the
   same span. An error is detected where the reading can no longer go on. Its span may point earlier: an
   unclosed bracket is detected at the end of the file and points at the bracket (4.7).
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
4. MUST NOT refuse a file because of a static error (chapter 8). Formatting needs only the grammar.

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

<!-- Part 1 writes this chapter. -->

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
