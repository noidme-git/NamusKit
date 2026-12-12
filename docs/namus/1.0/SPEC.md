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

<!-- Part 1 writes this chapter. -->

## 3. Notation

<!-- Part 1 writes this chapter. -->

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
