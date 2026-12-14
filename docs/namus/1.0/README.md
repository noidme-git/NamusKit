# Namus 1.0 (draft)

This folder holds the draft of Namus 1.0: the language whose source files end in `.nms`. A compiler checks a
project of `.nms` files and lowers it to the Namus 0.1 format, which NamusKit loads today. So 0.1 becomes
the IR of 1.0.

**Status: draft.** Nothing here is normative until version 1.0 is final. Any part may change before then.
The format that ships today is Namus 0.1, defined in [../SPEC.md](../SPEC.md).

**New to Namus?** Start with the short tour, [SPEC.md section 1.3](SPEC.md#13-a-short-tour): a first app,
state and an action, a component, data from a server and an action that waits, each from a different kind
of app.

## What is here

| Path | What it is |
|---|---|
| [SPEC.md](SPEC.md) | The language: lexical and syntactic grammar, canonical format, diagnostics, static semantics of the M1 subset, lowering to the IR, the constructs whose meaning comes later, the IR, and the appendices. |
| [examples/shop](examples/shop) | The 0.1 shop example written in `.nms`. Building it is the exit test of the M1 subset. |
| [vectors](vectors) | The conformance corpus. [vectors/vectors.json](vectors/vectors.json) lists every vector with its kind, input and expected outcome. |

## How the files relate

- **SPEC.md is the one source of truth.** The examples and the vectors follow it. Where they differ, the
  document wins, and the vector is a defect.
- **Every counter-example in SPEC.md is a vector.** The corpus adds a counter-example for every diagnostic
  code and every named rule SPEC.md defines, format pairs, token and outline vectors, lowering vectors and
  runtime vectors. SPEC.md chapter 12 gives the layout, says how to run each kind, and names the one code
  no vector can show.
- **The shop example lowers to `vectors/lower/shop`.** That bundle is the 0.1 shop example with the
  differences SPEC.md section 12.6 lists, such as derived string keys.
- **Resource files stay in the 0.1 format.** Themes, the settings file and the String Catalog are the same
  JSON files a 0.1 project holds (SPEC.md section 8.3).
- **The IR is the 0.1 format.** [../SPEC.md](../SPEC.md) defines it, and SPEC.md chapter 11 adds the rules
  that version 1.0 relies on.

## What this draft defines, and what comes later

This revision defines the whole grammar and the canonical format of version 1.0, and the meaning of the M1
subset: what the 0.1 format can express. Every other construct parses, and a compiler of this revision
refuses it with N1901 until a later revision defines it. SPEC.md chapter 10 lists each one with its
milestone.
