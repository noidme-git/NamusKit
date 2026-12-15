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

New to Namus? Start with the short tour (1.3).

### 1.2 Terms

| Term | Meaning |
|---|---|
| project | the files a compiler checks together: a manifest and the source files it covers |
| app | a project whose manifest is `app.nms` |
| package | a project whose manifest is `package.nms`, used by other projects |
| manifest | the source file that describes a project: for an app, `app.nms`, with its name, edition, locales, first screen, backends and the capabilities it needs (8.8.1) |
| source file | a file with the extension `.nms` |
| declaration file | a source file that holds one screen, one component or one prompt, with a screen's or a component's own types (5.2) |
| library file | a source file of `type`, `enum`, `func`, `model` and `endpoint` declarations, which every file of the project can name (5.2, 8.3) |
| declaration | a top-level construct of a source file: a screen, component, model, record type, enumeration, function, prompt, endpoint, manifest or test |
| member | a construct directly inside a declaration's braces, such as a property, a state, an action or a clause |
| statement | a construct inside a block of a view, an action, a function or a test |
| expression | a pure computation of a value |
| screen | a declaration headed `screen`: one page of an app, with its state, sources, actions, alerts and root view (8.8.2) |
| component | a declaration headed `component`: a view that screens and other components call by name; its level is computed (8.8.3) |
| root view | the view statements among the members of a screen or a component: what it draws (5.4) |
| view | what draws: a call of an atom or a component, or an `if`, `for` or `match` that chooses such calls (8.10) |
| modifier | `.name(…)` after a view call, which changes how that view is drawn, such as `.padding(.small)` (8.9.3) |
| own type | a record or an enumeration declared after the screen or component of a declaration file, and seen only in that file (5.2, 8.4.1) |
| record | a type with named fields, declared with `type` (8.8.4) |
| enumeration | a type with a fixed list of cases, declared with `enum` (8.8.4) |
| state | a value that a screen or the app keeps, declared with `state`, which actions and bindings change (5.4, 8.11.3) |
| atom | a component drawn by the host's native code and registered with the runtime |
| vocabulary | what the host registered, as the compiler reads it: atoms with their properties, slots and events; capabilities; data providers; native screens; record and enumeration types; and the cases it adds to `SurfaceRole` and `Permission` (8.1, 8.5.1) |
| action | a named block of statements that runs when something happens; the only place an effect occurs |
| effect | an operation whose result is seen outside the evaluation, such as a network call, a navigation or an alert |
| event | something that happens to a view or a screen, such as `tap` or `appear`, which an `on` handler handles (8.8.2, 8.10.1) |
| endpoint | a declaration that says where data comes from: a request to a backend, a data provider or bundled content (8.8.5) |
| mark | `sensitive` or `plain`, written after a type to say whether its values are personal data |
| edition | the integer in a manifest that says which edition of the language its files are written in (2.5) |
| IR | the intermediate representation: the JSON files of the 0.1 format that a compiler writes and a runtime loads (chapter 11) |
| IR bundle | the files a compiler writes and a runtime loads |
| capability | an effect the host registers, such as adding an event to a calendar (0.1 §13, 8.11.2) |
| slot | a named place in an atom or a component where the caller puts views (5.6) |
| binding | a reference to a state that the callee may write, written `$x` (5.9) |
| fragment | the IR form of a component (0.1 §6, 9.5.3) |
| words | text for people: a string literal in a text place, translated through the String Catalog (8.7) |
| catalog | the String Catalog `<stringTable>.xcstrings`, which holds the words of each locale (8.7.3) |
| theme | a resource file of the 0.1 format, `themes/<id>.namus.json`, that sets the colours, fonts and sizes the screens use (0.1 §1, §7) |
| data source | a screen's `source` member: values it loads, in one of four phases (8.8.6). "Source" alone, as in "source file", means the `.nms` text |
| host | the app that embeds the runtime and registers atoms, capabilities and backends |

### 1.3 A short tour

This section is informative. It shows the language in seven short steps, with code from several kinds of
app, and names the sections that hold the rules. The atoms it calls, such as `Text`, `Button` and
`Stepper`, are those of the vocabulary of the vectors (12.3); an app calls the atoms its host registers.
The vector `lower-smallest-app` holds the files of step 1, and `lower-tour` those of steps 2 to 5, each
with the IR it lowers to (12.1.4).

**1. A first app.** The smallest app is three files (8.8.1). The manifest, `app.nms`, names the app and its
first screen:

```
app Hello {
  edition: 1
  root: Home()
  sourceLocale: "en"
  theme: "plain"
}
```

The screen, `Home.nms`, draws one view, its root view (8.10.2):

```
screen Home() {
  Text("Hello")
}
```

The third file is the theme, `themes/plain.namus.json`, which sets every colour, font and size (1.7). A
string literal in a view is words: the compiler gives it a key in the catalog, which holds its translation
for each locale (8.7).

**2. State and an action.** A habit tracker counts glasses of water. `Water.nms`:

```
screen Water() {
  title: "Water"

  state glasses: integer plain = 0

  action drink() {
    glasses = glasses + 1
  }

  VStack(spacing: .medium) {
    Text("{glasses} glasses today", role: .title)
    Button("Drink a glass") { on tap { drink() } }
    Stepper("Glasses", value: $glasses, minimum: 0)
  }
  .padding(.medium)
}
```

- A `state` keeps a value while the screen is shown. It writes its type and its mark: `plain`, since a count
  of glasses is not personal data (8.6). It starts from a constant (8.5.7).
- An `action` changes state. It runs from a handler such as `on tap { … }`: an action called where a view
  goes is an error (5.6). In an action, `if` has no `else` yet (1.5).
- `{glasses}` puts a value into the words (8.7.2). The catalog gives each locale its plural forms (8.7.3).
- `$glasses` is a binding: the stepper changes the state itself (5.9).
- Sizes come from the theme: `.padding(.medium)` takes one of its spacings, and `.frame(width: .fill)` fills
  the space the view is given. Neither takes a number (8.9.3).
- `namus fmt` prints the members in a fixed order: properties, then state, then actions, then the root view
  (6.7).

**3. A component.** A fitness app shows a figure and what it measures, on more than one screen. A type that
several files use goes in a library file (5.2). `activity.nms`:

```
enum Measure {
  case steps
  case minutes
}
```

`Figure.nms`:

```
component Figure(value: integer plain, measure: Measure plain) {
  VStack(alignment: .leading) {
    Text("{value}", role: .headline)
    match measure {
      case .steps => Text("steps", role: .caption)
      case .minutes => Text("minutes", role: .caption)
    }
  }
}
```

`Today.nms`:

```
screen Today() {
  HStack(spacing: .large) {
    Figure(value: 8000, measure: .steps)
    Figure(value: 45, measure: .minutes)
  }
}
```

- A screen calls a component by its name, from any file of the project (8.4.1, 8.8.3). `import` comes in a
  later milestone (D1).
- A `match` over an enumeration has an arm for each case, or a `case _` (8.10.5). A case has no words of its
  own, so the arms choose them (8.7.2).
- A parameter of a component takes a value, not words: a string literal passed to a `string` parameter would
  never be translated (8.7.1). An enumeration, such as `measure`, lets the component choose its words.

**4. Data from a server.** A reading app lists books. A library file declares a record, with `type`, and an
endpoint. `library.nms`:

```
type Book {
  id: id plain
  title: string plain
}

endpoint books() -> list<Book> plain {
  backend: .api
  method: .get
  path: "books"
}
```

`Books.nms`:

```
screen Books() {
  title: "Books"

  source books = library.books()

  on refresh { await data.reload(books) }

  match books {
    case .loading => ProgressView()
    case .empty => EmptyState("No books yet")
    case .failed => Text("Couldn't load the books")
    case .loaded(shelf) =>
      List {
        for book in shelf key book.id {
          ListRow(book.title)
        }
      }
  }
}
```

- Each field of a record has a type and a mark (8.8.4), and no default value (5.3). An endpoint says where
  data comes from: here a `get` request to the backend `api`, an entry of the manifest (8.8.1, 8.8.5).
- A `source` reads an endpoint. Its phase is `.loading`, `.empty`, `.failed` or `.loaded`, and a `match` over
  it has an arm for each phase (8.10.5). Each arm holds one view (8.10.2). When a value its arguments read
  changes, the source asks again (11.6, rule 8).
- In a view, `for` needs `key`, which tells the rows apart (8.10.4). A value from content, such as
  `book.title`, is shown as it is (8.7.1).
- `on refresh` handles the screen's refresh event (8.8.2). `data.reload` finishes later, so it is written
  with `await` (8.11.2).

**5. An action that waits.** A photo app lets a person like a photo. Its manifest adds `needs api.send`,
since an action sends a request (8.8.1). `photos.nms`:

```
type Likes {
  count: integer plain
}

endpoint like(photoID: id plain) -> Likes plain {
  backend: .api
  method: .post
  path: "photos/{photoID}/like"
}
```

`Photo.nms`:

```
screen Photo(photoID: id plain) {
  state likes: integer plain = 0
  state isSending: bool plain = false

  action like() {
    isSending = true
    do {
      let total = await photos.like(photoID: photoID)
      likes = total.count
    } catch {
      alert.show(likeFailed)
    } finally {
      isSending = false
    }
  }

  alert likeFailed {
    title: "Couldn't like the photo"
    message: "Check your connection and try again."
    button "OK"
  }

  VStack(spacing: .small) {
    if likes > 0 {
      Text("{likes} likes")
    } else {
      Text("No likes yet")
    }
    Button("Like") { on tap { like() } }
      .disabled(isSending)
  }
}
```

- `await` marks an effect that finishes later, such as a request (8.11.2). Outside a `do`, the statements
  after it run only if it succeeds; if it fails, the action ends and the runtime shows its own words
  (8.11.3).
- In a `do`, a failure runs the `catch` block, and `finally` runs after either. `let total = await …` names
  the result for the statements after it. `catch e { … }` names the error, and `e.kind` is its `ErrorKind`,
  such as `.offline` (8.5.1). A second request in the same `do` needs a `do` and a `catch` of its own
  (8.11.3).
- `alert.show(likeFailed)` shows an alert of the screen. It finishes at once, so it takes no `await`
  (8.11.2). An alert has a `title`, an optional `message`, and its buttons. A button's block holds action
  statements, with no `on tap` (8.8.2).
- In a view, `if` takes `else` and `else if` (8.10.3).

**6. Moving between screens.** `navigate.push(Photo(photoID: photo.id))` opens a screen,
`navigate.present(Filters(), style: .sheet)` shows one as a sheet, and `navigate.back()` and
`navigate.dismiss()` close them (8.11.2). A screen gives no value back yet (1.7): screens that share a value
keep it in app state, `app.x` (8.8.1).

**7. Personal data.** Mark a value `sensitive` when it is, or may be, personal data, such as a name, a
message or a health record. The compiler then keeps it out of plain state, links, and backends that do not
take sensitive values (8.6). The example in 8.6 shows such a value on its safe path.

**Other everyday forms.**

| To | Write | Rules |
|---|---|---|
| combine conditions | `a && b`, `a \|\| b`, `!a` | 8.5.5 |
| show a value that may be missing | `if note != null { Text(note) }` | 8.5.8 |
| give a view a name for VoiceOver | `.a11y(label: "Close")`, with `hint`, `value`, `hidden`, `isHeader`, `combine` and `sortPriority` beside it | 8.9.3, 8.10.1 |
| put views in a slot of an atom | `slot actions { … }` in the call's block, beside its `on` handlers | 5.6, 8.10.1 |
| add a button to the toolbar | `toolbar { … }` with a `ToolbarItem(placement: .primaryAction) { … }` for each item; the placements are the cases of `ToolbarPlacement` | 8.5.1, 8.8.2 |
| style an atom | a property the atom takes, such as `Button("Save", style: .primary)`; the modifiers are a fixed list | 8.9.3, 12.3 |
| share a type between files | a library file of `type`, `enum` and `endpoint` declarations | 5.2, 8.3 |

### 1.4 What this document is for

This document defines the language precisely enough that a person who reads only this document can build a
conforming compiler, formatter or runtime. Two conforming implementations agree on every input: they accept
and refuse the same files, report the same first error at the same place, print the same canonical format
and write the same IR.

### 1.5 Scope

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

**What M1 cannot write yet.** Each row names something that chapter 10 keeps for a later milestone, and how
to write the same thing in M1 meanwhile. This table is informative. 1.7 lists five more needs, which no row
of chapter 10 names, each with its milestone; the row of words passed to a screen is one of them.

| To write | In M1, write instead | Comes in |
|---|---|---|
| two views where one view goes, such as a root view | one container that holds them, such as `VStack { … }` | M2 (D25) |
| a component that takes content or a slot, or a block or a handler on its call | parameters for the values it shows; draw what varies in the screen | M2 (D19, D26, D27) |
| words passed to a component | an enumeration parameter whose cases the component turns into its own words, with a `match` inside a container; or the value the words are built from, such as a name from content (8.7.1) | M2 (D24) |
| words passed to a screen | one screen for each set of words, or an enumeration parameter whose cases the screen turns into words in its views; its `title` cannot choose between words (N0404) | M2 (1.7) |
| a component's own state, sources, actions or alerts | keep them in the screen, and pass the component the values it shows | M2 (D12) |
| a component that reports an event or changes state through a binding, and a handler that names an event's payload | draw the control in the screen, with its handler, or its binding `$x`, there | M2 (D11, D17, D20) |
| `derived` | the expression itself, where it is read | M2 (D10) |
| `else` in an action | `x = c ? a : b`, when both branches set one state; otherwise `if c { … }`, then `if !c { … }`, when the first block changes nothing that `c` reads | M2 (D30) |
| `match`, `return`, or a `let` of an expression, in an action | an `if` for each case, when no block changes the value matched; an `if` around the statements after the `return`; the expression itself, where the name is read | M2 (D31) |
| `for` in an action | nothing yet: an action runs no loop | M2 (D31) |
| assigning a field of a state, `cart.count = 1` | a state of its own for each value that changes | M2 (D34) |
| an action with parameters | a state that the action reads, set just before the call | M2 (D29) |
| a parameter with a default value | the argument, at every call | M2 (D18) |
| a function | the expression itself, with the built-in functions (8.5.6) | M2 (D5) |
| a refinement anywhere but on a `state`, such as `max 160` on a parameter, and `max` on a `list` | the refinement on the `state` that holds the value, such as `state bio: string max 160 sensitive = ""`: each value written to the state is checked (8.5.3) | M2 (D23) |
| building a record in an expression, such as `Filter(lowest: low, highest: high)`, and `.with(…)` | a state for each field, passed on one by one: as the parameters of a screen, or of an endpoint whose `body` names them (8.8.5) | M2 (D37) |
| an effect that finishes later outside the two shapes of 8.11.3, such as in a `catch` or an `if` block, or after the first effect of a `do`; a `do` around no such effect; `try?` | a call of an action that holds the effect at its top level; in a `do`, a nested `do` with a `catch` of its own for each effect after the first; no `do` where nothing waits; for `try?`, a `do` whose `catch` keeps the failure in a state, such as `failed = true` | M3 (D32) |
| an empty `catch` block | a `catch` block that handles the failure, such as `alert.show(saveFailed)`; or no `do`, so the runtime shows its own words (8.11.3) | M3 (D42) |
| in the block of an action `if`, a statement after a statement that waits | an action that holds the statement that waits and those after it, called as the last statement of the block (8.11.3) | M3 (D43) |
| contracts, examples and tests | nothing yet | M3 (D4, D14, D15) |
| a list in another order, such as sorted by price | the order the endpoint gives: let the endpoint take the order as a parameter | a later revision: no built-in function sorts a list |

**Limits that come from IR 0.1.** Some rules hold only because IR 0.1, the format this revision lowers to
(11.1), cannot carry the construct. A later revision lifts each one when the IR it lowers to can. This table
is informative.

| To write | Why IR 0.1 cannot carry it | In M1, write instead | Comes in |
|---|---|---|---|
| a `for` element named `data`, `error`, `index`, `it`, `params`, `result` or `screen` | a formula reads these names as its roots (0.1 §4) | another name: `for found in results key found.id` | M3 (D28) |
| inside a nested `for`, the position of an enclosing one | IR 0.1 names every position `index` (9.6) | draw the inner list in a component that takes the outer position as a parameter | M3 (D28) |
| a result name read after a later effect that waits | a `then` list has one `result`, that of its own action (11.6, rule 6) | write the value into a state before the next effect, and read the state | M3 (D35) |
| a line break or a tab in a string | 0.1 §2 refuses control characters in every string of a definition file (11.7) | one `Text` per line, in a `VStack` | M3 (D40) |
| a list of lists, or of optional values | a type of the 0.1 schemas has no such list (11.1) | a list of records, each with a list field | M3 (D45) |
| more than four effects that wait, one after another, in one block | each next step goes in the `then` list of the one before, and lists nest at most 4 deep (0.1 §16) | an action for the rest: a call starts its list at depth 1 (8.11.3) | a later IR version |

Run-time behaviour is the behaviour the 0.1 format defines, with the changes chapter 11 states.

### 1.6 Design principles

These principles decide every case this document does not foresee. Such a case is a defect in this
document: report it, and until it is fixed, follow the principles.

| # | Principle | What it settles |
|---|---|---|
| P1 | **One way per concern.** Where two spellings mean the same, either the formatter prints one of them, or the language refuses the other with an error that says how to write the one. Where two spellings could mean different things, the language accepts one and refuses the other. | Whether to allow a second form. |
| P2 | **Unknown names are errors.** A name the compiler does not know is an error that names the nearest valid names. It is never ignored and never replaced by a default. | Typos that would do nothing. |
| P3 | **Source declares; the host provides.** Components drawn by native code (atoms), capabilities and backends are registered by the host app in its native code. No construct in a source file creates one. | Whether a file can add a verb, an atom or a capability. |
| P4 | **Pure code, named effects.** Expressions and functions have no effects. Effects are a closed list the host registers, and they occur only in actions. | Where an effect may be written. |
| P5 | **Every bound is finite.** No limit is zero, infinite or "unlimited". Each is a positive integer with a ceiling set by the language version. | Settings that switch a limit off. |
| P6 | **Safe to paste.** Braces close what they open. Indentation carries no meaning. No character in a source file reorders the text around it. No character is hidden, except the joiners, variation selectors and tag characters that writing needs inside a string literal, each beside a drawn character (4.3, 4.11.6). | Text that reads one way and parses another. |
| P7 | **Familiar to read, simple to parse.** Views are calls with trailing blocks, and modifiers go on the lines below. The parser decides each construct from at most three tokens and never backtracks. | Syntax that needs backtracking. |
| P8 | **The device verifies again.** The runtime checks every bundle before it uses it. It recomputes every fact the compiler derived, and takes only the author's declarations as given (11.4). | Compiler defects becoming device defects. |
| P9 | **No product's rules.** The language holds no idea that only some kinds of app need. Such an idea, such as a chat bubble, a stock level or a delivery state, is a type, a case or a role that a vocabulary registers (G9), as in 0.1 §3. | Whether a built-in type, case or role may belong to one kind of app. |

### 1.7 What the language does not do

These are choices, not gaps.

- No source construct defines an atom, a capability or a backend (P3). A file uses what the host registered.
- No code arrives after the bundle is built. There is no way to evaluate text as code, and a runtime holds
  no compiler.
- Version 1.0 has no loop without a bound and no recursion. A `for` runs over a finite collection. The calls
  between functions, and between components, form no cycle.
- A screen sets no colours, fonts, sizes or radii. The theme owns them.
- Keywords are English words. In version 1.0, diagnostics are written in English.
- Names are ASCII. Text for people (string literals) and comments may use any script, right-to-left and
  Indic scripts included (4.5).

**Planned for later milestones.** These five are limits of this revision, not choices. Each is planned in
a topic of 10.3, with the milestone given here. Until then, write what the item says.

- Until M3, no construct runs when a value changes. A state changes only by an action or a binding, so the
  action that changes it does what follows; a control that changes a state through a binding reports an
  event when its vocabulary gives it one (8.10.1). A source asks again when its arguments change (11.6,
  rule 8).
- Until M3, a screen gives no value back to the screen that showed it. A value two screens share is app
  state, `app.x` (8.8.1), which each of them reads and writes.
- Until M2, a state starts from a constant (8.5.7). A state that starts from a parameter, from `env.now` or
  from loaded data is set by an action: in `on appear`, or in the handler of the control that starts the
  work.
- Until M2, a screen takes no words from the screen that shows it. A `string` parameter that reaches a text
  place takes no string literal (N1208, 8.7.1), and no parameter has the type `text`. Write one screen for
  each set of words, or give the screen an enumeration parameter whose cases it turns into words in its
  views.
- Until M2, words kept in a `string` state show untranslated: a string literal that a state starts from, or
  that an action writes into one, is a value (8.7.1). Keep an enumeration in the state, and choose the words
  in the view with `if` or `match`.

### 1.8 How to read this document

2.2 says which text is normative. An **example** shows a valid input. A **counter-example** shows the
smallest invalid input for a rule, with the diagnostic it must give; every counter-example is also a
conformance vector (2.6). A **note** explains intent.

Source text in examples is in canonical format (chapter 6), unless it is a counter-example or the text says
otherwise.

## 2. Conformance

### 2.1 Requirement words

The key words MUST, MUST NOT, REQUIRED, SHALL, SHALL NOT, SHOULD, SHOULD NOT, RECOMMENDED, NOT RECOMMENDED,
MAY and OPTIONAL in this document are to be interpreted as described in BCP 14 (RFC 2119 and RFC 8174) when,
and only when, they appear in all capitals, as shown here.

### 2.2 Normative text

Everything in chapters 2 to 12 is normative except examples, counter-examples, notes (1.8) and the
sections marked informative. A rule given as a grammar production, an algorithm or a table binds as much
as a sentence with MUST.

### 2.3 Conformance classes

This document defines three classes of implementation. One program may belong to more than one.

**A conforming compiler:**

1. MUST accept every project this document accepts, and refuse every project it refuses.
2. For a refused file, MUST report first, with the code and span this document defines: if the file has a
   lexical or syntax error (chapters 4 and 5), the one with the earliest detection point (4.6); otherwise,
   the error whose span starts first, and of errors whose spans start at the same byte, the one with the
   lowest code; 8.1 says which static errors count. A span may point earlier than its detection point: an
   unclosed bracket is detected at the end of the file and points at the bracket (4.7). The size and
   encoding checks of 4.1 come before all others.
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
- **A vocabulary is not a version.** The host's vocabulary grows by its own rule, G9 in 4.10.4, which names
  the one way a new vocabulary can refuse a project that built before it.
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
- **Unicode version.** This chapter uses the data of the Unicode Standard, version 16.0.0, and of no other
  version. The default-ignorable code points are the list in 4.3. Normalization Form C (4.4) uses the
  16.0.0 decompositions, canonical combining classes and composition exclusions. A code point that 16.0.0
  leaves unassigned has canonical combining class 0 and no decomposition, so NFC leaves it as it is. For
  example, the value U+0061 U+1ADD U+0301 is in NFC here; Unicode 17.0.0 gives U+1ADD the combining class
  220 and would compose U+0061 with U+0301. The Unicode version belongs to the edition: every language
  version of edition 1 uses 16.0.0, so a file never changes from valid to invalid because a host's Unicode
  data is newer.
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

A **default-ignorable code point** draws nothing. The default-ignorable code points are exactly these, the
code points that have the Default_Ignorable_Code_Point property in Unicode 16.0.0:

```
U+00AD  U+034F  U+061C  U+115F..U+1160  U+17B4..U+17B5  U+180B..U+180F  U+200B..U+200F
U+202A..U+202E  U+2060..U+206F  U+3164  U+FE00..U+FE0F  U+FEFF  U+FFA0  U+FFF0..U+FFF8
U+1BCA0..U+1BCA3  U+1D173..U+1D17A  U+E0000..U+E0FFF
```

This list is normative; an implementation does not need the Unicode data files for it. Some of these code
points are also forbidden by 4.2. Each of the others is allowed raw only where text needs it:

| Where | Allowed raw | Any other default-ignorable code point |
|---|---|---|
| string literal | U+200C (ZERO WIDTH NON-JOINER) and U+200D (ZERO WIDTH JOINER); the variation selectors U+FE00..U+FE0F and U+E0100..U+E01EF; the tag characters U+E0020..U+E007F | N1003 |
| comment | none | N1003 |
| anywhere else | none | N1003 |

- A string value that needs another one, such as U+00AD (SOFT HYPHEN), writes it as an escape, `\u{ad}`, so
  it can be seen in the source. The value is held to the text rule (4.11.6).
- The characters allowed raw are still held to the text rule: for example, a joiner stands beside a drawn
  character, and a variation selector follows one directly.
- A comment holds no default-ignorable code point, so it can carry no invisible text. An emoji in a comment
  is written without its variation selector or joiner.

Counter-example: variation selectors in a comment.

```
screen Note() {
  // Draft︀︁︂
  Text("Note")
}
```

N1003 at line 2, column 11. Write `// Draft`.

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
  Text("cafe\u{301}")
}
```

N1004 at line 2, column 8. `namus fmt` rewrites the literal to `"café"`. Write `Text("café")`.

### 4.5 Text in any script

- String literals and comments may hold text in any script, written raw in the order it is read. For Indic
  scripts this includes the letters, the vowel signs, the virama, the nukta and the other combining marks.
  None of these is a default-ignorable code point, so 4.3 does not touch them.
- U+200C and U+200D change how letters join, for example to keep a half form in Devanagari. They are allowed
  raw in string literals. Comments refuse them (4.3): a comment never reaches a person's screen, so it gives
  up the joiners and in exchange holds no invisible character at all.
- NFC changes some Indic text that looks unchanged. Several letters with a nukta have a precomposed code
  point that NFC replaces with the base letter and U+093C (DEVANAGARI SIGN NUKTA): U+0958 (DEVANAGARI LETTER
  QA) becomes U+0915 U+093C, and likewise U+0959..U+095F. Bengali, Gurmukhi and Odia have letters of the same
  kind. In Tamil, a vowel sign typed in two parts, U+0BC6 U+0BBE, becomes U+0BCA. A keyboard that writes the
  other form gives N1004, and `namus fmt` fixes it.
- Right-to-left text, such as Arabic or Hebrew, is written raw too. The direction marks U+200E
  (LEFT-TO-RIGHT MARK), U+200F (RIGHT-TO-LEFT MARK) and U+061C (ARABIC LETTER MARK) are refused raw (4.2),
  because nothing shows them, so a string that needs one writes it as an escape, such as `\u{200f}`. In a
  text place (8.7.1) the value passes the text rule (4.11.6) where 0.1 §3 allows a mark, and the mark
  reaches the catalog. In any other string, such as `verbatim(…)`, the value reaches the IR, which refuses
  every mark: N0105 (11.7).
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

- The lexer reads from the start of the file. At each point it skips Ignored text. If a sequence that 4.12
  refuses starts there, that is a lexical error. Otherwise, if a number run (4.11.10) starts there, the
  lexer reads the whole run: it is a number token, or the error 4.11.10 gives. So `.5` is N1009, never the
  punctuator `.` followed by `5`. Otherwise the lexer reads the longest Token that starts there. If no token
  starts there, that is a lexical error too: the one this chapter names for the text there (4.9 for names
  and `_`, 4.11 for literals), or N1007 if it names none.
- A line terminator is Ignored, but it may also produce a NEWLINE token (4.7).
- Two tokens need white space between them only where the longest match would join them: `a+b` is three
  tokens, `ab` is one.
- **Detection point.** Every lexical and syntax error has a detection point: the byte offset where reading
  finds it. For a lexical error it is the start of its span, except that N1011 is detected at the line end
  or file end the string reaches, and N1022 at the end of the file. For a syntax error (chapter 5) it is the
  start of the first token the parser cannot accept, or the end of the file; 5.12 names the codes whose
  span starts elsewhere.
- **Which error comes first.** The lexer stops at its first lexical error, and reads no token from the text
  that holds it. Its **stop point** is where the token it was reading, or tried to read, would start: the
  first character of the string literal, block string literal, comment, number run or GenHash that holds the
  error; for N1019, the first character of the run of letters, digits and `_` that holds the `_`; the
  refused character or sequence itself, a character N1005 refuses included; the bracket that 4.7 refuses;
  and for N1022, the end of the file. The parser reads only the tokens before the stop point, and reaching
  their end is not a syntax error. If the text at the stop point holds more than one error, such as a
  string with a bad escape that never closes, the first is the one with the earliest detection point, and
  of two at the same point, the one with the lower code. So the first error of a file is the first syntax
  error in the tokens before the stop point, and otherwise that lexical error. N1022, which the lexer finds
  at the end of the file, comes before a syntax error found there. The first error of a file does not
  depend on how far ahead a parser looks.

Counter-example: the second string never closes. The parser never sees it, so the error is not that a
string cannot follow the first one.

```
screen Title() {
  title: "Shop" "Home
}
```

N1011 at line 2, column 17. Write one closed string: `title: "Shop Home"`.

### 4.7 Line ends, brackets and the NEWLINE token

A line end ends a statement, a member or a declaration. So the lexer turns some line terminators into
`NEWLINE` tokens. It also keeps a stack of the brackets that are open.

A **statement end** is a token after which a statement can be complete:

- a Name, except the hard keywords `await`, `case`, `catch`, `do`, `else`, `finally`, `for`, `if`, `in`,
  `let`, `match` and `try` when the token before them is not `.`. After `.` every Name is a case name or a
  member (5.9), so a line that ends with `.in` ends a statement;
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
Write the closing `}` on the line after the state.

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
- A `_` that touches a letter, a digit or another `_`, outside a number run (4.11.10), is N1019, with the
  span of the first such `_`. So `unit_price`, `_price`, `price_` and `_1` are N1019: names are written in
  camel case, `unitPrice`. A `_` that touches no letter, digit or `_` is the wildcard punctuator (4.12).
- A character that is not ASCII, outside a string literal and a comment, is N1005, unless 4.2 or 4.3 already
  refuses it. Names use the letters `a`..`z` and `A`..`Z` and the digits `0`..`9`. Text in another script goes
  in a string literal.

Note: names are ASCII for three reasons. The IR, its string keys, the lock and file names are ASCII, so a name
lowers unchanged. No two names can look alike while being different characters, as Latin `a` (U+0061) and
Cyrillic `а` (U+0430) do, in a language where a lookalike name could read a different value. And a later
version can widen the set of name characters (G1); it could never narrow it.

Counter-examples:

```
screen Fare() {
  state preço: money plain = money(0.00, "BRL")
}
```

N1005 at line 2, column 12: an accented letter is not ASCII either. Write
`state price: money plain = money(0.00, "BRL")`.

```
screen Shop() {
  state unit_price: integer plain = 1
}
```

N1019 at line 2, column 13. Write `state unitPrice: integer plain = 1`.

### 4.10 Keywords

#### 4.10.1 Hard keywords

```
await  case  catch  do  else  false  finally  for  if  in  let  match  null  return  true  try
```

A hard keyword is never a name. Where the parser could accept an Identifier, a hard keyword is N1016, unless
an earlier step of 5.12 finds another code: `state for: …` and `x = for` are N1016. A place that takes only
certain contextual keywords, such as the start of a declaration, takes no Identifier, so `for Foo() {}` at
the start of a file is N1030 (5.12).

#### 4.10.2 Contextual keywords

A contextual keyword is a keyword only in the positions listed here. Anywhere else it is an ordinary
Identifier, so a field may be named `state` and a parameter `key`.

| Position | Words |
|---|---|
| start of a declaration | `app` `component` `endpoint` `enum` `func` `import` `model` `prompt` `public` `screen` `test` `type` |
| start of a member | `action` `alert` `asks` `bottom` `derived` `event` `example` `gen` `instructions` `limits` `may` `must` `needs` `never` `on` `persist` `preview` `says` `source` `state` `toolbar` `uses` |
| in a parameter list | `slot` |
| in the block of a view call (an atom or a component) | `on` `slot` |
| in an alert | `button` `role` |
| in an example or a test | `expect` `given` |
| in a `for` head | `key` |
| in a type | `binding` `max` `plain` `sensitive`, which never name a type (5.5), and the built-in type names of 4.10.5 |

Property names (such as `title`), the entry words of a manifest (5.4), the check words of a phrase (5.10),
and the names of atoms, modifiers and events are not keywords. They are vocabulary or table entries, and
chapter 8 checks them.

#### 4.10.3 Reserved words

```
async  break  class  const  continue  default  defer  eval  exec  export  extension  guard
impl  internal  loop  macro  module  new  package  private  protocol  self  static  struct
super  switch  this  throw  trait  unsafe  var  where  while  with  yield
```

- A reserved word is never a name. Wherever the parser cannot accept a reserved word, it is N1015, unless an
  earlier step of 5.12 finds another code: `state class: …` and `class Foo {}` are N1015. The message says
  the word is kept for a later version.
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
| G8 | An enumeration may gain cases. The built-in enumerations of 8.5.1 and the enumerations of a vocabulary are **open**: a `match` over one ends with `case _`, even when it matches every case (8.10.5), so a new case refuses no file. The enumerations a project declares, and the phases of a source, are closed. |
| G9 | A vocabulary only adds. A new version of a host or a kit adds atoms, optional properties, slots, events, capabilities, providers, native screens, types, and cases: to its own enumerations, and to the built-in ones that 8.5.1 opens to it. It changes nothing it already declares: it never removes, renames or reorders a name, and never changes a type or a mark, whether a property is required or constant, which property is written without a label, whether an atom needs a name for VoiceOver and where it takes it from, or whether an event is a person's action. So the order of labelled arguments (8.9.2) holds. An added name can meet a name the project declares: that is N0318, N0319 or N1103 at the project's name, and the project renames its own. This is the one way a vocabulary update can refuse a project that built before it. |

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
  directly by `_` are N1009. 4.11.10 gives the span of each.
- The value is the decimal integer. A value above 9,007,199,254,740,992 (2^53) is N1021, a value check.
- A literal has no sign. `-5` is the prefix `-` applied to `5` (5.9).

Note: the IR writes integer literals as JSON numbers, which carry integers exactly up to 2^53.

#### 4.11.2 Decimal literals

```
DecimalLiteral :: IntegerPart `.` Digit+ [lookahead ∉ {Letter, Digit, `_`}]
```

- A decimal point has digits on both sides. A `.` directly after digits and followed by neither a digit
  nor `.` is N1009 (write `1.0`). A `.` directly followed by a digit, with no digit before it, is N1009
  (write `0.5`).
- There is no exponent and no `_`: in `1e5` the `e5` is N1010, and `1_000` is N1009.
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
- Any other letters directly after digits, as in `5d`, `500ms`, `2min` or `1e5`, are N1010 (4.11.10). These
  spellings stay free for later units (G1).
- A value above 35,999,999 seconds (9,999 hours, 59 minutes and 59 seconds) is N1021. This is the longest
  duration the IR can write (9.4).
- `0s` is a valid literal. Where a duration must be more than zero, as an endpoint's `timeout` and a cache's
  `maxAge` are (8.8.5), chapter 8 refuses it.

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
- A raw tab is N1012, with the span of the tab: write `\t`.
- A `\` followed by anything other than the escapes listed is N1012. The value of `\u{…}` MUST be a Unicode
  scalar value: U+D800..U+DFFF and values above U+10FFFF are N1012. The span of a bad escape is the `\` and
  the character after it, or the `\` alone when a line terminator or the end of the file follows it.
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
  Text("Use {} for a set")
}
```

N1013 at line 2, column 13. Write `Text("Use \{} for a set")`.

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
  1. After the opening `"""`, skip WhiteSpace. If the next character is not a LineTerminator, raise N1014
     with the span of the opening `"""`: an opening `"""` ends its line.
  2. Let lines be an empty list.
  3. Repeat:
     a. If the file ends, raise N1011 with the span of the opening `"""`.
     b. Let raw be the characters up to the next LineTerminator or the end of the file.
     c. If raw, after its leading U+0020 characters, starts with `"""`:
        i.   Let indent be the leading U+0020 characters of raw.
        ii.  The literal ends after this `"""`. The rest of the line is read as tokens.
        iii. Return BlockStringValue(lines, indent).
     d. If raw contains `"""`, raise N1014 with the span of the first `"""` in raw: write one of the three
        quotes as `\"`.
     e. If raw contains U+0009, raise N1012 with the span of the first tab: write `\t`.
     f. If raw ends with U+0020, raise N1014 with the span of the spaces at the end of raw: a line in a
        block string does not end with a space.
     g. Append raw to lines, and go on after the LineTerminator.

BlockStringValue(lines, indent):
  1. Let texts be an empty list.
  2. For each line in lines:
     a. If line is empty, append the empty text to texts.
     b. Otherwise, if line starts with indent, append line without indent to texts.
     c. Otherwise, raise N1014 with the span of the line, from its first character to its last: every
        line of a block string is indented at least as far as its closing `"""`.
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
- BlockStringRead says what each error is and where its span lies. When a block string holds more than one,
  the first is the one with the earliest detection point (4.6), not the one the algorithm raises first:
  an indentation error on one line comes before a tab on a later line.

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
  that rule allows; and at most 4,096 characters, counted as that rule counts them.
- With interpolations, the rule applies to each text segment on its own, as if the segment were a whole
  string: the first character of a segment is at its start, even after an interpolation. So a variation
  selector directly after an interpolation is refused, because no drawn character comes before it in the
  segment. The length is counted over the whole value, each interpolation counting as one character. The
  values of interpolations are checked when they are used.
- A literal that breaks the rule is N1006, a value check, with the span of the literal.

Counter-example: a variation selector directly after an interpolation.

```
screen Flag(country: string plain) {
  Text("{country}\u{fe0f}")
}
```

N1006 at line 2, column 8. Write `Text("{country}")`: a selector goes inside the value it follows.

Note: the 0.1 format's clean-text rule (section 2) refuses control characters, line feed included, in the
strings of a definition file. Chapter 11 says how version 1.0 carries a literal whose value holds one.

#### 4.11.7 Money and dates

There is no money token and no date token. A money value and a date value are written as calls of built-in
functions with literal arguments:

- `money(12.50, "EUR")`: an amount, as a decimal or integer literal, and an ISO 4217 currency code, as a
  string literal of three capital letters. `money(1200, "JPY")` writes the amount as an integer literal.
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
  number of digits other than 64. The span is the `@` and the run of letters, digits, `_` and `:` after it.

#### 4.11.10 Malformed numbers

A digit, or a `.` directly followed by a digit, starts a **number run**: the longest sequence of letters,
digits, `_` and `.` from there, except that the run ends before a `.` that is followed by another `.`. So
`1...20` is three tokens. A number run that is an IntegerLiteral, a DecimalLiteral or a DurationLiteral is
that token. Otherwise the first row that matches gives the error and its span:

| The run | Example | Error | Span |
|---|---|---|---|
| starts with `.` | `.5` | N1009 | the run |
| starts with `0` followed by a digit | `007` | N1009 | the run |
| holds `_` | `1_000` | N1009 | the run |
| holds a `.` that no digit follows, or two `.` | `1.`, `1.5.2`, `5.x` | N1009 | the run |
| any other run: digits, perhaps a point and digits, then a letter | `5d`, `1e5`, `500ms`, `1.5s` | N1010 | from the first letter to the end of the run |

So `1e5` gives N1010 at `e5`, and `0x1F` gives N1010 at `x1F`: there are no exponents and no hexadecimal
literals.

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

| Written | Error | Why | Fix |
|---|---|---|---|
| `;` | N1007 | A line end already ends a statement (P1). | Remove it. |
| `'` | N1007 | One quote mark for strings (P1). | Strings use double quotes. |
| `&` or `\|` alone | N1007 | There are no bit operations, so one of them is a typo. | Write `&&` or `\|\|`. |
| `#`, `` ` ``, `~`, `^`, or `\` outside a string | N1007 | None of them means anything. | Remove it. |
| `?.` | N1017 | It would clash with a conditional whose first branch is an implicit member: `c ?.a : .b`. | There is no optional chaining. Check for `null` first, for example `x != null ? x.y : fallback`. For a conditional, put a space after `?`. |
| `++` or `--` | N1017 | State changes only by `=` (8.11.3), so every change reads the same way. | Write `x = x + 1`. For two minus signs, write `a - -b`. |
| `+=`, `-=`, `*=`, `/=` or `%=` | N1017 | As for `++`. | Write `x = x + y`. |
| `===` or `!==` | N1017 | There is one equality (8.5.5). | Write `==` or `!=`. |
| `..`, not part of `...` | N1017 | A range has one token. | A range is written `1...20`. |

### 4.13 Lexical limits

| Limit | Ceiling | Error |
|---|---|---|
| bytes in a source file | 65,536 | N1002 |
| characters in a name | 48 | N1008 |
| brackets open at once | 64 | N1018 |
| value of an integer literal | 9,007,199,254,740,992 | N1021 |
| digits in a decimal literal | 18, at most 8 of them after the point | N1021 |
| seconds in a duration literal | 35,999,999 | N1021 |
| hexadecimal digits in `\u{…}` | 6 | N1012 |
| characters in a string literal's value | 4,096, as the text rule counts | N1006 |

These limits belong to the language version (P5). A later language version may raise one and never lowers
one (G5).

### 4.14 Lexical diagnostics

| Code | Name | Kind | Span | What is wrong, and the fix |
|---|---|---|---|---|
| N1001 | invalidEncoding | lexical | one byte: the first byte of the first ill-formed sequence | The file is not UTF-8. Save it as UTF-8. |
| N1002 | fileTooLarge | lexical | one byte: the byte at offset 65,536 | The file is over 65,536 bytes. Split it. |
| N1003 | forbiddenCharacter | lexical | the character; for a CR without LF, the CR | A control, bidi, separator or invisible character (4.2, 4.3), or a CR without LF. Remove it, or write it as an escape in a string. |
| N1004 | notNormalized | value check | the whole literal, quotes included; for a comment, from `//` to the end of its line, without the line terminator | Not in NFC (4.4). Run `namus fmt`. |
| N1005 | nonASCII | lexical | the character | A character outside ASCII, outside a string and a comment. Rename with `a`..`z`, `A`..`Z`, `0`..`9`; put text in a string. |
| N1006 | textRule | value check | the whole literal, quotes included | The value breaks the text rule (4.11.6). |
| N1007 | unknownCharacter | lexical | the character | No token starts with it (table in 4.12). |
| N1008 | nameTooLong | value check | the name | Over 48 characters. Shorten it. |
| N1009 | badNumber | lexical | the number run (4.11.10) | A leading zero, a point without digits on both sides, or `_` in a number. |
| N1010 | unknownUnit | lexical | from the first letter to the end of the number run (4.11.10) | Not `s`, `m` or `h` after a whole number. There are no exponents. |
| N1011 | unterminatedString | lexical | the opening `"` or `"""` | The string does not close before its line, or the file, ends. |
| N1012 | badEscape | lexical | the `\` and the character after it (4.11.4); the tab | An unknown escape, a bad `\u{…}`, or a raw tab (write `\t`). |
| N1013 | badInterpolation | lexical | the `{` | `{` does not start a path. Write `\{` for a brace. |
| N1014 | badBlockString | lexical | as BlockStringRead gives it (4.11.5) | The layout of a block string (4.11.5). |
| N1015 | reservedWord | syntax | the word | A reserved word where a name is expected. Choose another name. |
| N1016 | keywordAsName | syntax | the word | A hard keyword where a name is expected. Choose another name. |
| N1017 | unsupportedOperator | lexical | the sequence, as the table in 4.12 writes it | See the table in 4.12. |
| N1018 | nestingTooDeep | lexical | the 65th open bracket | More than 64 brackets open at once. |
| N1019 | underscoreInName | lexical | the first `_` that touches a letter, digit or `_` | Names are camel case: `unitPrice`. |
| N1020 | badHash | lexical | the `@` and the run of letters, digits, `_` and `:` after it | Not `@sha256:` and 64 lowercase hexadecimal digits. |
| N1021 | numberOutOfRange | value check | the literal | Beyond a ceiling of 4.13. |
| N1022 | unclosedBracket | lexical | the opening bracket | The bracket is still open at the end of the file. Close it. |
| N1023 | unmatchedBracket | lexical | the closing bracket | Nothing open matches it. Remove it, or open its block. |

## 5. Syntactic grammar

### 5.1 Overview

The syntactic grammar reads the tokens of chapter 4, without Ignored text, and builds a syntax tree. Its
terminals are tokens. `NEWLINE` tokens occur only where a production names them (4.7). The goal symbol is
`File`.

In this chapter a token **starts a line** when a NEWLINE token comes directly before it. A production written
with `[C]`, such as `Block[C]`, stands for one production per context, and `[C]` inside it means the same
context. `GenRegion[Members]` and `GenRegion[Function]` are two productions in the same way.

Four contexts change what a statement may be:

| Context | Where | What its statements do |
|---|---|---|
| `[View]` | the root view of a screen or a component, `toolbar`, `bottom`, `preview`, and every block inside them | describe what is drawn |
| `[Action]` | an `action`, an `on` handler, an alert `button`, and every block inside them | change state and run effects |
| `[Func]` | a `func` body and every block inside it | compute a value |
| `[Test]` | a `test` body | drive a screen and check it |

This chapter defines the whole syntax of version 1.0. A construct that parses may still be refused: by a
structure check (5.12), a value check (4.1) or a static rule (chapter 8), or because its meaning comes later
(chapter 10).

### 5.2 Files

```
File : Import* Declaration ( NEWLINE Declaration )* NEWLINE?
Import : `import` Identifier StringLiteral NEWLINE
```

- An import gives a module a name in this file: `import ui "acme/ui"`. The name is required, so no rule
  derives a name from a path. Chapter 10 says what the string names.
- The kind of a file follows from its name: `app.nms`, `package.nms`, or a name that ends in `.test.nms`. Any
  other file is a declaration file if it holds a `screen`, a component or a `prompt`, and a library file
  otherwise.
- The rules of this section are structure checks: the compiler applies them after parsing, and the formatter
  does not (2.3).

| File | Holds | Name rule |
|---|---|---|
| `app.nms` | exactly one `app` declaration, and no import | |
| `package.nms` | exactly one `package` declaration, and no import | |
| `X.test.nms` | imports, then one or more `test` declarations | X is a valid base name |
| declaration file | imports, then exactly one `screen`, `component` or `prompt` declaration; after a `screen` or a `component`, any number of `type` and `enum` declarations, its **own types** | the base name is the name of its `screen`, `component` or `prompt`: `Product.nms` holds `screen Product`, `summarise.nms` holds `prompt summarise` |
| library file | imports, then one or more `type`, `enum`, `func`, `model` and `endpoint` declarations, in any mix | the base name is a lower name: `shop.nms` |

- A file's base name is its name without `.nms`, or without `.test.nms` for a test file. It is a Name of 1 to
  48 characters (4.9). The base names `app` and `package` belong to the manifests.
- A file whose declarations do not fit its kind is N1045. So is an own type before its screen or component,
  and a `func`, `model` or `endpoint` in a declaration file: such a declaration goes in a library file.
- A declaration file whose base name is not the name of its `screen`, `component` or `prompt`, a library file
  whose base name is not a LowerName, a base name that is not a valid Name, and two files in one folder whose
  names differ only in letter case, are N1046. Of two names that differ only in case, the error is on the one
  that comes second in code point order.
- Two imports with the same path, or the same name, in one file are N1047.

Note: names that differ only in case are refused because common file systems store them as one file.

### 5.3 Declarations

```
Declaration : `public`? DeclarationBody
DeclarationBody :
  - ScreenDeclaration
  - ComponentDeclaration
  - ModelDeclaration
  - RecordDeclaration
  - EnumDeclaration
  - FunctionDeclaration
  - PromptDeclaration
  - EndpointDeclaration
  - AppDeclaration
  - PackageDeclaration
  - TestDeclaration
ScreenDeclaration : `screen` TypeName Parameters MemberBlock
ComponentDeclaration : `component` TypeName TypeParameters? Parameters MemberBlock
ModelDeclaration : `model` TypeName MemberBlock
RecordDeclaration : `type` TypeName TypeParameters? `{` LinesOf(Field)? `}`
Field : Identifier `:` TypeSpec
EnumDeclaration : `enum` TypeName TypeParameters? `{` LinesOf(EnumCase)? `}`
EnumCase : `case` Identifier ( `(` CommaList(Field) `)` )?
FunctionDeclaration : `func` Identifier TypeParameters? Parameters `->` TypeSpec FunctionBlock
FunctionBlock : `{` LinesOf(FunctionItem)? `}`
FunctionItem :
  - Clause
  - Example
  - Says
  - GenRegion[Function]
  - Statement[Func]
PromptDeclaration : `prompt` Identifier Parameters `->` TypeSpec MemberBlock
EndpointDeclaration : `endpoint` Identifier Parameters `->` TypeSpec PropertyBlock
AppDeclaration : `app` TypeName MemberBlock
PackageDeclaration : `package` StringLiteral MemberBlock
TestDeclaration : `test` StringLiteral Block[Test]
```

- Every declaration that is called or shown has a parameter list, even an empty one: `screen Home() { … }`.
- `public` makes a declaration visible outside its module (chapter 10). Without it, a declaration is private
  to its module.
- A component's level is not written. The checker computes it (8.8.3).
- An enumeration case with a payload names each payload field: `case failed(reason: ErrorKind)`.

Example: a library file.

```
type Stay {
  id: id plain
  guest: string sensitive
  nights: integer plain
  price: money plain
}

enum Delivery {
  case sending
  case sent
  case failed(reason: ErrorKind)
}

func discounted(price: money, off: decimal) -> money {
  return money(price.amount * (1 - off), price.currency)
}
```

### 5.4 Members

```
MemberBlock : `{` LinesOf(Member)? `}`
Member :
  - Property
  - StateMember
  - DerivedMember
  - SourceMember
  - EventMember
  - ActionMember
  - OnHandler
  - AlertMember
  - RegionMember
  - PreviewMember
  - Clause
  - Example
  - Says
  - PromptText
  - GenRegion[Members]
  - Entry
  - Statement[View]
Property : Identifier `:` PropertyValue
PropertyValue :
  - BindingReference
  - Expression
PropertyBlock : `{` LinesOf(Property)? `}`
StateMember : `persist`? `state` Identifier `:` TypeSpec `=` Expression
DerivedMember : `derived` Identifier `:` TypeSpec `=` Expression
SourceMember : `source` Identifier ( `:` TypeSpec )? `=` Expression
EventMember : `event` Identifier Parameters
ActionMember : `action` Identifier Parameters Block[Action]
OnHandler : `on` Identifier PayloadNames? Block[Action]
PayloadNames : `(` CommaList(Identifier) `)`
AlertMember : `alert` Identifier `{` LinesOf(AlertItem)? `}`
AlertItem :
  - Property
  - AlertButton
AlertButton : `button` StringLiteral ( `role` `.` Identifier )? Block[Action]?
RegionMember : Region Block[View]
Region : one of `toolbar` `bottom`
PreviewMember : `preview` StringLiteral Block[View]
Entry : EntryWord EntryName PropertyBlock
EntryWord : Identifier but not MemberKeyword
EntryName :
  - Identifier
  - StringLiteral
MemberKeyword : one of `action` `alert` `asks` `bottom` `derived` `event` `example` `gen` `instructions`
  `limits` `may` `must` `needs` `never` `on` `persist` `preview` `says` `source` `state` `toolbar` `uses`
```

- A state always has an initial value. There is no default (P2).
- `persist` keeps an app state from one run of the app to the next (8.8.1, 11.6 rule 9).
- A property's name, and the values it takes, come from its declaration's table of properties (chapters 8
  and 10): a screen's `title`, an alert's `title` and `message`, a manifest's `edition`. An unknown property
  name is an error (P2), never ignored.
- An entry is a named group of properties in a manifest, such as `backend shop { … }` or `tab home { … }`.
  Its word comes from the manifest's table of entry words, not from the grammar (G4).
- An `on` handler names an event and, optionally, names for the event's payload values, in order.
- The view statements among the members of a screen or a component are its **root view** (5.6): what it
  draws. The root view is written bare. `body { … }` around it is N1051 (5.12).

Which members each declaration takes is a structure check. A member a declaration does not take, or more of
one member than the last column allows, is N1048.

| Member | `screen` | `component` | `model` | `func` | `prompt` | `app` | `package` | At most |
|---|---|---|---|---|---|---|---|---|
| Property | yes | | | | | yes | yes | |
| `uses` | yes | yes | yes | yes | | | | one |
| `may` | yes | yes | yes | | | | | one |
| `must`, `never` | yes | yes | yes | yes | yes | | | |
| `needs` | | | | | | yes | yes | one |
| `example` | yes | yes | yes | yes | yes | | | |
| `event` | | yes | | | | | | |
| `source`, `derived`, `action` | yes | yes | yes | | | | | |
| `state` | yes | yes | yes | | | yes | | |
| `persist state` | | | | | | yes | | |
| `on`, `alert`, `preview` | yes | yes | | | | | | |
| `toolbar`, `bottom` | yes | | | | | | | one each |
| view statement | yes | yes | | | | | | |
| `says`, `gen` | yes | yes | yes | yes | | | | one each |
| `instructions`, `asks`, `limits` | | | | | yes | | | one each |
| Entry | | | | | | yes | yes | |
| statement | | | | yes | | | | |

- Members inside a `gen` region follow the same table, except that a `gen` region holds no `uses`, `may`,
  `must`, `never`, `example`, `says` or `gen`. Those stay outside the region, written by a person (N1048).
- `public` before `app`, `package` or `test` is N1048.

### 5.5 Parameters and types

```
Parameters : `(` CommaList(Parameter)? `)`
Parameter :
  - Identifier `:` TypeSpec ( `=` Expression )?
  - `slot` Identifier Parameters? `?`?
TypeParameters : `<` CommaList(TypeParameter) `>`
TypeParameter : TypeName ( `:` Identifier )?
TypeSpec : TypeExpression Refinement? Mark?
TypeExpression :
  - `binding` Type
  - FunctionType
  - Type
FunctionType : `(` CommaList(Type)? `)` `->` Type
Type : NamedType `?`?
NamedType : ( TypeIdentifier `.` )* TypeWord TypeArguments?
TypeWord :
  - TypeName
  - TypeIdentifier
TypeIdentifier : Identifier but not one of `binding` `max` `plain` `sensitive`
TypeArguments : `<` CommaList(Type) `>`
Refinement :
  - `in` SignedNumber `...` SignedNumber
  - `max` IntegerLiteral
SignedNumber : `-`? NumberLiteral
NumberLiteral :
  - IntegerLiteral
  - DecimalLiteral
Mark : one of `sensitive` `plain`
```

- A slot parameter takes a block of views from the caller (5.6). A slot with parameters, `slot row(item:
  Product)`, passes values to the caller's block. `?` makes a slot optional.
- A refinement bounds the values of a type: `integer in 1...20`, `string max 280`, `list<CartLine> max 200`.
- The mark comes last: `money? plain`, `string max 280 sensitive`.
- `binding`, `max`, `plain` and `sensitive` never name a type or a qualifier (TypeIdentifier), so two tokens
  decide each type: in `binding plain` and `binding max 280` the `binding` starts `binding` Type, and the
  next token is N1030.
- `binding T` is a parameter the component may write. The caller passes a binding reference, `$quantity`
  (5.9).
- A function type, such as `(integer) -> bool`, is the type of a parameter. Chapter 8 refuses it elsewhere.
- Type arguments occur only in a type, never in an expression (5.11, A4).
- A `>` that closes type arguments and is followed directly by `=` lexes as `>=` (4.12). In a type, a `>=`
  token is N1041: put a space between `>` and `=`.

Counter-example: `>` and `=` with no space between them.

```
screen Tags() {
  state tags: list<string>= []
}
```

N1041 at line 2, column 26. Write `state tags: list<string> plain = []`.

### 5.6 Views

```
Statement[View] :
  - ViewCall
  - SlotPlacement
  - IfStatement[View]
  - ForStatement[View]
  - MatchStatement[View]
ViewCall : Callee Arguments? CallBlock? Modifier*
Callee : ( Identifier `.` )* TypeName
CallBlock : `{` LinesOf(CallItem)? `}`
CallItem :
  - Statement[View]
  - SlotFill
  - OnHandler
SlotFill : `slot` Identifier PayloadNames? Block[View]
SlotPlacement : Identifier Arguments?
Modifier : NEWLINE? `.` Identifier Arguments
```

- A view call draws a component: an atom from the vocabulary, or a component declared in source. It has
  arguments, a block, or both. A call with neither is N1043: write `ProgressView()`.
- When a call has a block and no arguments, the canonical form leaves out the parentheses: `ScrollView { … }`
  (6.2).
- In a call's block, view statements fill the callee's `content` slot, in order. `slot name { … }` fills
  another slot. `on event { … }` handles an event the callee reports.
- Inside a component, a slot placement draws what the caller gave for that slot: `trailing`, or
  `row(item: product)` for a slot with parameters.
- **Rule: actions run from events.** A view draws; it runs nothing. A slot placement whose name is the name
  of an `action` of its declaration, such as `save()` in `Button("Save") { save() }`, is N1053, a structure
  check (5.12), with the span of the name. The place it stands in is checked as if it were not there,
  except that a place it leaves with no view is not reported as empty. No other rule applies to it, and it
  is not D19. The fix wraps the line in `on tap { … }`: a call's events are handled in its block.
- A built-in effect where a view goes, such as `navigate.back()`, is N1052 (A25).
- A modifier follows a view call, or another modifier of the same call, on the same line or on the next
  one. A line that starts with `.` anywhere else is N1038 in a `[View]` block or a member block, and N1031
  elsewhere (5.12).
- A component sets no colours, fonts, sizes or radii (1.7). The vocabulary has no modifier for them, so
  writing one is an unknown name (P2).

Example: a component with a root view, a condition and a modifier.

```
component PriceBlock(price: money plain, original: money? plain) {
  HStack(alignment: .firstTextBaseline, spacing: .small) {
    PriceText(price, emphasis: .prominent)
    if original != null {
      OriginalPriceText(original, caption: "Was")
    }
  }
  .a11y(combine: true)
}
```

Counter-example: a component named without arguments or a block.

```
component Loading() {
  VStack {
    ProgressView
  }
}
```

N1043 at line 3, column 5. Write `ProgressView()`.

Counter-example: a modifier after an `if`, not after a component call.

```
component Caption(text: string plain) {
  VStack {
    if text != "" {
      Text(text)
    }
    .padding(.small)
  }
}
```

N1038 at line 6, column 5. Write `.padding(.small)` after `Text(text)`, inside the `if`.

Counter-example: an action called where a view goes.

```
screen Notes() {
  state saved: bool plain = false

  action save() {
    saved = true
  }

  Button("Save") {
    save()
  }
}
```

N1053 at line 9, column 5. Write `Button("Save") { on tap { save() } }`.

Counter-example: an effect called where a view goes.

```
screen Detail() {
  Button("Back") {
    navigate.back()
  }
}
```

N1052 at line 3, column 5. Write `Button("Back") { on tap { navigate.back() } }`.

### 5.7 Actions

```
Block[C] : `{` LinesOf(Statement[C])? `}`
Statement[Action] :
  - LetStatement[Action]
  - IfStatement[Action]
  - ForStatement[Action]
  - MatchStatement[Action]
  - DoStatement
  - `return`
  - EffectCall
  - ExpressionStatement
LetStatement[Action] : `let` Identifier ( `:` TypeSpec )? `=` Value
Value :
  - EffectCall
  - Expression
EffectCall :
  - `try` `?`? `await`? PostfixExpression
  - `await` PostfixExpression
ExpressionStatement : Expression ( `=` Value )?
DoStatement : `do` Block[Action] `catch` Identifier? Block[Action] ( `finally` Block[Action] )?
```

- An expression statement without `=` is a call: its Expression is a PostfixExpression whose last
  PostfixOperation is Arguments. Any other Expression is N1044, with the span of the whole Expression,
  because a value on its own does nothing: in `count + 1` the span is `count + 1`. A record update ends in
  `.` `with` Arguments, which is another PostfixOperation, so `line.with(quantity: 2)` on its own is N1044 too.
- An expression statement with `=` assigns. Its left side is a name, or names joined by `.`, with no call
  and no index: `isAdding = true`, `app.cartCount = receipt.lineCount`. Any other left side is N1042, with
  the span of the whole left side.
- An effect call stands alone. It is a whole statement, the whole value of a `let`, or the whole right side
  of an assignment: name the result first (`let receipt = await shop.addToCart(…)`), then use it. A token
  after the effect call other than the end of the statement is N1039, and so is `try` or `await` inside an
  expression, as in `f(await g())`.
- `await` marks a call that finishes later (8.11.2). A `try` before `await` adds nothing: the compiler reads
  `try await E` as `await E`, and the formatter removes the `try` (6.2). `try?` is chapter 10's (D32).
- `catch` may name the error it catches: `catch error { … }`. The name is written exactly when the block
  reads it (8.4.5), so a block that does not read the error is `catch { … }`.
- `else`, `catch` and `finally` follow the closing `}` on the same line. At the start of a line they are N1032.
- `return` with no value ends the action.

Example:

```
action addToCart() {
  isAdding = true
  do {
    let receipt = await shop.addToCart(productID: productID, quantity: quantity)
    app.cartCount = receipt.lineCount
  } catch {
    alert.show(addFailed)
  } finally {
    isAdding = false
  }
}
```

Counter-example: `else` at the start of a line.

```
screen Counter() {
  state count: integer plain = 0

  action reset() {
    if count > 9 {
      count = 9
    }
    else {
      count = 0
    }
  }
}
```

N1032 at line 8, column 5. Write `} else {` on one line.

Counter-example: an effect call inside a larger expression.

```
screen Cart() {
  state total: money plain = money(0, "EUR")

  action refresh() {
    total = await shop.total() ?? total
  }
}
```

N1039 at line 5, column 13. Write `let fresh = await shop.total()` on one line and `total = fresh` on the
next.

### 5.8 Functions and control flow

```
Statement[Func] :
  - LetStatement[Func]
  - IfStatement[Func]
  - ForStatement[Func]
  - MatchStatement[Func]
  - `return` Expression
LetStatement[Func] : `let` Identifier ( `:` TypeSpec )? `=` Expression
IfStatement[C] : `if` Expression Block[C] ( `else` ElseBranch[C] )?
ElseBranch[C] :
  - IfStatement[C]
  - Block[C]
ForStatement[View] : `for` ForNames `in` Expression `key` Expression Block[View]
ForStatement[Action] : `for` ForNames `in` Expression Block[Action]
ForStatement[Func] : `for` ForNames `in` Expression Block[Func]
ForNames : Identifier ( `,` Identifier )?
MatchStatement[C] : `match` Expression `{` LinesOf(MatchArm[C]) `}`
MatchArm[C] : `case` CommaChain(Pattern) `=>` ArmBody[C]
Pattern :
  - `.` CaseName PatternNames?
  - `_`
CaseName : any Name token that starts with a lowercase letter, hard keywords and reserved words included
PatternNames : `(` CommaList(Identifier) `)`
ArmBody[C] :
  - `{` `}`
  - Statement[C] ( NEWLINE [lookahead ∉ {`case`, `}`}] Statement[C] )*
```

- A function has no assignment and no call statement: it is pure (P4). Its `return` takes a value.
- In a view, `for` needs `key`: an expression that tells rows apart, so a changed list keeps each row's
  state. In an action or a function, `key` is N1030.
- The optional second name of a `for` is the position, counted from 0: `for line, index in lines key line.id`.
- `match` chooses by the case of an enumeration value. Each arm starts with `case`. An arm's statements
  follow `=>`, on the same line or on the lines below, up to the next `case` or the closing `}`.
- An arm that does nothing is written `{}`. An arm with no statement is N1040.
- An arm's statements are never in braces: after `=>`, `{` is the start of `{}` and nothing else. A `{`
  after `=>` that is not followed by `}` is N1049: write the statements without the braces.
- `case .loaded(p)` names the payload values, in order. `case .a, .b` gives two cases one body, and then names
  no payload. `case _` matches every case no other arm names.

Example: a `match` in a view.

```
match product {
  case .loading => ProgressView()
  case .empty => EmptyState("Nothing here")
  case .failed => EmptyState("Couldn't load")
  case .loaded(p) =>
    ScrollView {
      Text(p.title, role: .title)
    }
}
```

Counter-example: an arm with no statement.

```
component Status(delivery: Delivery) {
  match delivery {
    case .sending =>
    case .sent => Text("Sent")
    case .failed(reason) => Text("Not sent")
  }
}
```

N1040 at line 4, column 5. Write `case .sending => {}`.

### 5.9 Expressions

```
Expression : ConditionalExpression
ConditionalExpression : CoalesceExpression ( `?` Expression `:` Expression )?
CoalesceExpression : OrExpression ( `??` CoalesceExpression )?
OrExpression : AndExpression ( `||` AndExpression )*
AndExpression : EqualityExpression ( `&&` EqualityExpression )*
EqualityExpression : RelationalExpression ( EqualityOperator RelationalExpression )?
EqualityOperator : one of `==` `!=`
RelationalExpression : AdditiveExpression ( RelationalOperator AdditiveExpression )?
RelationalOperator : one of `<` `<=` `>` `>=`
AdditiveExpression : MultiplicativeExpression ( AdditiveOperator MultiplicativeExpression )*
AdditiveOperator : one of `+` `-`
MultiplicativeExpression : UnaryExpression ( MultiplicativeOperator UnaryExpression )*
MultiplicativeOperator : one of `*` `/` `%`
UnaryExpression : PrefixOperator? PostfixExpression
PrefixOperator : one of `!` `-`
PostfixExpression : Primary PostfixOperation*
PostfixOperation :
  - `.` Identifier
  - `.` TypeName
  - `.` `with` Arguments
  - `[` Expression `]`
  - Arguments
Primary :
  - Literal
  - Identifier
  - TypeName
  - ImplicitMember
  - `(` Expression `)`
  - CollectionLiteral
Literal :
  - IntegerLiteral
  - DecimalLiteral
  - DurationLiteral
  - StringLiteral
  - BlockStringLiteral
  - `true`
  - `false`
  - `null`
ImplicitMember : `.` CaseName Arguments?
CollectionLiteral :
  - `[` `]`
  - `[` `:` `]`
  - `[` CommaList(Expression) `]`
  - `[` CommaList(MapEntry) `]`
MapEntry : Expression `:` Expression
Arguments : `(` CommaList(Argument)? `)`
Argument : ( Identifier `:` )? ArgumentValue
ArgumentValue :
  - Lambda
  - BindingReference
  - Expression
Lambda :
  - Identifier `=>` Expression
  - `(` Identifier ( `,` Identifier )+ `)` `=>` Expression
BindingReference : `$` Identifier ( `.` Identifier )*
```

Precedence, loosest first, and associativity:

| Level | Operators | Associativity |
|---|---|---|
| 1 | `? :` | right: `a ? b : c ? d : e` is `a ? b : (c ? d : e)` |
| 2 | `??` | right: `a ?? b ?? c` is `a ?? (b ?? c)` |
| 3 | `\|\|` | left |
| 4 | `&&` | left |
| 5 | `==` `!=` | none: `a == b == c` is N1033 |
| 6 | `<` `<=` `>` `>=` | none: `a < b < c` is N1033 |
| 7 | `+` `-` | left |
| 8 | `*` `/` `%` | left |
| 9 | prefix `!` `-` | one prefix only: `!!x` and `- -x` are N1034 |
| 10 | `.` `[ ]` `( )` after a primary | left |

- An expression contains no `{` outside a string token. That is what lets a block follow an expression
  (5.11, A1).
- An expression has no effect (P4). `try` and `await` occur only in an effect call (5.7).
- `[]` is an empty list and `[:]` an empty map. `["a": 1]` is a map; `[1, 2]` is a list.
- `p.with(price: x)` is a copy of the record `p` with the named fields replaced.
- A lambda is only an argument: `filter(items, x => x.price > limit)`, `any(items, x => x.isNew)`. Its body
  is an expression. A lambda may take two parameters, `(a, b) => a.price < b.price`, but no built-in
  function of this revision takes such a lambda (D36).
- A binding reference passes a state that the callee may write: `Stepper("Quantity", value: $quantity)`. It
  occurs only as an argument or as a property value.
- An implicit member, such as `.title` or `.failed(reason: .offline)`, is a case of the enumeration the
  context expects.
- A type name in an expression constructs a value, as in `Product(id: x, title: t)`, or names a screen to
  navigate to, as in `navigate.push(Product(productID: id))`. Chapter 8 resolves which.
- `money(…)` and `date(…)` are ordinary calls (4.11.7).
- In a member access, a `.` followed by a hard keyword is N1016, and by a reserved word other than `with`,
  N1015. After the `.` of an implicit member or a pattern, every lowercase name is a case name, keywords
  included, because the `.` already decides: `route: .private`. A source enumeration cannot declare such a
  case, since its case names are Identifiers (5.3); a built-in or vocabulary enumeration can, and its case is
  written in the same way.

Counter-example: a chained comparison.

```
func inRange(x: integer) -> bool {
  return 1 < x < 10
}
```

N1033 at line 2, column 16. Write `return 1 < x && x < 10`.

Counter-example: a one-parameter lambda in parentheses.

```
func cheap(items: list<Product>) -> list<Product> {
  return filter(items, (p) => p.price.amount < 100)
}
```

N1037 at line 2, column 24. Write `p => p.price.amount < 100`.

### 5.10 Clauses, prompts, generated code and tests

```
Clause :
  - `uses` CommaChain(UseName)
  - `may` CommaChain(QualifiedName)
  - `must` CommaChain(Phrase)
  - `never` CommaChain(Phrase)
  - `needs` CommaChain(QualifiedName)
  - `limits` CommaChain(Phrase)
UseName : ( Identifier `.` )* UseWord
UseWord :
  - TypeName
  - Identifier
QualifiedName : Identifier ( `.` Identifier )*
Example : `example` StringLiteral `{` LinesOf(ExampleItem)? `}`
ExampleItem :
  - `given` CommaChain(GivenArgument)
  - Expectation
GivenArgument : Identifier `:` ArgumentValue
Expectation : `expect` CommaChain(Phrase)
Phrase : Identifier PhraseOperand*
PhraseOperand :
  - CompareOperator
  - UnaryExpression
CompareOperator : one of `==` `!=` `<` `<=` `>` `>=`
Says : `says` TextLiteral
PromptText :
  - `instructions` TextLiteral
  - `asks` TextLiteral
TextLiteral :
  - StringLiteral
  - BlockStringLiteral
GenRegion[Members] : `gen` GenHash MemberBlock
GenRegion[Function] : `gen` GenHash FunctionBlock
Statement[Test] :
  - LetStatement[Func]
  - Expectation
  - Phrase
```

- A clause states a contract on its declaration, whoever wrote the body (chapter 10). `uses` lists what the
  body may draw or call. `may` lists the effects it may run; there is no wildcard. `must` and `never` state
  checks. `needs` lists the capabilities of a manifest. `limits` bounds a run-time prompt.
- A phrase is a check word followed by its operands: `contain Button`, `shows "Was"`, `length <= 280`. The
  grammar accepts any word and any operands. Chapter 10 lists the check words and the operands each takes
  (G4).
- An example gives inputs with `given` and checks with `expect`. Examples run (chapter 10).
- `says` is the prompt from which a tool drafts a body. The drafted body is the `gen` region, and its GenHash
  records what it was drafted from. `instructions` and `asks` are the text of a run-time prompt.
- In a test, a phrase is a step: `tap "Add to cart"`, `advance 5s`. Chapter 10 lists the steps.

Example: a drafted component. The hash is made up.

```
component PriceBlock(price: money plain, original: money? plain) {
  uses PriceText, OriginalPriceText, Badge
  never contain Button

  example "discounted" {
    given price: money(12.50, "EUR"), original: money(20.00, "EUR")
    expect shows "Was", shows Badge
  }

  says """
    What the buyer pays, large. If there is an original price, show it struck through with a short
    caption and a badge with the discount. A screen reader reads it as one item.
    """

  gen @sha256:9c1e9c1e9c1e9c1e9c1e9c1e9c1e9c1e9c1e9c1e9c1e9c1e9c1e9c1e9c1e9c1e {
    HStack(alignment: .firstTextBaseline, spacing: .small) {
      PriceText(price, emphasis: .prominent)
    }
    .a11y(combine: true)
  }
}
```

Example: a run-time prompt.

```
prompt summarise(lines: list<string> sensitive) -> string max 280 {
  example "two people" {
    given lines: ["We should meet Friday.", "Friday works. Where?"]
    expect length <= 280
  }

  instructions """
    You summarise a conversation for a person who is in it. Write two plain sentences.
    """

  asks """
    Summarise this conversation:

    {lines}
    """

  limits time 20s, tokens 200
}
```

Example: a test file, `Product.test.nms`.

```
test "adds one product to the cart" {
  render Product(productID: "p-1042")
  tap "Add to cart"
  expect shows "Added"
}
```

Example: an app manifest, `app.nms`. Its property and entry names come from the manifest's tables.

```
app Shop {
  edition: 1
  locales: ["en", "ar", "de", "ja"]
  sourceLocale: "en"
  theme: "plain"

  needs camera

  persist state lastTab: string plain = "home"
  state cartCount: integer plain = 0

  tab home {
    title: "Home"
    systemImage: "house"
    root: Home()
  }

  backend shop {
    baseURL: "https://api.example.com/v1/"
    route: .direct
  }
}
```

### 5.11 Lookahead and ambiguities

**The claim.** At the start of a declaration, a member or a statement, at most two tokens decide which
production applies. Inside an expression one token decides, except at the start of an argument, where `(`, a
name and `,` decide a lambda (three tokens). The parser never backtracks. Where a production starts with a
common part, such as an expression statement, the parser reads that part once and decides after it.

Note: an implementation can check the claim with a test generated from the grammar.

**The start of a member.** The table applies to the lines of a MemberBlock, and the first row that matches
applies. A line of a PropertyBlock, the block of an endpoint or an entry, is always a Property, so no row
applies there: `body {` in an endpoint is N1030 at the `{`, where a `:` was expected.

| First token | Second token | Member |
|---|---|---|
| `else`, `catch`, `finally` or `{` | | N1032 |
| `.` | | N1038 |
| a binary operator, `?` or `:` | | N1031 |
| `persist` | `state` | StateMember |
| the Identifier `body` | `{` | N1051 |
| a MemberKeyword | the token its production expects next: a name, a reserved word or a hard keyword after `state`, `derived`, `source`, `event`, `action`, `on`, `alert`, `uses`, `may`, `must`, `never`, `needs`, `limits`; a string after `preview` and `example`; a string or a block string after `says`, `instructions` and `asks`; `{` after `toolbar` and `bottom`; a GenHash after `gen` | that member; a reserved word or hard keyword in the name's place is then N1015 or N1016 |
| an Identifier | `:` | Property |
| an Identifier | `(`, `NEWLINE` or `}` | SlotPlacement |
| an Identifier | `.` | ViewCall with a qualified callee |
| an Identifier that is not a MemberKeyword | an Identifier or a StringLiteral | Entry |
| a TypeName | any | ViewCall |
| `if`, `for`, `match` | any | the view statement |
| anything else | | the code that 5.12 gives from its step 3 on (N1036, N1015, N1016 or N1030), at the first token that no row accepts, which is the second token when a row starts with the first |

**The start of a statement.** The first row that matches applies.

| Context | First token | Statement |
|---|---|---|
| any | `else`, `catch`, `finally` or `{` | N1032 |
| any | `.` | N1038 in `[View]`, N1031 elsewhere |
| any | a binary operator, `?` or `:` | N1031 |
| `[View]`, `[Action]`, `[Func]` | `if`, `for`, `match` | that statement |
| `[View]` | a TypeName, or an Identifier followed by `.` | ViewCall |
| `[View]` | `slot` or `on` followed by an Identifier | a SlotFill or an OnHandler in the block of a view call (an atom or a component); elsewhere N1030 at the `slot` or `on` |
| `[View]` | another Identifier | SlotPlacement |
| `[Action]` | `let`, `do`, `return`, `try`, `await` | that statement |
| `[Action]` | an Identifier, a TypeName, a literal, `(` or `[` | ExpressionStatement |
| `[Func]` | `let`, `return` | that statement |
| `[Func]` | `uses`, `may`, `must`, `never`, `needs`, `limits`, `example`, `says`, `gen` | the FunctionItem |
| `[Test]` | `let` | LetStatement |
| `[Test]` | `expect` followed by an Identifier | Expectation |
| `[Test]` | another Identifier | Phrase |
| any | anything else | the code that 5.12 gives from its step 3 on (N1036, N1015, N1016 or N1030), at the first token that no row accepts |

**Places that look ambiguous, and how the grammar settles each.**

| # | Looks ambiguous | Settled by |
|---|---|---|
| A1 | Is the `{` after `Name(…)` a block, or part of an expression? | Expressions contain no `{`. After a view call, `{` opens its block. In the head of `if`, `for` and `match`, the expression ends at the first `{`. |
| A2 | Does the condition in `if x == Foo(a: 1) {` swallow the block? | No: A1. |
| A3 | Is `.name` at the start of a line a modifier, an implicit member or a continued expression? | Only a modifier, after a view call. Inside `( )` and `[ ]` there are no line ends to start a line (4.7). Elsewhere it is N1031 or N1038. |
| A4 | Is `<` a type argument list or less-than? | Types occur only after `:` in a parameter, field, state, derived, source or `let`, after `->`, and inside type arguments. Expressions never contain a type, and calls take no type arguments. |
| A5 | Is `?` an optional type or a conditional? | After a type it makes the type optional; in an expression it starts a conditional; directly after `try` it belongs to `try`. The positions never overlap. |
| A6 | In an action, is `x…` an assignment or a call? | Read an Expression; then `=` makes it an assignment (N1042 if its left side is not a name path), otherwise it is a call (N1044, with the span of the whole Expression, if it is not). |
| A7 | Is `state` a member keyword, a property, a slot or an entry word? | Two tokens: the member-start table. |
| A8 | Does an argument start with a label, a lambda or a value? | Two tokens: an Identifier and `:` is a label; an Identifier and `=>` is a lambda; anything else is a value. |
| A9 | Is `(` in an argument a lambda or a parenthesised expression? | Three tokens: `(`, an Identifier and `,` start a lambda. `(x) => e` is N1037: write `x => e`. |
| A10 | Is `[` a list or a map? | After `[`: `]` is an empty list, `:` an empty map; otherwise read an expression, then `:` makes a map and `,` or `]` a list. |
| A11 | Is `1...20` a decimal? | No: a decimal point needs a digit after it, and `...` is one token (4.11.2, 4.12). |
| A12 | Where can `$` occur? | Only at the start of a binding reference. |
| A13 | Is `Name(` a component, a model, a record or a screen? | All are calls of a TypeName. Chapter 8 resolves the name; a record or a model takes no block. It is not a parse question. |
| A14 | Can an expression go on after `>` or `?` at the end of a line? | No: both end a statement (4.7). Break after an operator that cannot end one, such as `&&`, `\|\|` or `:`. |
| A15 | Where does an arm end? | At the `NEWLINE` before the next `case` or the closing `}`. |
| A16 | Is `else` on a new line part of the `if` above? | No, and it is N1032. `else`, `catch` and `finally` follow `}` on the same line. |
| A17 | Is `content.padding(…)` a slot with a modifier? | In a view, a name followed by `.` starts a qualified component call, whose last name is a TypeName. So in a view, a lowercase Identifier after a `.` and followed by any token but `.` is N1038, with the span of the `.` before it, detected at the token after it: `padding` in `content.padding(.small)`, and in `content.padding` at the end of a line. When that token is a NEWLINE and the next line starts with a token that step 1 of 5.12 looks at, step 1 comes first and gives its code at that token: N1038 for a `.`, N1032 for `{`, `else`, `catch` or `finally`, and N1031 for a binary operator, `?` or `:`. A hard keyword or a reserved word after the `.` is found at the word, before the token after it: N1016 or N1015 (5.12, step 4), as in `content.for(.small)`. A modifier follows only a component call. |
| A18 | Is a contextual keyword in an expression a keyword? | No. In an expression every word that is not a hard keyword or a reserved word is an Identifier. |
| A19 | Is `name(…)` at the start of a view statement a function call? | No: it is a slot placement. Functions are called only inside expressions. |
| A20 | Does `-` at the start of a line negate something? | No statement starts with `-`: N1031. |
| A21 | Where does a phrase operand end? | Where a PostfixExpression cannot go on. `tap Button "Add"` has two operands; `shows title .primary` has one, `title.primary`. |
| A22 | In a view, is `on` or `slot` a slot placement? | Followed by an Identifier, it starts a handler or a slot fill, which only the block of a view call (an atom or a component) takes. Followed by anything else, it is a slot placement. |
| A23 | Is `.private` a reserved word? | Not after the `.` of an implicit member or a pattern: there every lowercase name is a case name (5.9). Only a member access, `x.name`, refuses keywords and reserved words. |
| A24 | Is `{` after `=>` a block? | Only as the empty arm `{}`. Any other token after that `{` is N1049. |
| A25 | Is `navigate.back()` in a view an effect? | An effect runs only in an action (8.11.2). In A17's place, when the callee has exactly two names, its first name and the lowercase Identifier that A17 finds after its one `.`, and they are the two names of a built-in effect of 8.11.2, such as `navigate.back` or `share.show`, the code is N1052 and not N1038, with the span from the first name to the lowercase Identifier. A callee of three or more names stays N1038, as in `navigate.x.back()`, whose N1038 is at the `.` before `back`. It is detected where A17 detects N1038, and A17's rules for a NEWLINE and for a keyword after the `.` apply to it too. A capability's effect or an endpoint call in that place is N1038: the parser reads no vocabulary and no other file, so N1038's message says where such a call goes (5.12). |

### 5.12 Syntax diagnostics

Syntax errors are found by the parser; the formatter refuses a file that has one. Structure checks are
applied by the compiler after parsing; the formatter does not apply them.

When the parser cannot accept a token t, the code and its place are found in this order:

1. If t is a NEWLINE and a token u follows it, look at u. If u is `{`, `else`, `catch` or `finally`, it is
   N1032 at u. If u is `.`, it is N1038 at u in a `[View]` block or a member block, and N1031 at u
   elsewhere. If u is a binary operator, `?` or `:`, it is N1031 at u. Otherwise go on with t. If no token
   follows t, because the file ends or the lexer stopped there (4.6), go on with t too: an error found at t
   comes before a lexical error after it.
2. If a row of the start tables of 5.11, a rule of chapters 4 and 5, or a row of the table below other than
   N1030 and N1036 describes the situation, that code.
3. If t is on the same line as a complete member, statement, field, case, arm or declaration that ends just
   before it, and t can start another item of the same list, N1036 at t.
4. If t is a reserved word, N1015. If t is a hard keyword and the parser could accept an Identifier at t,
   N1016. A place that takes only certain contextual keywords, such as the start of a declaration, does not
   accept an Identifier. So `for Foo() {}` at the start of a file is N1030, and `tap for` in a test is
   N1016, since an operand of `tap` may be a name.
5. Otherwise, N1030 at t.

- The detection point (4.6) of each syntax code is the start of its span, except for the rules this chapter
  states in words: a code found by looking through a NEWLINE (step 1) is detected at the NEWLINE; N1037 at
  the `=>`; N1038 in A17 at the token after the lowercase name; N1039 at the token after the effect call,
  or at a `try` or `await` inside an expression; N1042 at the `=`; N1043 at the token after the callee;
  N1044 at the token after the Expression; N1049 at the token after the `{`; N1051 at the `{` after `body`;
  N1052 at the token after the effect's second name (A25).

Counter-example: the opening brace of a screen on the line after its head.

```
screen Brace()
{
  title: "Brace"
}
```

N1032 at line 2, column 1. Write `screen Brace() {` on one line.

Counter-example: an arm in braces.

```
component Status(delivery: Delivery plain) {
  match delivery {
    case .sent => { Text("Sent") }
    case _ => {}
  }
}
```

N1049 at line 3, column 19. Write `case .sent => Text("Sent")`.

Counter-example: a root view in a `body` block.

```
screen Home() {
  body {
    Text("Home")
  }
}
```

N1051 at line 2, column 3. The fix gives:

```
screen Home() {
  Text("Home")
}
```

| Code | Name | Kind | Span | What is wrong, and the fix |
|---|---|---|---|---|
| N1030 | unexpectedToken | syntax | the token, or the end of the file | The parser cannot accept this token here. The message names what it expected. |
| N1031 | lineStart | syntax | the token | A line starts with a binary operator, `?`, `:` or `.`. Put the operator at the end of the line before. |
| N1032 | keywordOnNewLine | syntax | the keyword or the `{` | `else`, `catch`, `finally` or `{` starts a line. Join it to the line before. |
| N1033 | chainedComparison | syntax | the second operator | Comparisons do not chain. Write `a < b && b < c`. |
| N1034 | doublePrefix | syntax | the second prefix | One prefix only. Write `x` for `!!x`. |
| N1035 | misplacedComment | syntax | the comment | A comment where it cannot be kept (6.8). Move it to its own line. |
| N1036 | missingLineBreak | syntax | the token that starts the second item | Two members, statements, fields or cases on one line. Put each on its own line. |
| N1037 | parenthesizedLambda | syntax | from `(` to `=>` | A lambda with one parameter has no parentheses: `x => e`. The fix removes them. |
| N1038 | strayModifier | syntax | the `.` | A modifier follows a component call. In A17's place the message also says that a call `x.e(…)` there may be an effect or an endpoint call, which runs from an event: write it in an `on` handler, such as `on tap { … }`. |
| N1039 | effectNotAlone | syntax | the `try` or `await` | An effect call stands alone, and `await` starts it. Name its result with `let`, then use it. |
| N1040 | emptyArm | syntax | the token after `=>` | An arm needs a statement. Write `{}` for an arm that does nothing. |
| N1041 | typeClose | syntax | the `>=` | In a type, write `> =` with a space. |
| N1042 | assignmentTarget | syntax | the left side | Only a name, or names joined by `.`, can be assigned. |
| N1043 | missingArguments | syntax | the callee, from its first name to its last | A component call needs arguments or a block: `ProgressView()`. |
| N1044 | valueStatement | syntax | the whole Expression | A statement that is a value and not a call does nothing. |
| N1045 | fileKind | structure | the first declaration that does not fit | The file's declarations do not fit its kind (5.2). |
| N1046 | fileName | structure | the first token of the file | The file's name does not fit its declaration, is not a valid Name, or differs from another file's name only in case (5.2). |
| N1047 | duplicateImport | structure | the second import | Two imports with the same path or name. Remove one. |
| N1048 | notAllowedHere | structure | the member's first token | The declaration does not take this member, takes fewer of it, or `public` stands where it cannot (5.3, 5.4). |
| N1049 | bracedArm | syntax | the `{` | An arm's statements are not in braces. Write them after `=>` without braces; `{}` alone is the arm that does nothing. The fix removes the braces. |
| N1051 | bodyBlock | syntax | the word `body` | A root view is written bare, without `body { }` (5.4). The fix deletes `body`, its `{` and its `}`, and moves the lines between them one level out. |
| N1052 | effectInView | syntax | the effect's two names, such as `navigate.back` | An effect runs in an action, from an event, not in a view. Write it in an `on` handler of the call: `Button("Back") { on tap { navigate.back() } }`. |
| N1053 | actionInView | structure | the slot placement's name | An action runs from an event, not in a view (5.6). The fix wraps the line in `on tap { … }`. |

N1015 and N1016 (4.14) are also syntax errors. N1050 belongs to the formatter (6.1).

## 6. Canonical format

The canonical format is the one layout of a Namus source file. `namus fmt` prints it. It has no options, and
it needs only the grammar: no vocabulary, no other file, no setting (2.3).

### 6.1 The four properties

In this chapter, x is a source file with no lexical or syntax error, and fmt(x) is its canonical form.
Parse(x) is the syntax tree of x together with its comments (6.8) and the blank lines that 6.6 keeps.

| # | Property | What holds |
|---|---|---|
| FP1 | Idempotent | fmt(fmt(x)) equals fmt(x), byte for byte. |
| FP2 | Meaning kept | The syntax tree of fmt(x), without comments, blank lines and positions, equals that of x after the changes listed in 6.2. If x compiles, fmt(x) compiles to the same IR, byte for byte, apart from any source positions the IR records. |
| FP3 | One printer | fmt(x) equals Print(Parse(x)). The output depends on Parse(x) only, never on any other spacing of x: two files with equal Parse results print the same bytes. |
| FP4 | Nothing lost | Every comment of x is in fmt(x) once, attached to the same item (6.8), with the same text apart from white space at its end and NFC (4.4). Every literal keeps its value apart from NFC, and every name keeps its spelling, except in what 6.2 removes. What 6.2 removes holds no comment: item 3 leaves an argument list that holds one, and a comment in what items 7 and 8 remove would stand inside an item, which is N1035 (6.8). |

- These rules define fmt(x) exactly. Two conforming formatters write the same bytes for every x.
- A file that is not in the canonical format is not an error to the compiler: the compiler accepts every
  layout the grammars accept.
- `namus fmt --check` reports N1050 for a file that differs from its canonical form, and writes nothing.
- The canonical format belongs to the language version, not to the edition (2.5). A later version may change
  it, for example to fix a formatter bug.

### 6.2 What the formatter changes

The formatter changes only these. Each one is a second spelling of one meaning (P1).

1. Spaces, indentation and line breaks (6.3 to 6.5), and blank lines (6.6).
2. Trailing commas: a broken bracket list has one after every element, and a list on one line has none
   (6.5).
3. An empty argument list before a call block is removed: `ScrollView() { … }` becomes `ScrollView { … }`.
   An argument list that holds a comment stays, and the comment makes it break (6.5, 6.8).
4. The order of members (6.7), of the items in a call's block, an alert and an example (6.6), of modifiers
   (6.6) and of imports (6.10).
5. How a literal is written: escapes, NFC and the unit of a duration (6.9).
6. The line terminators, which become LF (4.1).
7. A source's type is removed: `source x: loadable<T> = e` becomes `source x = e`. The type is the one its
   endpoint gives (8.8.6). The formatter knows no endpoint, so it removes a written type whether or not it is
   right; the compiler checks a type that is still written.
8. A `try` directly before `await` is removed: `try await E` becomes `await E` (8.11.2). `try?` stays.

The formatter never changes the order of declarations, statements, arguments, parameters, fields, cases,
arms, elements, buttons or entries, the digits of a number, the parentheses an author wrote, a name, or
whether a string is written as a string or as a block string.

### 6.3 Characters, lines and width

- The file is UTF-8, its lines end with LF, and its last line ends with exactly one LF.
- No line ends with a space or a tab. No line holds a tab, except inside the text of a comment.
- Each level of indentation is two spaces. A level is added by a block, by a broken list (6.5), by the
  continuation lines of a broken clause list, by the content of a block string (6.9), by the modifiers of a
  call (6.6), and by an arm body on its own lines (6.6).
- The width of a line is its number of Unicode scalar values, the unit of a column (3.6). Its limit is 100.
  A trailing comment does not count toward it.
- A line may be wider than 100 only when 6.5 gives it no place to break, as with a long string.

Note: a scalar is not the width a script takes on screen. A word in Devanagari or Tamil often has more
scalars than it shows letters, so such a line breaks earlier than it needs to. Counting scalars keeps every
formatter in step without a font.

### 6.4 Spaces within a line

Tokens on one line have one space between them, except:

| No space | Example |
|---|---|
| after `(` and `[`, and before `)`, `]` and `,` | `f(a, b)`, `[1, 2]` |
| before the `(` of Arguments, Parameters, PayloadNames, PatternNames and a case's fields, and before the `[` of an index | `Text("Hi")`, `screen Home()`, `case failed(reason: ErrorKind)`, `lines[0]` |
| before and after a `.` that accesses a member: a PostfixOperation, a qualified name or a modifier | `p.title`, `p.with(price: x)`, `shop.Product`, `.padding(.small)` |
| after a `.` that starts an implicit member, a pattern or a button's role; such a `.` has one space before it | `role: .title`, `case .a, .b`, `button "Cancel" role .cancel` |
| before `:`, except in a conditional | `title: "Home"`, `T: ordered`, `["a": 1]` |
| inside `<` and `>` and before `<` | `list<Product>`, `first<T: ordered>(items: list<T>)` |
| before the `?` of an optional type, and between `try` and `?` | `money?`, `try? await` |
| around `...` | `in 1...20`, `in -5...5` |
| after a prefix `!` or `-`, and after `$` | `!isEmpty`, `-x`, `$quantity` |
| inside `{}` and `[:]` | `case .idle => {}`, `[:]` |

- Binary operators, `=`, `=>`, `->`, and the `?` and `:` of a conditional have one space on each side.
- An inline block (6.6) has one space after `{` and one before `}`.
- A trailing comment follows its line after one space.

### 6.5 Breaking long lines

Lines break only at lists. The **breakable lists** are of two shapes:

- **Bracket lists:** Parameters, Arguments, the fields of an enumeration case, and collection literals.
- **Clause lists:** the CommaChain of `uses`, `may`, `must`, `never`, `needs`, `limits`, `given` and
  `expect`, and the patterns of a match arm.

An expression never breaks anywhere else: to shorten one, name a part with `let`.

A list **must break** if a comment is attached inside it (6.8), if it holds a block string, or if a list
inside it must break.

```
PrintItem(item, indent):
  1. Let flat be item printed on one line, with the spaces of 6.4.
  2. If no list of item must break, and indent + Width(flat) <= 100, return flat at indent.
  3. Let lists be the breakable lists of item that are not inside another breakable list of item.
  4. If lists is empty, return flat at indent.
  5. Let list be the first of lists, in the order of its first token.
  6. If list is a bracket list:
     a. The first line is the text of item up to and including the opening bracket of list.
     b. Each element of list follows on its own lines: PrintItem(element, indent + 2), then `,`.
     c. A line at indent starts with the closing bracket and holds the rest of item. If that line does not
        fit, or holds a list that must break, it is printed by these same steps.
     d. Return these lines.
  7. Otherwise list is a clause list:
     a. The first line is the text of item up to the end of the first element, then `,`. This line may be
        wider than 100: the first element never moves to a line of its own.
     b. Each later element follows on its own lines: PrintItem(element, indent + 2), then `,`, except after
        the last element.
     c. In the head of a match arm, `=>` stays on the last element's line.
     d. Return these lines.
```

- PrintItem is applied to each item's first line: for an item with a block, the text up to and including
  its `{`. The items of the block are printed by their own calls. The line that holds the `}` and what
  follows it, such as `} else if x {`, is printed as an item of its own.
- The head of a match arm, from `case` to `=>`, is printed as an item of its own when its body does not
  stay on its line (6.6).

Example:

```
func discounted(price: money, off: decimal, floor: money, label: string max 40) -> money {
```

is 90 columns and stays as it is. With a longer parameter list, it becomes:

```
func discounted(
  price: money,
  off: decimal,
  floor: money,
  label: string max 40,
  rounding: Rounding,
) -> money {
```

### 6.6 Blocks, arms, modifiers and blank lines

**Blocks.**

- A block's `{` ends the line of its header. Its items follow on their own lines at one more level. Its `}`
  starts a line at the header's indent.
- An empty block is `{}` on the header's line, also when `else`, `catch` or `finally` follows it:
  `if isEmpty {} else {`, and `} catch {}` for an empty `catch` block.
- `else`, `catch` and `finally` follow `}` on the same line: `} else {`, `} catch {`, `} finally {`.
- An **inline block** is printed on its header's line: `on tap { open(contact) }`. It is used only for the
  block of an `on` handler or an alert `button`, and only when the block holds one statement with no block,
  no modifier, no comment and no broken list, and the line fits in 100.
- An **inline call block** is printed on its call's line: `Button("Add") { on tap { add() } }`. It is used
  only when the call's block holds one item, an `on` handler printed with an inline block, no comment stands
  in the call's block, and the call's line, with its arguments and block, fits in 100. Otherwise the block is
  printed as above. The call's modifiers then follow one level deeper, by the rule for modifiers below.
- In a call's block, view statements come first, then slot fills, then `on` handlers. Each kind keeps its
  order.
- In an alert, properties come before buttons. In an example, `given` lines come before `expect` lines.
  Each kind keeps its order.

**Arms.** An arm whose body is one statement with no block, no modifier, no comment and no broken list is
printed on one line, `case .loading => ProgressView()`, if the line fits in 100. Otherwise its statements
follow on their own lines at one more level. An arm that does nothing is `case .idle => {}`.

**Modifiers.**

- Each modifier is on its own line.
- Modifiers are printed in the order a runtime applies them (11.6, rule 7), the first applied first:
  `padding`, `frame`, `surface`, `legibilityScrim`, `skeleton`, `concealed`, `disabled`,
  `privacySensitive`, `a11y`. Then come `fallback` and `id`, which are not applied around the view, and
  then any other name, in code point order. Two with the same name keep their order.
- So the text reads from the view outwards: `.padding(.medium)` above `.surface(.card)` means the card
  holds the padding. Modifiers are keyed, not ordered (8.9.3): the order a source writes them in has no
  effect, so the formatter prints the one that shows what a runtime does.
- If the last line of the call starts with its closing `}` or `)`, its modifiers are at the call's indent.
  Otherwise they are one level deeper.

```
VStack {
  Text(product.title, role: .title)
    .a11y(isHeader: true)
}
.padding(.medium)
.surface(.card)
```

**Blank lines.** No line is blank except where these rules put one, and no two blank lines are adjacent.

- The file: after the header comments (6.8), after the last import, and between two declarations, exactly
  one blank line. None at the start or the end of the file.
- A member block: none after `{` or before `}`. Exactly one between members of different groups (6.7).
  Between members of the same group, one if either member spans more than one line or if the source had a
  blank line before the second; otherwise none.
- Any other list of lines (statements, call-block items, arms, fields, cases, alert items, example items,
  modifiers, the properties of an entry, the properties of an endpoint): none after `{` or before `}`;
  between two items, one if the source had a blank line before the second; otherwise none.
- A broken bracket list or clause list holds no blank line, even where the source had one. This rule wins
  over 6.8: comments inside such a list print with no blank line before or between them.
- An item **spans more than one line** if its printed form, without its leading comments, has a line break.
- "The source had a blank line before an item" means a blank line came before the item's first leading
  comment, or before the item if it has none. That blank line moves with the item when 6.7 reorders.

### 6.7 Member order

Members are printed in this order of groups, and within a group in the order of the kinds listed. Members of
the same kind keep their order. The order of members carries no meaning, so a fixed order removes noise from
diffs; the order of statements is behaviour, so it never changes.

| Group | Kinds, in order |
|---|---|
| 1 | properties |
| 2 | `uses`, `may`, `must`, `never`, `needs` |
| 3 | `example` |
| 4 | `event` |
| 5 | `source`, `state` and `persist state`, `derived` |
| 6 | `on`, `action`, `alert` |
| 7 | entries |
| 8 | the root view, `toolbar`, `bottom` |
| 9 | `preview` |
| 10 | `instructions`, `asks`, `limits` |
| 11 | `says`, `gen` |

- In a function's block, its statements form one group between group 3 and group 11, in their order.
- The members of a `gen` region are ordered by the same table.

### 6.8 Comments

A comment is **own-line** if only white space comes before it on its line, and **trailing** otherwise.

An **item** is one of these, and nothing else: an import; a declaration; a member; a statement; a modifier;
a field; an enumeration case; a match arm; a slot fill or `on` handler in a call's block; a property or
button of an alert; a `given` or `expect` line of an example; a property of an entry or an endpoint; an
element of a bracket list (a parameter, an argument, a case field, an element or entry of a collection
literal); an element of a clause list.

A **list** is the items directly inside one of these, which run from the first token named to the last:

| List | From | To |
|---|---|---|
| the file | its start | its end |
| a block or a member block | its `{` | its `}` |
| a bracket list | its opening bracket | its closing bracket |
| a clause list | its keyword | its last element |
| the statements of a match arm | its `=>` | the next `case` or the match's `}` |
| the modifiers of a view call | the last token of the call's arguments or block | the last token of its last modifier |

A comment is in a list when it lies between the list's first and last token. Its list is the innermost list
it is in. A comment that lies inside an item of its list, and in no list within that item, stands inside an
expression, a type or a header: no rule places it, and it is N1035. So does a comment after a binary
operator, after `.` or inside `<` and `>`.

Every other comment attaches to one item, by the first rule that applies:

1. **Header.** Own-line comments before the first import or declaration, up to the last blank line before
   that first item, are the file's header. They print first, followed by one blank line. If no blank line
   comes between those comments and the first item, there is no header, and the comments lead the first
   item (rule 2).
2. **Leading.** An own-line comment attaches to the next item that starts after it in its list. Leading
   comments print on their own lines, directly above the item, at its indent. A blank line between two of
   them is kept as one, except in a broken list (6.6); a blank line between the last of them and the item is
   removed. A leading comment moves with its item when 6.6 or 6.7 reorders: a comment above a modifier stays
   above that modifier after reordering.
3. **Dangling.** An own-line comment with no next item in its list prints after the last item, at the
   indent of the list's items, with one blank line before it if the source had one, except in a broken list
   (6.6). In a bracket list it makes the list break.
4. **After an opening.** A trailing comment after `{`, after the `=>` of a match arm, or after the opening
   bracket of a bracket list attaches as a leading comment of the first item that follows, or as a dangling
   comment if none follows. The `=>` of a lambda is not an opening: a comment after it stands inside an
   expression.
5. **After a call.** A trailing comment after the last token of a view call's arguments or block, when
   modifiers follow it, attaches to that view call. It prints at the end of the line that holds that token,
   so it stays there when the modifiers below it are reordered.
6. **Trailing.** A trailing comment after any other token attaches to the innermost item that ends at that
   token, or at the `,` after it. It prints at the end of that item's last line.

N1035 is a syntax error (2.3) that is found after parsing: a file has N1035 only when it has no other
lexical or syntax error. Its span, and its detection point, is the comment.

Example: comments with a blank line before the first declaration form the header.

```
// Shop screens.

// The home screen.
screen Home() {
  Text("Home")
}
```

`// Shop screens.` is the header; `// The home screen.` leads the declaration. Without the blank line, both
comments lead the declaration and the file has no header:

```
// Shop screens.
// The home screen.
screen Home() {
  Text("Home")
}
```

Doc comments:

- A doc comment is one or more `///` lines directly above a declaration, a member, a field, an enumeration
  case or a parameter, with no blank line and no other comment between them and that item.
- A `///` comment anywhere else is N1035.

Counter-example: a comment the formatter cannot place.

```
func total(price: money, count: integer) -> money {
  return money(price.amount * // per item
    count, price.currency)
}
```

N1035 at line 2, column 31. Put the comment on its own line above the statement.

### 6.9 Literals

**Strings.** The value of each text segment is first put in NFC (4.4). Then each character is written as
itself, except:

| Character | Written as |
|---|---|
| `"`, `\` and `{` | `\"`, `\\` and `\{` |
| U+000A and U+0009 | `\n` and `\t` |
| a character that may not stand as itself in a string (4.2, 4.3), including U+000D | `\u{` its code point in lowercase hex without leading zeros `}`: `\u{200e}`, `\u{d}` |
| a default-ignorable code point that 4.3 allows raw, written as an escape in the source | the escape, in the same lowercase form: `\u{200d}`, `\u{fe0f}` |

An interpolation is written as `{` its names and indexes `}`, with no spaces. So `"caf\u{e9}"` becomes
`"café"`. A joiner or variation selector keeps the form the author gave it: written raw, as inside an Indic
word, it stays raw; written as an escape, it stays an escape, so formatting never turns a visible escape
into an invisible character. Parse(x) (6.1) records which form each one had.

**Block strings.**

- A block string stays a block string. Its opening `"""` ends its line.
- The lines of the value are its parts between U+000A characters: the value `a` + U+000A + `b` has the
  lines `a` and `b`, and a value that ends with U+000A has an empty last line. The empty value has no line.
- Each line of the value is printed on its own line at one level deeper than the line on which `"""`
  opens. An empty line of the value is an empty line. The closing `"""` is on its own line at the same
  indent as the content.
- Characters are written as in a string, except that U+000A ends a line, and:
  - a `"` is written `\"` when the two characters printed before it on its line are both an unescaped `"`;
  - a space that ends a line of the value is written `\u{20}`.

**Numbers.** Integers and decimals are printed as written: `499.00` keeps both zeros.

**Durations.** A duration of zero is printed `0s`. Any other duration is printed in the largest of `h`, `m`
and `s` that divides its value in seconds: `120s` becomes `2m`, `90s` stays `90s`, `3600s` becomes `1h`. A
duration over the limit of 4.11.3 is printed as written.

**Comments.** A comment's text is put in NFC, and white space at its end is removed.

### 6.10 Imports

Imports are sorted by path, in code point order, then by name. They have no blank line between them, and
their leading comments move with them.

### 6.11 A worked example

This example shows layout only. It imports modules and reads a source without `match`, so chapters 8
and 10 would refuse it; the formatter does not check names or types (2.3).

Example: a file as written.

```
// Product page.

import shop "acme/shop"
import format "acme/format"
screen Product(productID: id plain) {
  ScrollView() {
    Text(product.title,role:.title).padding(.small)
    Text(format.price(product.price), role: .headline)
    Text("Free delivery on all orders this week. Order within the hour for delivery tomorrow.", role: .caption) // promise
  }
  state quantity: integer in 1...20 plain = 1
  title: "Product"
  source product: loadable<Product> = shop.product(id: productID)
  action addToCart() {
    isAdding = true
    do {
      let receipt = try await shop.addToCart(productID: productID, quantity: quantity)
      app.cartCount = receipt.lineCount
    } catch {
      alert.show(addFailed)
    } finally { isAdding = false }
  }
  state isAdding: bool plain = false
  alert addFailed { title: "Couldn't add to cart"
    button "OK" }
}
```

Example: the same file after `namus fmt`.

```
// Product page.

import format "acme/format"
import shop "acme/shop"

screen Product(productID: id plain) {
  title: "Product"

  source product = shop.product(id: productID)
  state quantity: integer in 1...20 plain = 1
  state isAdding: bool plain = false

  action addToCart() {
    isAdding = true
    do {
      let receipt = await shop.addToCart(productID: productID, quantity: quantity)
      app.cartCount = receipt.lineCount
    } catch {
      alert.show(addFailed)
    } finally {
      isAdding = false
    }
  }

  alert addFailed {
    title: "Couldn't add to cart"
    button "OK"
  }

  ScrollView {
    Text(product.title, role: .title)
      .padding(.small)
    Text(format.price(product.price), role: .headline)
    Text(
      "Free delivery on all orders this week. Order within the hour for delivery tomorrow.",
      role: .caption,
    ) // promise
  }
}
```

What changed: the imports are sorted and a blank line follows them; the members are in group order (6.7);
the source lost its type; `try` before `await` is gone; `ScrollView()` lost its empty `()`; the modifier is
on its own line; the long call broke at its argument list and kept its trailing comment; the `finally` block
and the alert are on lines of their own.

### 6.12 Format diagnostics

| Code | Name | Kind | Span | What is wrong, and the fix |
|---|---|---|---|---|
| N1050 | notFormatted | format | the first line where the file and its canonical form differ | The file is not in the canonical format. Run `namus fmt`. Only `namus fmt --check` reports it. |

N1035 (5.12) is defined by 6.8. It is a syntax error, so both the compiler and the formatter report it: the
formatter could not print the file without losing the comment.

## 7. Diagnostics

A **diagnostic** is one problem that a compiler, a formatter or a runtime reports. This chapter defines its
fields, its order, its text form and its JSON form, and how codes are numbered. The rule behind each code is
defined where 7.8 says.

### 7.1 The diagnostic object

| Field | Type | Present | Meaning |
|---|---|---|---|
| `code` | string | always | `N` and four digits, such as `N1036` (7.7) |
| `name` | string | always | the code's name in lower camel case, such as `missingLineBreak`; a code's name never changes |
| `severity` | `error` or `warning` | always | 7.3 |
| `file` | string | always | the file's path from the project's folder, folders joined by `/`, such as `screens/Product.nms` |
| `span` | Span | in a source file | the primary location (7.2) |
| `pointer` | string | in a JSON file | an RFC 6901 JSON Pointer to the value (7.2) |
| `offset` | integer | in an IR formula that does not parse | the place in the formula's text, in Unicode scalars from 0, as 0.1 §14 defines |
| `rule` | string | always | the section that defines the rule: of this document, such as `8.10.3`, or of the 0.1 format, such as `0.1 §8` |
| `found` | string | when the problem is one word or token | the word or token as written, cut to its first 64 Unicode scalars |
| `candidates` | list of strings | for a name nothing declares, when its place has names of that kind (8.4.3) | those names, nearest first (7.5) |
| `related` | list of Related | when another place explains the problem | secondary locations, at most 8, in the order of 7.4 |
| `fix` | Fix | when a fix is certain | an edit that removes the problem (7.6) |
| `message` | string | always | what is wrong and how to fix it, in plain English |

- A diagnostic has at most one of `span` and `pointer`. In a source file (`.nms`) it has a span. In a JSON
  file, such as an IR file, a theme, the settings file or the String Catalog, it has a pointer. A diagnostic
  about a whole file that is missing or is never read, such as N0201 and N0202, has neither.
- A **Related** is an object with `file`, exactly one of `span` and `pointer`, and `note`: a short English
  phrase, such as `first declared here`.
- The fields `code`, `name`, `severity`, `file`, `pointer`, `message`, `candidates` and `offset` have the
  meaning 0.1 §14 gives them. A diagnostic of version 1.0 is a 0.1 diagnostic with more fields.

### 7.2 Locations

A **Span** is an object with four integers, counted as 3.6 defines:

| Key | Meaning |
|---|---|
| `start` | the byte offset of the first byte, from 0 |
| `end` | the byte offset just after the last byte; `end` is not included |
| `line` | the line of `start`, from 1 |
| `column` | the column of `start`, in Unicode scalar values, from 1 |

- An empty span, with `start` equal to `end`, points between two characters. The end of a file is the empty
  span at the file's length.
- A **pointer** is an RFC 6901 JSON Pointer into the file read as JSON. The empty pointer `""` is the whole
  file.
- A tool that shows a location in other units, such as UTF-16 code units or user-perceived characters,
  converts at its own edge. A diagnostic carries only the units of this section.

### 7.3 Severity

- An **error** refuses the project. A compiler that reports one writes no IR. A runtime that reports one
  loads nothing from the bundle.
- A **warning** says that something is likely wrong. The project is still accepted, and the IR is the same
  as without the warning, except that a debug build writes the format string (the text of the source
  locale) as each missing translation (8.7.3), so the bundle still passes a runtime's check.
- Each code has one severity, stated where the code is defined. Three codes differ by build: N0601, as in
  0.1 §14, N0702 and N1110 are errors when the compiler builds for release and warnings otherwise. A
  release build of a runtime checks as release, whatever it is asked; a debug build checks as its host asks
  (0.1 §14). So a text not yet translated (N0702), a name not yet read (N1110) and a screen nothing reaches
  (N0601) all let a debug build run: the debug build fills the translation, no name reaches the IR, and a
  runtime that checks as debug warns of the screen as the compiler did. A release build refuses each of them.
- No option, setting or annotation changes a severity or hides a diagnostic.

### 7.4 Order

- **The first error** of a file is chosen as 2.3 says. Conformance vectors compare it.
- **A list of diagnostics** is ordered by these keys, the first key first:
  1. `file`, in code point order of the path;
  2. the location: spans by `start`; pointers in document order: compare the reference tokens from the left,
     array indexes as numbers and member names in code point order, and a pointer that is a prefix of
     another comes first;
  3. the code's number;
  4. `message`, in code point order.
- The same order applies to the `related` list of one diagnostic.

Note: in document order `/children/2` comes before `/children/10`, which a plain string sort gets wrong.

### 7.5 Candidates

For a name that nothing declares at its place, `candidates` holds the names that 8.4.3 lists for that place,
each once, nearest first:

1. by the fewest single-character insertions, deletions and substitutions that turn the name written into
   the candidate, with ASCII letter case ignored;
2. then in code point order.

It holds at most 8 names. It is left out when the place has no names of that kind.

**The message.** Let X be the first candidate, and n the number of Unicode scalars in the name written. When X
is at most max(1, ⌊n / 3⌋) edits away, the message ends with `Did you mean X?`. Otherwise it ends with
`The nearest name is X.` A conforming compiler MUST give the same candidates in the same order, and the same
one of these two endings.

### 7.6 Fixes

A **Fix** is an object with `edits`, a list of objects `{span, text}` in one file, ordered by `start` and not
overlapping. Applying a fix replaces the bytes of each span with its text.

- A fix MUST NOT change a byte outside its spans.
- A compiler SHOULD give a fix only when applying it removes the diagnostic and adds no lexical or syntax
  error.
- For a name nothing declares, a compiler gives a fix only when the message ends with `Did you mean X?`, and
  the fix writes X over the name. If the counter-example of 8.4.3 had `cout` in place of `cuont`, the
  message would end with `Did you mean count?`, and the fix would be
  `{"edits": [{"span": {"start": 82, "end": 86, "line": 5, "column": 13}, "text": "count"}]}`.
- A runtime gives no fixes.
- Conformance vectors do not compare fixes.

### 7.7 Numbering

A code is `N`, two digits for its group and two digits for its place in the group, from `01`.

| Group | Area | Defined in | Reported by |
|---|---|---|---|
| N01 | reading a JSON file | 0.1 §14 | a runtime; a compiler, in a resource file with a pointer, and in a source file with a span for the codes that chapter 8 names (8.12) |
| N02 | the project and its lock | 0.1 §12 and §14 | a compiler and a runtime |
| N03 | references | 0.1 §14 | a compiler and a runtime |
| N04 | types and properties | 0.1 §14 | a compiler and a runtime |
| N05 | capabilities and privacy | 0.1 §14 | a compiler and a runtime |
| N06 | navigation and structure | 0.1 §14 | a compiler and a runtime |
| N07 | words | 0.1 §14 | a compiler and a runtime |
| N08 | content | 0.1 §14 | a runtime |
| N09 | contracts and marks | chapter 8 | a compiler |
| N10 | source text: lexical, syntax, structure and format | chapters 4, 5 and 6 | a compiler; a formatter |
| N11 | names, declarations and modules | chapter 8 | a compiler |
| N12 | types, text and control flow | chapter 8 | a compiler |
| N13 | tests | a later revision | a compiler |
| N19 | constructs whose meaning comes later | chapter 10 | a compiler |

- **A number never moves.** A code keeps its number for as long as the language exists. A new code takes the
  next free number of its group. A withdrawn code is retired: its number is never given to another rule
  (2.5).
- **The 0.1 codes keep their numbers.** Groups N01 to N08 are exactly those of 0.1 §14.
- **One rule, one code.** A rule that a compiler checks on source and a runtime checks on the IR has one
  code. The compiler reports it with a span, and the runtime with a pointer (8.12, 11.4).
- Group numbers not in the table are unassigned. A later language version MAY assign one; once assigned, a
  group keeps its area. N13 has no code in this revision.
- **A full group.** A group holds at most 99 codes. When a group has used them all, the new codes of its area
  go to an unassigned group, which the language version that needs it assigns to that area.

### 7.8 Where each code is defined

| Codes | Defined in |
|---|---|
| N0101 to N0801 | 0.1 §14, with the IR rules of chapter 11 |
| N0901 to N0902 | 8.13 |
| N1001 to N1023 | 4.14 |
| N1030 to N1049, N1051 to N1053 | 5.12 |
| N1050 | 6.12 |
| N1101 to N1110 | 8.13 |
| N1201 to N1208 | 8.13 |
| N1901 | 10.1 |

Each table gives the code, its name, its kind, its span and its fix. This chapter does not repeat them.

### 7.9 Text output

A diagnostic in a source file is one line:

```
screens/Product.nms:12:5: error N1036 missingLineBreak: Two members on one line. Put each on its own line.
```

The parts are the file, the line and the column of the span, the severity, the code, the name and the message.
A diagnostic in a JSON file uses the 0.1 form, with the pointer after `#`:

```
screens/product.namus.json#/body/slots/loaded: error N0404 textNeedsWords: Text takes words: ...
```

Each related location follows on its own line, indented two spaces: `  screens/Product.nms:4:3: note: first
declared here`. The text form shows no fix.

### 7.10 JSON output

A run's diagnostics are one JSON object with one key, `diagnostics`: a list in the order of 7.4. Each item is
the object of 7.1. A field that is not present is left out; an empty list is left out.

Example: the first error of the counter-example in 8.4.3. `cuont` is two edits from `count`, more than
max(1, ⌊5 / 3⌋), so the message names the nearest name and there is no fix (7.5).

```json
{
  "diagnostics": [
    {
      "code": "N0407",
      "name": "unknownName",
      "severity": "error",
      "file": "Counter.nms",
      "span": { "start": 82, "end": 87, "line": 5, "column": 13 },
      "rule": "8.4.2",
      "found": "cuont",
      "candidates": ["count", "env", "app", "settings"],
      "message": "Nothing is named 'cuont' here. The nearest name is count."
    }
  ]
}
```

### 7.11 Diagnostics and logs

`message`, `found`, `candidates`, `related` notes and fix texts may quote a source file. They are for the
author's own tools. A log, a crash report or anything else that leaves the device carries only `code`,
`file`, and `span` or `pointer` (0.1 §15).

## 8. Static semantics of the M1 subset

This chapter says when a project that parses is valid, for the M1 subset. 8.1 gives the steps of a check and
8.2 the subset. 8.3 to 8.11 give the rules a compiler applies to source, each as a named rule with a
counter-example. 8.12 says how the rules of the IR apply to source. 8.13 lists the codes this chapter
defines.

In chapters 8 to 10, a **string literal** is a StringLiteral or a BlockStringLiteral. Its value is a list of
text segments and interpolations (4.11.4); for a block string literal, the list that BlockStringValue gives
(4.11.5). So a block string literal goes wherever a string literal goes, and one that holds two lines holds
U+000A, which D40 refuses.

### 8.1 How a project is checked

A compiler checks a project in five steps.

1. **Parse.** Read and parse every source file (chapters 4 and 5), and apply the structure checks (5.12).
2. **Resolve.** Bind every name to what it names (8.4).
3. **Check.** Apply the rules of 8.3 to 8.11.
4. **Lower.** Lower the project to the IR (chapter 9).
5. **Check the IR.** Apply the rules of the 0.1 format to the lowered bundle (8.12).

**Which errors count.** Lowering is defined only for a project that passes steps 1 to 3. So the errors that
count for the first-error rule of 2.3 are those of steps 1 to 3 when any file has one, and those of step 5
otherwise. The first diagnostic of a refused project is the first error of the first file, in the order of
7.4, that has an error that counts.

**The vocabulary** (1.2) is an input of the check. It holds what the host registered, as 0.1 §13 lists:
atoms with their properties, slots and events; capabilities; data providers; native screens; record and
enumeration types. For each atom it also says which one property, if any, is written without a label (8.9.2),
and it lists the roles it adds to `SurfaceRole` and the permissions it adds to `Permission` (8.5.1). An atom
whose registration names no such property has none: each of its properties is written with its label.
How a compiler obtains the vocabulary is outside this document. It MUST be the vocabulary of the host the
bundle is built for.

**Counter-examples.** A counter-example in this chapter that shows one file is checked as a debug build, or as
a release build where it says so, of a project that holds that file and the corpus files: this manifest, a
screen `Home`, the theme `plain` and the catalog `Corpus.xcstrings`. Chapter 12 gives these files and the
vocabulary of the corpus, which registers every atom a counter-example calls. A counter-example that shows
several files names each one.

```
app Corpus {
  edition: 1
  locales: ["en"]
  root: Home()
  sourceLocale: "en"
  stringTable: "Corpus"
  theme: "plain"

  backend api {
    baseURL: "https://api.example.com/v1/"
    route: .direct
  }
}
```

### 8.2 The M1 subset

The M1 subset is the set of constructs whose meaning this revision defines. Each lowers to the 0.1 format
(chapter 9). Together they express what sections 3 to 13 of the 0.1 format express, with these exceptions:

- the `concealed` modifier: write `if` (10.3);
- `count` with a predicate: write `count(filter(xs, p))` (10.3);
- named accessibility actions, which chapter 10 defers (D41);
- component tokens, the `componentTokens` modifier and screen property, which chapter 10 defers (D44): the
  vocabulary registers no token groups, so a compiler could check none of the keys (P2);
- a `DataPhase` node with no `empty` slot, which 0.1 draws with its `loaded` slot while the source is empty.
  A `match` over a source says what each phase draws (8.10.5), so the `loaded` view never draws with no
  value.

| Construct | Rules | What it expresses in 0.1 |
|---|---|---|
| the manifest `app.nms`: properties, `needs`, `state`, `persist state`, and the entries `tab`, `backend`, `link` and `deepLink` | 8.8.1 | the manifest (§5) |
| `screen` with parameters, properties, `state`, `source`, `action`, `on`, `alert`, a root view, `toolbar` and `bottom` | 8.8.2 | a screen (§6) |
| `component` with value parameters and one root view | 8.8.3 | a fragment (§6) |
| `type` and `enum` without type parameters, and cases without payloads, in a library file or as own types (5.2) | 8.8.4 | records and enumerations (§9) |
| `endpoint`, and `source` members that call one | 8.8.5, 8.8.6 | endpoints and sources (§9) |
| calls of atoms and components, modifiers, and `if`, `for` and `match` in views | 8.9, 8.10 | nodes (§7) |
| the action statements of 8.11 | 8.11 | actions (§8) |
| the expressions of 8.5 | 8.5 | formulas (§4) |
| string literals in text, and `verbatim` | 8.7 | words (§11) |
| resource files | 8.3 | themes, settings, the String Catalog, bundled content, fixtures |

Every other construct the grammar accepts is listed in chapter 10, with the diagnostic a compiler of this
revision gives for it.

### 8.3 Projects and files

A project of this revision is an app. Its folder holds:

- `app.nms`, the manifest. A project without one is N0201. An `app.nms` in any other folder is N0202.
- declaration files of screens and components, with their own types, and library files of `type`, `enum` and
  `endpoint` declarations (5.2). A source file may be in the project's folder or in a folder inside it, other
  than the folders `themes`, `data` and `fixtures` at the top of the project. A `.nms` file anywhere inside
  those three is N0202, with no span (7.1): it is never read. A source file's folder plays no part in what it
  means (9.1);
- **resource files**, in the 0.1 format: `themes/<id>.namus.json`, the settings file the manifest names,
  the String Catalog `<stringTable>.xcstrings`, bundled content `data/<name>.json`, and the folder
  `fixtures/`. A compiler checks them with the rules of the 0.1 format and reports with pointers (7.1).

Any other file, except a hidden one, is N0202 (0.1 §1).

**Rule: one name, one declaration.** Screens, components, records and enumerations of the project, and the
atoms, native screens, record types and enumeration types of the vocabulary, share one set of TypeNames. A
TypeName declared twice is N0318 at the second name, in the order of 7.4. Two declarations of one library
file with the same lower name are N0318 in the same way.

So a record and the screen that shows it need two names. Choose one way for a project and keep to it. The
shop example (12.5) names the screen after the thing, `Product`, and the record after what it holds,
`ProductDetail`.

Counter-example: `catalog.nms`.

```
type Product {
  id: id plain
}

type Product {
  title: string plain
}
```

N0318 at line 5, column 6. Write one `type Product` that holds both fields.

**Rule: one file per id.** Each screen, component and library file writes one file of the bundle, named by its
id (9.1), and a declaration file with own types writes a data file too, with the id of its screen or component
(9.5.4). Two screens, two components or two data files whose ids are the same when ASCII letter case is
ignored are N0318 at the second, in the order of 7.4: at its name for a screen or a component, at its first
token for a library file, and at the name of its first own type for a declaration file. So `screen Abc` and
`screen ABc` are refused in any two folders: they would write `screens/abc.namus.json` and
`screens/aBc.namus.json`, which a file system that ignores case keeps as one file. So are `catalog.nms` and
`shop/catalog.nms`, which would both write `data/catalog.namus.json`.

Counter-example: two files. `Abc.nms`:

```
screen Abc() {
  Text("A")
}
```

`more/ABc.nms`:

```
screen ABc() {
  Text("B")
}
```

N0318 in `more/ABc.nms` at line 1, column 8. Rename one of the two, so the names differ by more than case.

**Rule: names the language keeps.** The roots `app`, `settings` and `env`, the effect areas (8.4.1), and the
first name of every capability in the vocabulary are kept. A library file whose base name is one of them is
N0319, with the span of the file's first token: `share.show(…)` could then call the file or the effect. A
state, a parameter or any other name may still take the name of an effect area or the first name of a
capability: these are known only by their place, so they hide nothing (8.4.1). The roots are names in the
language's scope, so a state, a parameter or any other name of a scope (8.4.1) that is `app`, `settings` or
`env` hides one, which is N1103 (8.4.4).

Counter-example: `share.nms`.

```
type Post {
  title: string plain
}
```

N0319 at line 1, column 1. Name the file for what it holds, such as `posts.nms`.

### 8.4 Names and scopes

#### 8.4.1 Scopes

A scope is a set of names. Scopes nest. The table lists them from the outermost.

| Scope | Names it holds | Where they are visible |
|---|---|---|
| the language | the roots `app`, `settings` and `env` | everywhere |
| the vocabulary | atoms, native screens, and record and enumeration types | everywhere |
| the project | screens, components, and the records and enumerations of library files | everywhere |
| a declaration file | its own types (5.2) | in that file |
| a declaration | its parameters, and its `state`, `source`, `action` and `alert` members | in the declaration |
| an endpoint | its parameters | in its property block |
| a `for` | its element name and its position name | in its `key` expression and its block |
| a `match` arm | its payload name | in the arm's statements |
| a lambda | its parameter | in its body |
| an effect result | the name of `let n = await …` | in the statements after it, to the end of its block |
| a `catch` | its name, if it has one | in the `catch` block |

Where D35 applies, a result name or a `catch` name is still visible and resolves, and reading it is N1901
(10.2): the read is chapter 10's, not an unknown name.

An own type is one of the project's TypeNames (8.3), so no other declaration may take its name, but only its
own file sees it. Another file that names it is N0312, and the type is not among the candidates there
(8.4.3). The message says which file declares it: to share it, move it into a library file. A value of an own
type may still reach another file without its name being written, as `.new` does in `Badge(kind: .new)`.

Counter-example: two files. `SignIn.nms`:

```
screen SignIn() {
  state problem: Problem plain = .none

  Text("Sign in")
}

enum Problem {
  case none
  case wrongDetails
}
```

`Help.nms`:

```
screen Help(problem: Problem plain) {
  Text("Help")
}
```

N0312 in `Help.nms` at line 1, column 22. `Problem` is an own type of `SignIn.nms`. Declare `enum Problem` in
a library file, such as `account.nms`, so both screens can name it.

**Entry names.** The name of a manifest's entry, a tab, a backend or a link (8.8.1), is in no scope. It is
written only as an implicit member where its word is expected, such as `.settings` in
`navigate.tab(.settings)` (8.4.3). So it hides nothing, and nothing hides it: with `tab settings`, the root
`settings` still reads the settings file.

**Names known by their place.** These are not names in a scope:

- the built-in functions (8.5.6), recognised by their name in a callee of one name, `count(xs)`;
- the **effect areas**, the first names of the built-in effects of 8.11.2: `alert`, `data`, `link`,
  `navigate`, `permission`, `share`, `state` and `theme`;
- the first name of each capability in the vocabulary;
- each library file, by its base name.

The last three are recognised as the first name of a callee of two or more names, `x.e(…)`, and of a
`source` value `l.e(…)`, and nowhere else. So a declaration, a member or any other name may have the same
name, and hides nothing (8.4.4): with `state theme: string plain = "dark"`, `theme` is the state and
`theme.choose("night")` still calls the effect. Adding a library file never breaks a name another file
declares. So `count(xs)` inside an expression always calls the function. A call statement `n()` in an action
runs the action `n` when the declaration has one. Otherwise:

- When `n` is a built-in function, or a name visible there that is not an action, such as a state, a
  parameter, a source or a root, the statement is N1107, with the span of `n`: a function as a statement
  does nothing (8.11.2), and a value cannot be run.
- When `n` is neither, it is an unknown action, N0308, with the actions of the declaration as candidates
  (8.4.3).

#### 8.4.2 Resolving a name

```
Resolve(name, place):
  1. For each scope that encloses place, from the innermost to the outermost:
     a. If the scope holds name, return what it holds.
  2. Raise the code that 8.4.3 gives for place, with the candidates 8.4.3 lists for it, in the order of
     7.5.
```

A path `a.b` resolves `a`, then `b` inside what `a` names. In a callee of two or more names, `a` is first
matched against the names known by their place (8.4.1): an effect area, the first name of a capability, or a
library file. Only when it is none of these is `a` resolved in the scopes, as Resolve does. So
`env.locale(1)`, and `p.title(1)` with `p` a parameter, name values and are N1107 (8.5.6). A first name that
neither finds gives the code and the candidates of its row of 8.4.3: N0304 for a `source` value, and N0407
for any other callee.

| `a` names | `b` names | If there is none |
|---|---|---|
| a library file | an endpoint of that file | N0304 |
| `app` | a state of the manifest | N0313 |
| `settings` | a value of the settings file | N0407 |
| `env` | one of the 0.1 `env` values: `locale`, `layoutDirection`, `colorScheme`, `dynamicTypeSize`, `isAccessibilitySize`, `reduceMotion`, `horizontalSizeClass`, `isOnline`, `now` | N0407 |
| an effect area, or the first name of a capability | an effect (8.11.2) | N0407 |
| a value of a record type | a field of the record | N0407 |
| a value of type `money` | `amount` (a `decimal`) or `currency` (a `string`) | N0407 |
| a value of type `image` | `url` or `label` (each a `string`) | N0407 |
| a source | `isRefreshing` or `hasMore` (each a `bool`) | N0407 |
| an error (8.5.1) | `kind` (an `ErrorKind`) | N0407 |
| any other value, such as a list | nothing | N0407 |

A list has no fields. When the name after its `.` is a built-in function (8.5.6), as in `items.count`, the
message of N0407 says to call it: `count(items)`.

#### 8.4.3 What an unknown name is reported as

For each place a name can stand, the table gives the code for a name nothing declares there, and the names
that are its candidates (7.5). The rows go from the most specific place to the most general, and the first
row that fits the place applies. So a callee, a TypeName and a name given by a string are never "the first
name of any other expression". Each of these diagnostics has the span of the unknown name: for a case, the
CaseName without its `.`; for a name given by a string, the string literal.

| The place | Code | Candidates |
|---|---|---|
| a tab, a backend or a link, written as an implicit member | N0316, N0305 or N0306 | the entries of that word in the manifest |
| a case: an implicit member or a pattern | N0407 unknownName | the cases of the enumeration expected there |
| a property of a declaration or an entry | N0402 unknownProperty | the properties of its table (8.8) |
| an argument label | N0402 or N0414 (8.9.2) | the labels of the callee's labelled parameters |
| a modifier | N1108 unknownModifier | the names of the table of 8.9.3, `componentTokens` included |
| a slot | N0410 unknownSlot | the slots of the atom |
| an event | N0411 unknownEvent | the events of the atom, or of the screen |
| a theme or a provider, named by a string | N0309 or N0314 | the ids of the theme files, or the providers of the vocabulary |
| the settings file, named by a string | N0315 | none |
| an alert: the argument of `alert.show` | N0307 unknownAlert | the alerts of the screen |
| a source: the argument of `data.reload` or `data.loadMore` | N0303 unknownSource | the sources of the screen |
| a view call (8.9.1) | N0311 unknownComponent | the atoms of the vocabulary and the components of the project |
| a screen, where 8.9.1 takes one | N0301 unknownScreen | the screens of the project and the native screens of the vocabulary |
| a type, and a TypeName in any other place | N0312 unknownType | the names of 4.10.5 other than `map` and `result`, the records and enumerations of the vocabulary, and those of the project that are visible there (8.4.1) |
| the first name of a `source` value `l.e(…)` | N0304 unknownEndpoint | the library files |
| the first name of any other callee of two or more names, `x.e(…)`: an effect call, or a call in an expression (8.5.6) | N0407 | the effect areas, the first name of each capability, and the library files |
| a call statement `a()` | N0308 unknownActionList | the actions of the declaration |
| a function: a callee of one name in an expression | N0408 unknownFunction | the functions of 8.5.6 |
| a name after `.` | the code of 8.4.2 | the names 8.4.2 lists for what comes before the `.` |
| the first name of any other expression | N0407 | the values visible there (8.4.1): the parameters, the `state` and `source` members, which in `app.nms` are the manifest's `state` members, the names that `for`, `match` arms, lambdas, `let` and `catch` give, even where D35 keeps one from being read, and `app`, `settings` and `env` |

Counter-example: a misspelt state.

```
screen Counter() {
  state count: integer plain = 0

  action add() {
    count = cuont + 1
  }

  Text("{count}")
}
```

N0407 at line 5, column 13. Its candidates are `count`, `env`, `app` and `settings`, in that order (7.10).
Write `count = count + 1`.

#### 8.4.4 Rule: no name hides another

Two members or parameters of one scope, or two entries of one word (8.8.1), with the same name are N0318
at the second. A name that a scope introduces MUST NOT be a name already visible at that place from an
enclosing scope; that is N1103 at the new name, with the hidden name as a related location when a file
declares it. A root or a name of the vocabulary has no such location. So no name in a file can mean two
things, and a reader never has to work out which of two declarations a name reads.

Counter-example: a `for` name that hides a parameter.

```
screen Tags(items: list<string> plain) {
  for items in items key items {
    Text(items)
  }
}
```

N1103 at line 2, column 7. Write another name for the element: `for item in items key item`.

Example: a state named as an effect area. The effect areas are not names in a scope (8.4.1), so the state
hides nothing.

```
screen Look() {
  state theme: string plain = "dark"

  Text("{theme}")
}
```

#### 8.4.5 Rule: every name is read

A name that a statement or a pattern gives only so that something can read it MUST be read in its scope:

- the payload name of `.loaded` or `.failed` in a `match` arm;
- the name of a `catch`;
- the position name of a `for`;
- the name of `let n = await …`.

A name that nothing in its scope reads is N1110, with the span of the name. Leave it out: `case .loaded =>`,
`} catch {`, `for e in xs key k`, `await E`. So each statement has one spelling, and every name a reader sees
is used. The grammar requires the element name of a `for` and the parameter of a lambda, so this rule
does not apply to them.

N1110 is an error in a release build and a warning in a debug build (7.3), so a block whose name is not
read yet still runs while it is being written. Its fix (7.6) deletes the name: `(v)` after `.loaded`, the
name after `catch`, the `, i` of a `for`, or `let n =` before `await`.

Counter-example: a `catch` that names an error it does not read, checked as a release build. `app.nms` is
the corpus manifest with `needs permission.request` added, and `Camera.nms` is:

```
screen Camera() {
  state isAllowed: bool plain = false

  action ask() {
    do {
      let granted = await permission.request(.camera)
      isAllowed = granted
    } catch error {
      isAllowed = false
    }
  }

  Text("Camera")
}
```

N1110 in `Camera.nms` at line 8, column 13. Write `} catch {`.

### 8.5 The type system

#### 8.5.1 Built-in types

The built-in types are those of 0.1 §3, with two more that only the language uses.

| Type | Values | In M1 |
|---|---|---|
| `bool`, `integer`, `number`, `decimal`, `string`, `id`, `date`, `duration`, `money`, `image` | as 0.1 §3 defines | anywhere a type goes |
| `list<T>` | a list of `T` | anywhere a type goes; a list of lists or of optional values is chapter 10's (D45) |
| `T?` | a `T`, or nothing (`null`) | anywhere a type goes, for any `T` that is not optional |
| `text` | words for a person to read | only as the type of a property of the vocabulary or of a table of this chapter |
| `loadable<T>` | the phase of a source: `.loading`, `.empty`, `.loaded` with a `T`, or `.failed` with an error (below) | only as the type of a `source`, which the source need not write (8.8.6) |

`ErrorKind` is the enumeration of the error kinds a 0.1 runtime gives `error.kind`: `refused`, `cancelled`,
`failed`, `offline` and `permissionDenied`. Like every built-in enumeration it is open (G8), so a later
revision may add a kind. An **error** is what an effect that finishes later, or a source, fails with: a
value whose one field, `kind`, is an `ErrorKind` (8.4.2). The payload name of `.failed` (8.10.5) and the
name of a `catch` (8.11.3) each name an error, so both read its kind as `e.kind`. `map` and `result` are
chapter 10's.

**Built-in records** are records the language declares for the values of a few properties. Their names are
TypeNames only in the property that takes them, so a project may declare a type with the same name. Their
fields are labelled parameters, in the order the table lists them (8.9.2). A required field that is missing
is N0403. A field the table marks constant takes a constant (8.5.7).

| Record | Fields | Taken by |
|---|---|---|
| `Cache` | `maxAge: duration`, optional, constant, more than 0s; `storage: CacheStorage`, optional, constant. A field left out is left out of the IR, and means what 0.1 §9 gives it: `Cache()` is a cache with 0.1's defaults | an endpoint's `cache` |
| `Search` | `text: binding string`, required; `prompt: text`, required | a screen's `search` |
| `ToolbarItem` | `placement: ToolbarPlacement`, required, constant; and one view in its block | a view statement of a `toolbar` region |
| `WriteBudget` | `burst: integer`, required, constant, from 1 to 1,000; `refillPerSecond: number`, required, constant, more than 0 and at most 100 | a backend's `writeBudget` |

A value outside the bounds of `WriteBudget` is N0110, which step 5 finds (8.12, 11.10). A `maxAge` of 0s is
N0110 too, found at step 3, as every value of an endpoint is (8.8.5).

**Built-in enumerations** are written only as implicit members (5.9). Like the names of the built-in
records, their names are in no scope (8.4.1), so a project may declare a type with the same name, and
neither kind is a type that a source can write (8.5.2).

| Enumeration | Cases | Used by |
|---|---|---|
| `AlertStyle` | `alert`, `confirmationDialog` | an alert's `style` |
| `ButtonRole` | `cancel`, `destructive` | an alert button's `role` |
| `CacheStorage` | `memory`, `disk` | `Cache` |
| `FrameAlignment` | `leading`, `center`, `trailing`, `top`, `bottom` | the `alignment` of the `frame` modifier |
| `LinkDestination` | `inApp`, `browser` | a link's `opens` |
| `LinkParameter` | `id`, `string` | a link's `params` |
| `Method` | `get`, `post`, `put`, `patch`, `delete` | an endpoint's `method` |
| `PaddingEdge` | `top`, `bottom`, `leading`, `trailing`, `horizontal`, `vertical` | the `edges` of the `padding` modifier |
| `Permission` | `notifications`, `location`, `camera`, `microphone`, `contacts`, `bluetooth`, and the permissions the vocabulary adds | `permission.request` |
| `PresentStyle` | `sheet`, `fullScreen` | `navigate.present` |
| `Route` | `direct`, `private`, `switchable` | a backend's `route`: how its requests travel (11.6, rule 10); `private` never falls back to a direct route |
| `ScrimEdge` | `top`, `bottom` | the `legibilityScrim` modifier |
| `Sizing` | `fill`, `fit` | the `width` and `height` of the `frame` modifier |
| `Spacing` | `xxSmall`, `xSmall`, `small`, `medium`, `large`, `xLarge`, `xxLarge`, `xxxLarge`: the spacings of the theme (0.1 §7) | the `padding` modifier, and atoms of the vocabulary that take a spacing |
| `SurfaceRole` | `background`, `card`, `field`, `chip`, `bar`, `floatingControl`, `sheet`, `menu`, `overlayOnMedia`, and the roles the vocabulary adds | the `surface` modifier |
| `TabRole` | `search` | a tab's `role` |
| `TitleDisplay` | `inline`, `large` | a screen's `titleDisplay` |
| `ToolbarPlacement` | `primaryAction`, `secondaryAction`, `cancellationAction`, `confirmationAction`, `principal` | `ToolbarItem` |

The entries of the manifest also form enumerations: one case for each `tab`, each `backend` and each `link`,
named by the entry. So `.home` names a tab where a tab is expected (8.11.2).

**Cases a vocabulary adds.** A vocabulary MAY add roles to `SurfaceRole` and permissions to `Permission`,
and cases to no other built-in enumeration (G9). A permission it adds is one that a capability it registers
asks for (0.1 §13). An added case is a case like the others: an implicit member where its enumeration is
expected, and a candidate where a case is misspelled (8.4.3). IR 0.1 carries only the roles and the
permissions that 8.12 lists, so an added case it does not carry is N0111, with the span of the implicit
member from its `.`, wherever the member is written, a branch of `? :` included. This is an error of step 3
of 8.1.

#### 8.5.2 Type expressions

In M1 a type is a built-in type, a record or enumeration of the project or of the vocabulary, `list<T>`, or
`T?`, written as 5.5 allows. A name that names no type is N0312. When the name is declared as something
else, such as a screen, a component, an atom or the app, the diagnostic has no candidates, since something
declares the name (7.5), and its message says what the name is. The built-in records and enumerations of
8.5.1, such as `WriteBudget` and `Spacing`, are not types in M1: their names are in no scope, so nothing
declares them where a type is written. So `state gap: Spacing plain = .small` is N0312 at `Spacing`, with
the candidates of 8.4.3, which do not include it. A built-in type with the wrong number of type arguments,
such as `list` or `integer<string>`, is N0119. Type parameters, qualified type names, function types,
`binding` and the types `map` and `result` are chapter 10's.

Counter-example: a type nothing declares.

```
screen Shirt() {
  state size: Sizes plain = .small

  Text("Shirt")
}
```

N0312 at line 2, column 15. Declare `enum Sizes`, with a case `small`, in a library file (8.8.4).

#### 8.5.3 Refinements

In M1 a refinement is allowed only on a `state`:

| Refinement | On a state of type | Lowers to (0.1 §6) |
|---|---|---|
| `in a...b` | `integer`, with integer literals; `number` or `decimal`, with number literals | `range` |
| `max n` | `string` or `id` | `maxLength` |

A refinement anywhere else is chapter 10's (D23). A state of an optional type, such as `integer?`, takes the
refinement of its type without `?`, and `null` is inside every bound. On a state of a type the table gives
`in`, each bound is a value of that type, with the span of its SignedNumber (5.5), from its `-` if it has
one: on an `integer`, `in 1.5...3` is N0401 at `1.5`, and `in -1.5...3` is N0401 at `-`. On a type the table
does not give `in`, the bounds are not read as values, and the refinement is N0109 as the table below says:
`state s: string in 1...5 plain = ""` is N0109 at `in`, not N0401 at `1`. The other rules are those that
0.1 §6 and 11.10 give `range` and `maxLength`, so step 5 finds them (8.12):

| What is wrong | Code | Span |
|---|---|---|
| a refinement on a state of a type the table does not give it, such as `in 1...5` on a `string` or `max 20` on an `integer`; `max` on a `list` is D23 | N0109 | the refinement, from `in` or `max` to its last token |
| `in a...b` with `a` more than `b` | N0110 | the refinement |
| `max n` with `n` less than 1, or more than 65,536 on a `string` or 128 on an `id` | N0110 | `n` |
| an initial value outside the bounds | N0417 | the initial value |
| a constant that an assignment writes to the state, outside the bounds, such as `quantity = 50` for a state `in 1...20` | N0417 | the constant |

- A refinement that is N0109 or N0110 holds no value: no N0417 follows from it.
- The length of a string is its number of Unicode scalar values. A `string` state with no `max` holds at
  most 4,096 of them (0.1 §6), the most a string literal holds (4.13), so no constant breaks that bound. An
  `id` holds at most 128 (0.1 §3), and a string literal stands as an `id` only when it is one (8.5.4), so no
  constant breaks that bound either.
- A value that is not a constant is held to the bounds when it is written, at run time, as 0.1 §6 defines.

Counter-example: bounds in the wrong order.

```
screen Pages() {
  state page: integer in 5...1 plain = 5

  Text("{page}")
}
```

N0110 at line 2, column 23. Write `in 1...5`.

Counter-example: an assignment past the bound.

```
screen Order() {
  state quantity: integer in 1...20 plain = 1

  action fill() {
    quantity = 50
  }

  Button("Fill") { on tap { fill() } }
}
```

N0417 at line 5, column 16. Write a value from 1 to 20, such as `quantity = 20`.

#### 8.5.4 Values and literals

**Assignability.** A value of type A is accepted where type B is expected when one of these holds:

1. A and B are the same type.
2. B is `A?`.
3. The value is a literal that adapts to B (below).
4. The value is a list literal and each of its elements is accepted where B's element type is expected.

There is no other conversion: an `integer` value is not accepted where a `number` or a `decimal` is
expected. A value that is not accepted is N0401.

**Literals adapt** to more than their own type:

| Literal | Its type | Also accepted as |
|---|---|---|
| IntegerLiteral | `integer` | `number`, `decimal` |
| DecimalLiteral | `decimal` | `number` |
| a string literal with no interpolation | `string` | `id`, when its value is an id (below) |
| `true`, `false` | `bool` | |
| `null` | | any `T?` |
| DurationLiteral | `duration` | |
| implicit member `.c` | the enumeration the place expects | |

An implicit member where no enumeration is expected is N0401, with the span of the implicit member from its
`.`. One that names no case of the expected enumeration is N0407, with the span of the case name alone and
the enumeration's cases as candidates (8.4.3).

Counter-example: a string where an integer is expected.

```
screen Counter() {
  state count: integer plain = "one"

  Text("{count}")
}
```

N0401 at line 2, column 32. Write `state count: integer plain = 1`.

**Rule: an id literal is an id.** A string literal stands as an `id` only when its value is an id of 0.1 §3:
1 to 128 Unicode scalars, none of them white space, which is a scalar with the property `White_Space` in
Unicode 16.0.0 (4.1). Any other string literal where an `id` or an `id?` is expected, such as `""`, `"p 1"`
or one of 129 scalars, is N0401, with the span of the literal, as an error of step 3 of 8.1. The rule holds
in every place where a literal adapts to `id`, by the table above and by 8.5.5: an initial value, a property
value or an argument; the value an assignment writes; an element of a list literal; a branch of `? :` and
the right operand of `??`; an operand of `==` or `!=` whose other operand is an `id` or an `id?`; and the
value of `contains(xs, v)` when `xs` is a `list<id>`. Each Unicode scalar counts one, whatever its length
in UTF-8 or UTF-16, and each scalar of a sequence that draws as one character counts: U+00E9 is one,
U+1F600 is one, and U+0078 U+0301, drawn as one accented `x`, is two. The IR holds its literals to the same
rule, those inside a formula included (11.10).

Counter-example: an empty id.

```
screen Pick() {
  state picked: id plain = ""

  Text("Pick")
}
```

N0401 at line 2, column 28. For an id not known yet, write `state picked: id? plain = null`.

#### 8.5.5 Operators

| Operator | Operands | Result |
|---|---|---|
| `!` | `bool` | `bool` |
| prefix `-` | `integer`, `number`, `decimal` or `duration` | the operand's type |
| `*` `/` | two of `integer`, two of `number`, or two of `decimal` | that type |
| `%` | two `integer` | `integer` |
| `*` | `money` and `integer`, in either order | `money` |
| `+` `-` | two of `integer`, `number`, `decimal`, `money` or `duration`, both of one type | that type |
| `+` `-` | `date`, then `duration` | `date` |
| `<` `<=` `>` `>=` | two of `integer`, `number`, `decimal`, `string`, `date`, `duration` or `money`, both of one type | `bool` |
| `==` `!=` | two values of one type, or `T?` and `T`, or `T?` and `null` | `bool` |
| `&&` `\|\|` | two `bool` | `bool` |
| `??` | `T?`, then a `T` | `T` |
| `c ? a : b` | `bool`, then two values that unify (below) | the unified type |
| `xs[i]` | `list<T>`, then `integer` | `T` |

- Operands of a binary operator are matched after literals adapt: in `price * 2` with `price` a `decimal`,
  the literal `2` is a `decimal`.
- `??` groups to the right (5.9). So in `a ?? b ?? 0`, with `a` and `b` of type `integer?`, `b ?? 0` is an
  `integer`, and so is the whole. A left operand that is not optional is N0401, with the span of that
  operand: its fallback could never be used.
- A field access `e.f` has the type 8.4.2 gives `f`, and an index `xs[i]` the element type. Each may follow
  any expression, such as a call or a parenthesised expression: `(first(items) ?? fallback).title` and
  `take(names, 2)[0]`.
- **An error stops at its expression.** An expression with an error has no type. Nothing that reads its
  type, such as the operator or the call around it, or the place that holds it, reports an error about that
  type, so each mistake gives one diagnostic. In `cuont ?? 0`, with `cuont` a name nothing declares, the
  error is N0407 at `cuont`, and no N0401 follows.
- **Unify.** The branches of `? :` are matched in the same way, then unify: two values of a type T give T; T
  and `T?`, in either order, give `T?`; T and `null`, in either order, give `T?`, as 0.1 §4 does. Any other
  pair, `null` and `null` included, is N0401 at the second branch.
- Where the place of a `? :` expects a type, each branch is a value in that place: an implicit member there
  names a case of the enumeration the place expects. So where a `SurfaceRole` is expected,
  `isOn ? .chip : .field` is one, and it lowers to a formula (8.9.3).
- `&&`, `||`, `??` and `? :` are **lazy**: the right operand of `&&` is evaluated only when the left is true,
  that of `||` only when the left is false, that of `??` only when the left is `null`, and only the branch
  `? :` chooses is evaluated. Narrowing (8.5.8) relies on this.
- What a value is at run time, including overflow, division by zero and an index out of range, is as 0.1 §4
  defines: the formula is unavailable.

#### 8.5.6 Built-in functions

The functions are the closed list of 0.1 §4, with `count` taking one argument and `verbatim` added (8.7).

| Function | Arguments | Result |
|---|---|---|
| `count(xs)` | `list<T>` | `integer` |
| `isEmpty(x)` | `list<T>` or `string` | `bool` |
| `contains(xs, v)` | `list<T>`, `T` | `bool` |
| `first(xs)`, `last(xs)` | `list<T>` | `T?`, `null` for an empty list |
| `take(xs, n)` | `list<T>`, `integer` | `list<T>` |
| `filter(xs, x => p)` | `list<T>`, a lambda from `T` to `bool` | `list<T>` |
| `any(xs, x => p)`, `all(xs, x => p)` | `list<T>`, a lambda from `T` to `bool` | `bool` |
| `sum(xs, x => t)` | `list<T>`, a lambda from `T` to `integer`, `number` or `decimal` | the lambda's type |
| `sum(xs, x => t, zero)` | as above, or a lambda to `money`; `zero` of the lambda's type | the lambda's type |
| `min(a, b)`, `max(a, b)` | two of `integer`, `number` or `decimal`, of one type | that type |
| `abs(x)` | `integer`, `number` or `decimal` | the operand's type |
| `round(x)`, `floor(x)`, `ceil(x)` | `number` or `decimal` | the operand's type |
| `clamp(x, low, high)` | three of `integer`, `number` or `decimal`, of one type | that type |
| `length(s)` | `string` | `integer` |
| `isBlank(s)` | `string` | `bool` |
| `search(text, query)`, `startsWith(s, prefix)` | two `string` | `bool` |
| `money(amount, currency)` | `decimal`, `string` | `money` |
| `ratio(part, whole)` | two `number`, or two `money` | `number?`, `null` when `whole` is zero |
| `date(s)` | `string` | `date` |
| `isBefore(a, b)` | two `date` | `bool` |
| `verbatim(s)` | a string literal with no interpolation | `text`; only in a text place (8.7) |

- A call with too many or too few arguments is N0409. A function name that is not in the list is N0408,
  with the list's names as candidates.
- A callee is an implicit member, or names joined by `.`, the last of which may be a TypeName: `count`,
  `navigate.push`, `Product`. A call of anything else, such as `items[0](1)` or `count(xs)(2)`, is N1107,
  with the span of the callee: no value can be called.
- A callee of two or more names is resolved name by name, as 8.4.2 resolves a path. An unknown name gives
  the code that 8.4.3 gives its place, which for the first name is the row of a callee, and nothing more is
  reported for the call. The value of a `source` is then checked as 8.8.6 says. Anywhere else, in an
  expression or as an action statement, what the callee names decides, with the span of the callee from its
  first name to its last:
  - an effect (8.11.2) is allowed where 8.11.2 allows one, and is N1205 anywhere else;
  - anything else is N1107. That is a value, since no value can be called: `env.locale(1)`, or `p.title(1)`
    with `p` a parameter. It is also an endpoint without `backend`, which is not an effect:
    `Text(live.feed())` with `feed` a socket endpoint. As an action statement such a call is N1107 too, with
    or without `await`, and no N1206 follows.
- A lambda is allowed only as the argument the table shows. In M1 it has one parameter, and its body does
  not read the parameter of an enclosing lambda (chapter 10).
- As in 0.1 §4, a text function never gives words to show: `length` and the others read text and give a
  number or a truth value.

#### 8.5.7 Constants

A **constant** is an expression whose value is known without running anything:

- a literal, other than a string literal with an interpolation;
- an implicit member without arguments, such as `.small`;
- `-` directly before an integer or decimal literal;
- `money(a, c)` with `a` an integer or decimal literal and `c` a string literal of three capital letters;
- `date(s)` with `s` a string literal that is a date and time with an offset, as RFC 3339 defines;
- a list literal whose elements are constants.

A place that takes a constant: the initial value of a `state`; the value of a property, or of a field of a
built-in record (8.5.1), whose table says "constant"; a property of an atom that the vocabulary declares
constant (0.1 §7); and the argument of `permission.request` (8.11.2). Anything else there is N0415. IR 0.1
writes each of them as a literal, the part of a screen that exists before anything runs, and a compiler
computes no expression at build time.

So a state cannot yet start from a parameter, from `env.now` or from loaded data (1.7). To start it from a
parameter or from `env.now`, set it when the screen first appears, and keep a second state that says it is
set, so the person's changes stay when the screen appears again. To start it from loaded data, set it in the
handler of the control that starts the edit, in the `.loaded` arm of the source's `match`, where the value
has a name.

Example: a state that starts from a parameter.

```
screen Quantity(start: integer plain) {
  state count: integer plain = 0
  state isStarted: bool plain = false

  on appear {
    if !isStarted {
      count = start
      isStarted = true
    }
  }

  Stepper("Quantity", value: $count)
}
```

Counter-example:

```
screen Counter() {
  state count: integer plain = 2 * 3

  Text("{count}")
}
```

N0415 at line 2, column 32. Write the value: `state count: integer plain = 6`.

#### 8.5.8 Narrowing

A value of type `T?` is used as a `T` only where it is **proven present**. A **test** of a name or path `x` is
`x != null`, `null != x`, or a chain of `&&` one of whose operands is such a test. In M1 these places prove
`x` present, and nothing else does:

1. the right operand of `&&`, when its left operand is a test of `x`;
2. the first branch of `c ? a : b`, when `c` is a test of `x`;
3. in a view, the block of an `if` whose condition is a test of `x`, and every view nested inside it;
4. in an action, the block of an `if` whose condition is a test of `x`, except the statements of a `do`
   after its effect, and its `catch` and `finally` blocks, which run after the effect has waited (9.8);
5. in a `match` over a source, the payload name of `.loaded`, which is a `T` for a `loadable<T>`.

Lowering keeps each proof where 0.1 §4 sees it: 9.8 repeats an action's condition on each action of its
block, and 9.6 puts a view's condition on each node, so the check of 8.12 proves the same values present. A
`T?` used as a `T` anywhere else is N0406. Write `x ?? fallback`, or test first.

Counter-example: an optional parameter shown as text.

```
screen Greeting(name: string? sensitive) {
  Text(name)
}
```

N0406 at line 2, column 8. Write `if name != null { Text(name) }`.

### 8.6 Marks

A mark says whether a value is personal data: `sensitive` if it is or may be, `plain` if it is not.

**Rule: a mark at every boundary.** These types MUST end with a mark, whatever the type, `bool` and
enumerations included:

- the type of a record field;
- the type of a parameter of a screen, a component or an endpoint;
- the result type of an endpoint;
- the type of a `state`, in a screen or in the manifest.

A missing mark is N0901, with the span of the type: the TypeExpression alone (5.5), without a refinement
after it. A mark on any other type, such as the type of a `source`, is N0902: such a place takes the
sensitivity of what it reads.

Note: the rule asks for a mark on `bool` and on enumerations too, because a flag or a case can be personal
data: whether someone has a condition, or which ward they are in. A default would be unsafe (`plain`) or
would bury the author in errors (`sensitive`), so the author decides once, at each boundary. A later
revision may relax the rule without refusing any file that builds today; the opposite change could not be
made that way.

Counter-example: `people.nms`.

```
type Contact {
  name: string
}
```

N0901 at line 2, column 9. Write `name: string sensitive`.

**What a mark means.**

| Mark on | `sensitive` | `plain` |
|---|---|---|
| a record field | the field's value is sensitive wherever it is read | the field's value is sensitive only if what built it was |
| a `state` | the state is sensitive state | a sensitive value written to it is N0505 |
| a parameter of a screen or a component | a sensitive argument is accepted, and the value is sensitive inside | a sensitive argument is N0505 |
| a parameter of an endpoint | a sensitive argument is accepted; the endpoint's backend must allow sensitive values | a sensitive argument is N0505 |
| the result of an endpoint | the result, and a source that reads it, are sensitive | the result is sensitive only if the request sent a sensitive value |

Everything else about sensitivity is as 0.1 §4 and §15 define it: which values are sensitive, how operators,
functions and selections carry it, the rule for rows a sensitive value chose, and the table of where a
sensitive value may flow. A value that flows where that table refuses it is N0505 (8.12).

Example: personal data on its safe path. A sensitive parameter is shown, written to sensitive state, and sent
to a backend that takes sensitive values. `app.nms` is the corpus manifest with `needs api.send`, and a
second backend after `api`: `backend clinic`, with `allowsSensitive: true`, the `baseURL`
`"https://clinic.example.com/v1/"` and `route: .private`. `clinic.nms`:

```
type Visit {
  id: id plain
}

endpoint book(patient: string sensitive) -> Visit sensitive {
  backend: .clinic
  method: .post
  path: "visits"
  body: ["patient": patient]
}
```

`Booking.nms`:

```
screen Booking(patient: string sensitive) {
  state booked: string sensitive = ""

  action confirm() {
    booked = patient
    await clinic.book(patient: patient)
  }

  VStack {
    Text(patient)
    Button("Book") { on tap { confirm() } }
  }
}
```

**Rule: every value of a sensitive source is sensitive.** A source `x` gives its result, the payload of
`.loaded`, and four **status values**: its phase, which a `match` over `x` matches; its error, the payload of
`.failed`, with the error's kind; `x.hasMore`; and `x.isRefreshing` (8.4.2). When the source is sensitive
(8.8.6), all five are. A status value tells something of the sensitive result: whether it is there, empty or
failed, why it failed, whether more of it follows, or whether it is being fetched again, as `isEmpty(rows)` on
the same rows would. The IR makes only the result sensitive (11.10), so the compiler holds the status values
to the rules of a sensitive value itself, as errors of step 3 of 8.1: one that flows where the table of 0.1
§15 refuses a sensitive value is N0505, with the span of the expression whose value flows, and a decision that
reads one is sensitive (below). A runtime does not apply this (11.4).

**Rule: a decision carries its sensitivity.** A write or an effect that runs only when a sensitive value says
so tells that value to where it writes or sends. So a sensitive decision makes the writes and effects it
decides sensitive.

- A **decision** is the condition of an action `if`; the condition of a view `if`, which decides its block
  and its `else` block; the value a `match` over an enumeration matches, which decides each of its arms;
  the phase of the source that a `match` over a source matches, which decides each of its arms; and the
  value of a `disabled` modifier, which decides the call it modifies, with that call's block. A disabled
  node takes no input, so its handlers run, and its bindings change, only when that value lets them. A
  condition or a value is sensitive as 0.1 §4 and the rule above say, and so is the phase of a sensitive
  source.
- A decision is **made only from** a source `s` when it would be plain if the status values of `s` were
  plain. So the phase of `s` is one, and so are `s.hasMore && !s.isRefreshing` and a test of the error kind
  of `s`, with plain values beside them or not. A decision that reads the result of `s`, or another
  sensitive value, is not. Under a decision made only from `s`, a reload or the next page of `s` itself is
  allowed (the table below): the request goes back to where the result came from, so an arm or a block can
  offer to try again or to load more without a backend that takes sensitive values.
- The rows of a `for` follow 0.1's own rule for rows a sensitive value chose (0.1 §4).
- A sensitive decision decides:
  - in an action `if`: each statement of its block;
  - in a view: each handler and each binding of each node drawn in what it decides (its block, its arm or
    the call it modifies), at any depth, and through each call of a component drawn there, those that the
    component's root view draws, at any depth, with those of the components it draws in turn;
  - through a handler it decides: each statement of the handler;
  - through a call of an action it decides: each statement of that action;
  - through an `alert.show` it decides: each statement of the alert's buttons.
- **At any depth.** An `if`, a `do` or a `let` is not a row of the table below. Wherever a decision decides
  one, through any of the ways above and at any depth, it decides what that statement holds: the
  statements of its blocks, a `do`'s `catch` and `finally` included, and the effect a `let` waits for.
- A statement or binding that a sensitive decision decides is allowed only as the table says for that
  decision. Anything else is N0505. Each decision that decides it gives it a span:
  - when the decision is in the declaration that holds the statement or binding, the span of its left side,
    its binding reference or its callee;
  - otherwise the statement or binding is in a component drawn in what the decision decides, and the span
    is that of the callee of the component call that stands there: in the block or arm, or, for
    `disabled`, the call it modifies or a call in that call's block. When components nest, so that the
    block draws `A` and `A` draws `B`, which holds the statement, the span is the call of `A`. A decision
    in a component's own root view is in that component's declaration, so the statements it decides there
    keep their own spans.
- **One N0505 for each span.** A statement or binding gives one N0505 for each span its decisions give it,
  and never two with the same span. So a statement that two nested decisions of its own declaration decide
  gives one N0505. A statement in a component gives two, one in each file, when a sensitive `if` of the
  component decides it and the block of a sensitive `if` of a screen draws the component; and so it does
  when the blocks of sensitive `if` statements of two screens draw the component. Two calls of the
  component in one screen, each in the block of a sensitive `if`, give it two, one at each call. The
  related locations of each N0505 are the condition, the value or the matched source of every decision
  that gives it its span and, when the span is a component call, the statement's left side, binding
  reference or callee.

| Decided | Allowed when |
|---|---|
| `x = e`, `state.reset(x)`, a binding `$x` | `x` is sensitive state |
| a call of an endpoint | its backend has `allowsSensitive` |
| `data.reload(s)`, `data.loadMore(s)` | `s` reads bundled content (8.8.5), or an endpoint or a socket whose backend has `allowsSensitive`; or the decision is made only from `s` |
| a capability, `navigate.push`, `navigate.present` | each argument goes to a parameter marked sensitive: by its registration for a capability (0.1 §13), by its mark for a screen |
| `link.open` | never: a link leaves the device |
| `share.show`, `alert.show`, `permission.request`, `theme.choose`, `navigate.back`, `navigate.dismiss`, `navigate.tab`, a call of an action | always; the statements of the action, or of the alert's buttons, are decided in turn |

The IR has no place for this rule, so only the compiler applies it (11.4).

Counter-example: a sensitive condition in an action.

```
screen Health() {
  state note: string sensitive = ""
  state flagged: bool plain = false

  action check() {
    if note != "" {
      flagged = true
    }
  }

  Text("Health")
}
```

N0505 at line 7, column 7. Write `state flagged: bool sensitive = false`.

Counter-example: a tap that a sensitive condition draws.

```
screen Clinic(visit: string sensitive) {
  state visits: integer plain = 0

  if visit != "" {
    Button("Log visit") { on tap { visits = visits + 1 } }
  }
}
```

N0505 at line 5, column 36. Write `state visits: integer sensitive = 0`.

Counter-example: a tap in a component that a sensitive condition draws. `Step.nms`:

```
screen Step(number: integer plain) {
  Text("Step {number}")
}
```

`Next.nms`:

```
component Next() {
  Button("Next") { on tap { navigate.push(Step(number: 2)) } }
}
```

`Intake.nms`:

```
screen Intake(visit: string sensitive) {
  if visit != "" {
    Next()
  }
}
```

N0505 in `Intake.nms` at line 3, column 5. The screen `Step` learns that the visit was given, and its
parameter is `plain`. Write `screen Step(number: integer sensitive)`.

Counter-example: an arm that tells whether a sensitive result is empty. `clinic.nms`:

```
type Record {
  note: string sensitive
}

endpoint record() -> Record sensitive {
  backend: .api
  method: .get
  path: "record"
}
```

`Visit.nms`:

```
screen Visit() {
  source record = clinic.record()
  state isNew: bool plain = false

  match record {
    case .loading => ProgressView()
    case .empty =>
      Button("Start a record") { on tap { isNew = true } }
    case .failed => Text("Couldn't load")
    case .loaded(r) => Text(r.note)
  }
}
```

N0505 in `Visit.nms` at line 8, column 43. The plain state `isNew` learns that the record is empty. Write
`state isNew: bool sensitive = false`.

Counter-example: a status value of a sensitive source written to plain state. `diary.nms`:

```
endpoint entries() -> list<string> sensitive {
  backend: .api
  method: .get
  path: "entries"
  pageSize: 20
}
```

`Journal.nms`:

```
screen Journal() {
  source entries = diary.entries()
  state hasOlder: bool plain = false

  action check() {
    hasOlder = entries.hasMore
  }

  Button("Check") { on tap { check() } }
}
```

N0505 in `Journal.nms` at line 6, column 16. The plain state `hasOlder` learns whether the sensitive list has
another page. Write `state hasOlder: bool sensitive = false`.

Counter-example: a tap that a sensitive value disables.

```
screen Pharmacy(prescription: string sensitive) {
  state orders: integer plain = 0

  Button("Order refill") { on tap { orders = orders + 1 } }
    .disabled(prescription == "")
}
```

N0505 at line 4, column 37. The tap runs only when a prescription was given, so the plain state `orders`
learns that it was. Write `state orders: integer sensitive = 0`.

**Marks and the IR.** A `state` or a record field marked `sensitive` has `"sensitive": true` in the IR,
and one marked `plain` has no such key (9.5). An endpoint's `sensitive` key is `true` or `false`, by the
mark on its result, and a source that reads a result marked `sensitive` is marked too (9.5.4). So a runtime
holds what `api.send` gives, and a source, to the meaning the table above gives the mark (0.1 §4, §9). The
marks on parameters have no place in the IR, nor do the rule for decisions and the sensitive status values
of a source. The compiler checks them, and the IR does not carry them. A runtime applies the rules of 0.1
to the declarations the IR does carry, and takes those declarations as the author's (11.4).

### 8.7 Text and words

#### 8.7.1 Text places

A **text place** is a place whose type is `text`: a property of an atom that the vocabulary types `text`;
a screen's `title`; an alert's `title` and `message`; the title of an alert button; a tab's `title`; the
`prompt` of `Search`; a deep link's `confirm`; and the `label`, `hint` and `value` of the `a11y` modifier.

A value in a text place is one of these:

| Value | Meaning | Lowers to (9.7) |
|---|---|---|
| a string literal | words in the source locale, translated through the catalog | words, with a derived key |
| `verbatim(s)`, with `s` a string literal | text shown as it is, never translated, such as a brand | untranslated words |
| an expression of type `string` or `id` that does not give a constant string | a value from content or state, shown as it is | a formula |

An expression **gives a constant string** when its words can come only from string literals written in it.
It is one of these, with a parenthesised expression read as the expression inside:

- a string literal;
- a `? :` whose two branches each give a constant string or are `null`, not both `null`;
- a `??` whose two operands each give a constant string or are `null`, not both `null`.

Such an expression in a text place, other than a string literal on its own, is N0404, with the span of the
expression: IR 0.1 gives a text place one key or one formula, and a formula is never translated. Choose
between words with `if` in the view instead, so that each text has its own key. So
`isOn ? "On" : null` and `(isOn ? "On" : null) ?? "Off"` are N0404 there too. Where the value may be
`null`, N0406 (8.5.8) has the same span, and N0404, the lower code, is reported first (2.3). A `??` whose
left operand is not optional is N0401 at that operand (8.5.5), and an error stops at its expression, so
`Text("a" ?? "b")` gives N0401 at `"a"` and no N0404. The IR holds a formula to the same rule (11.10). A
value of another type in a text place is N0401.

Counter-example:

```
screen Switch() {
  state isOn: bool plain = false

  Text(isOn ? "On" : "Off")
}
```

N0404 at line 4, column 8. A root view holds one view (8.10.2), so write the choice inside a container:

```
screen Switch() {
  state isOn: bool plain = false

  VStack {
    if isOn {
      Text("On")
    } else {
      Text("Off")
    }
  }
}
```

**Rule: no words through a `string` parameter.** An expression **can give** each expression that may be its
whole value: itself, and for a parenthesised expression, a `? :` or a `??`, also what the expression inside,
each branch or each operand can give. So `isNew ? name : "New"` can give `name` and `"New"`, and
`code == "vip" ? a : b` can give `a` and `b`, but not `code` or `"vip"`.

A parameter of a component or a screen **reaches a text place** when a text place of its declaration reads
it, in its value or in an interpolation, or when the value of one of its declaration's arguments can give it
and that argument goes to a parameter, of a component or a screen, that reaches a text place in turn. A
declaration's arguments are all those written in it: those of the calls in its views, and those of the
screen calls that its actions, `on` handlers (its own or an atom call's) and alert buttons show (8.11.2). A
component's text places are those of its root view. A screen's are all those it holds, such as its `title`,
its views and its alerts. Reaching is the least relation these two clauses give, so a parameter reaches a
text place only through a finite chain of calls: a walk that visits each parameter once finds it, and ends
even when declarations call one another in a cycle, as screens may and components may not (N0603).

An argument given to a parameter of type `string` or `string?` that reaches a text place is N1208, with the
span of the argument's value, when the value can give a string literal without an interpolation: the literal
alone, a choice between literals such as `isVegan ? "Vegan" : "Vegetarian"`, or a literal beside a value,
such as `isNew ? name : "New"` or `artist ?? "Unknown artist"`. Only a string literal in a text place is
translated, so the component or the screen would show those words as they are, in every locale (0.1 §6). A
string literal with an interpolation is N1201 there instead (8.7.2), since a parameter is not a text place.
Choose the words in the component or the screen that receives them, with an enumeration parameter, or pass
the value they are built from, such as a name from content; a component may take words once it can take a
`text` parameter (D24). A screen's `title` cannot choose between words (N0404), so a screen whose callers
chose its title becomes one screen for each title. 0.1 §6 lets a fragment or a screen show a value given to
it, so only the compiler applies this rule (11.4).

Counter-example: words passed to a component. `Tag.nms`:

```
component Tag(name: string plain) {
  Text(name)
}
```

`Recipe.nms`:

```
screen Recipe() {
  Tag(name: "Vegan")
}
```

N1208 in `Recipe.nms` at line 2, column 13. Write `Text("Vegan")` in the screen, or give `Tag` an enumeration
parameter and choose its words in its root view.

**Limit: words kept in a state.** The rule covers parameters only. A string literal that a `state` starts
from, or that an action writes into one, is a value: a text place that reads the state shows it as it is,
in every locale. This revision does not refuse it, because a `string` state also holds text from content
and from people, which no locale translates. Until M2, keep an enumeration in the state and choose the words
in the view with `if` or `match`, each a string literal on its own (1.7).

Example: words kept in a state, which show untranslated.

```
screen Status() {
  state label: string plain = "Draft"

  Text(label)
}
```

The project is accepted, and `Text` shows `Draft` in every locale. Keep `state isDraft: bool plain = true`
instead, and choose the words in the view with `if`, each a string literal on its own, so they go through
the catalog.

#### 8.7.2 Interpolation

An interpolation `{path}` (4.11.4) is allowed only in a string literal in a text place, and in the string
values 8.8 names: a link's `url`, a deep link's pattern and an endpoint's `path` and `query`. Anywhere else
it is N1201, with the span of the first `{`. A string is never built from values: a sentence with values in
it is words with arguments (0.1 §11).

In a text place, the path is resolved like an expression (8.4). Its type MUST be one of `integer`, `number`,
`decimal`, `string`, `id`, `date` or `money` (N0401, with the span of the path), and a `T?` MUST be proven
present (N0406). A runtime writes each value for the person's locale:

- `integer`, `number` and `decimal`: as a number, with the locale's digits and separators;
- `money`: as an amount of its currency;
- `date`: as an abbreviated date and a short time;
- `string` and `id`: as they are, untranslated.

A `bool` or a case of an enumeration has no words in any locale: shown, it would read `true` or `inStock` in
every language. So it is N0401 there too. Choose the words with `if` or `match` in the view, so each has a
key. IR 0.1 takes a formula of any type as an argument of words, so only the compiler applies this rule
(11.4).

Counter-example: a `bool` in words.

```
screen Alarm() {
  state isOn: bool plain = false

  Text("Alarm: {isOn}")
}
```

N0401 at line 4, column 17. Write the words for each case, as 8.7.1 shows: `Text("Alarm on")` and
`Text("Alarm off")`, chosen with `if`.

Counter-example: an interpolation in a value that is not text.

```
screen Welcome() {
  state mode: string plain = ""

  if mode == "Hi {mode}" {
    Text(mode)
  }
}
```

N1201 at line 4, column 18. Write a string with no interpolation, such as `if mode == "guest" {`.

#### 8.7.3 Keys and the catalog

A string literal in a text place lowers to words whose key the compiler derives.

```
FormatString(literal):
  1. Let out be an empty string, and k be 0.
  2. For each part of the literal's value, in order:
     a. If the part is text, append it to out, with each "%" written "%%".
     b. If the part is an interpolation, let k be k + 1. If its type is integer, append "%k$lld";
        otherwise append "%k$@", with k written in decimal.
  3. Return out.

Key(literal):
  1. Let d be the declaration that holds the literal: a screen, a component or the manifest.
  2. Let prefix be d's name with its first letter made lower case.
  3. Let h be the first 12 lowercase hexadecimal digits of SHA-256 of the UTF-8 bytes of
     FormatString(literal).
  4. Return prefix, ".t", and h, joined.
```

So `Text("Quantity: {quantity}")` in `screen Product` has the format string `Quantity: %1$lld` and the key
`product.te5b5382e500d`. The key changes when the text changes, so a changed text is translated
again.

**Rule: one text per key.** Two literals of a project that derive the same key with different format
strings are N1106 at the second. This needs two texts whose SHA-256 values share their first 48 bits, so
this rule has no counter-example.

**The catalog file.** The project's catalog is the file `<stringTable>.xcstrings` (8.3). It may be left out:
the compiler then reads it as `{"sourceLanguage": sourceLocale, "strings": {}, "version": "1.0"}`, a
catalog with no translation. An app of one locale needs none. The bundle always holds the catalog the
compiler writes (9.7), so a compiler never reports N0701; a runtime does, for a bundle without it.

The catalog the compiler writes holds, for each derived key, the format string as the text of the source
locale (9.7). Every other locale of `locales` MUST have a translation of the key in the project's catalog
(N0702, 0.1 §11). N0702 has the span of the literal, and its message names the locale, the key and the format
string, so the author can add the entry: `No translation in hi for product.te5b5382e500d, "Quantity: %1$lld".`
In a debug build N0702 is a warning (7.3): the catalog the compiler writes holds the format string as the
missing translation, with the state `new` (9.7), so the app shows the format string (the text of the source
locale) there until the translation comes. A release build refuses the project. A translation, and each plural
variation below, holds the placeholders of the format string:

- **Placeholders.** A translation is read from its start. `%%` is a literal `%`. Any other `%` starts a
  placeholder: `%`, then a position or nothing, then a kind. A position is a decimal number from 1, with no
  leading zero, followed by `$`. A kind is `lld` or `@`. So `%3$lld`, `%1$@`, `%lld` and `%@` are
  placeholders. A `%` that does not start one, as in `%d`, `%s`, `%1$d`, `%5lld` or a lone `%`, is N1207.
  So is a translation that writes some placeholders with a position and some without. A placeholder
  written without a position has as its position its place among the placeholders, counted from 1.
- **Rule: placeholders match.** Each placeholder of a translation has the position and the kind of a
  placeholder of the format string; one that does not is N1207. Each position of the format string appears
  in the translation at least once, and may appear more than once; a translation that leaves one out is
  N0703 (0.1 §11). So `%1$lld of %1$lld` is not a translation of `%1$lld of %2$lld left`.

Each of these errors has the span of the literal.

**Plural forms.** A literal gives one text. A language that needs other forms for some numbers, such as
"1 item" beside "2 items", gets them from the catalog: the project's catalog MAY give a derived key plural
variations in the source locale, and the compiler keeps them (9.7). Each variation MUST have the format
string's placeholders (N0703, N1207). Write the literal in the form most numbers take: `"{count} items"`.

Note: a key changes whenever its text does, a typo fix included. Each other locale then needs a translation of
the new key before a release build passes, and N0702 names that key; a debug build shows the format string
(the text of the source locale) meanwhile. Two equal texts in one declaration share one key, and so one
translation. A key is derived, never written, so a text has one spelling (P1); a later revision may let a
literal name its own key.

#### 8.7.4 Rule: no credential in a string

0.1 refuses a string of a definition file that looks like a credential (N0116, 0.1 §2), but it names the
kinds of credential without a test, and it does not read the catalog. This section gives the test and the
two places it is applied: the source, at step 3 of 8.1, and the IR, at step 5 of 8.1 and at load (11.10).
The test reads strings that hold text, and leaves names alone: a name, such as a long state name or a
derived key (8.7.3), can look like a token. The source writes almost every name without quotes, so there
the test reads nearly every string literal.

**Pieces.** The test applies LooksLikeCredential to each **piece** of a string: each of its text runs, cut
at each `/` in a URL place.

- A **text run** of a string literal is the text between two neighbouring interpolations or ends of its
  value (4.11.4): the text segments there, joined in order. A literal with no interpolation has one text
  run, its whole value. An interpolation names a value, so it is never read. A string value of the IR has
  one text run, its whole value, except in a link's `url` and a deep link's pattern, where each `{name}`
  stands where the source had an interpolation.
- A **URL place** is a backend's `baseURL`, a link's `url`, a deep link's pattern or an endpoint's `path`,
  in the source and in the IR, and in the IR a socket's `path` too. Each segment of a URL's path is a word
  or an id of its own, so each is read on its own. Anywhere else a `/` belongs to its run, as base64 writes
  it.

**In the source.** Every string literal is read, in a text place or not. So is a literal in one of the few
places that take a name as a string literal, such as a backend's `credential`, so that a secret pasted
there is still found. The one exception is a key of a map literal: it lowers to the name of a member (9.5).
A literal with a piece for which LooksLikeCredential returns true is N0116, with the span of the literal,
as an error of step 3 of 8.1. A literal in a text place lowers into the catalog (9.7), which the IR test
does not read, so this is the only test it gets.

**In the IR.** A **definition file** is a file of the bundle that holds the keys `namus`, `kind` and `id`
(0.1 §2): the manifest, a screen, a fragment, a data file, a theme or the settings file. The lock, the
String Catalog and the content files `data/<name>.json` are not definition files, and are not read. In a
definition file the test reads every string value except a name. A string value, or a part of one, is a
**name** when it is:

1. in a place where 0.1 takes a name of 0.1 §2 (an identifier, a qualified name, a component type, a type
   name, a string key or a state path), a type (0.1 §3), a locale, or the name of a file of the bundle.
   Such places are a file's `id`, a node's `type`, the `string` of words, a `bind`, the `path` of
   `state.set`, a reference to a screen, a source or an endpoint, `strings.locales`, `strings.table` and
   a source's `static`. A backend's `credential` is the one exception: 0.1 takes an identifier there, but
   it is read, because a secret is most likely pasted there, and the source test reads the same string;
2. a value of an enumeration, or a word of a closed list of 0.1, such as a `kind`, a `method` or a
   `placement`: the case's name or the word. A string is a value of an enumeration when its type is one.
   As a value written as it is, its type is that of its place, such as a `surface`, a property that the
   vocabulary types as an enumeration, the `initial` of a state of an enumeration type, or an element of a
   list of such values. As a string literal in a formula, its type is the one the typing of 0.1 §4 gives
   it, from its operator or from the type its place takes: so it is a case's name as an operand of `==` or
   `!=` whose other operand has an enumeration type or an optional enumeration type, as a branch of `? :`
   when the whole has either, as the right operand of `??` when the whole has an enumeration type, and as
   the value of `contains(xs, v)` when `xs` is a list of an enumeration type;
3. the text of a formula outside its string literals. The value of a string literal in a formula is one
   piece, unless 2 makes it a name;
4. the settings file's `signedBy`, a public key.

The keys of JSON objects are names too. Every other string value is read: for one, a value of type
`string` or `id` of a property, a state or a setting, such as an atom's `systemImage`; a string in the
value of a component token (11.10); a host of `images.hosts`; a tab's `systemImage`; a fixed value of a
`query`; and the URL places. A string value with a piece for which LooksLikeCredential returns true is
N0116, with a pointer to the value. Telling a case's name from text needs the types, so a runtime makes
this test with the checks of step 5 of 11.4.

Note: the source test reads more than the IR test: a literal that lowers to a name, such as the id of a
theme, is read only in the source. Each string value that lowering writes and that is not a name is made
of pieces the source test read; or is a number, a duration or a date, which holds no small letter. So for a
project that passes step 3, step 5 finds N0116 only in a resource file, which the compiler copies as it is
(9.1), and reports it there, with a pointer (8.12).

```
LooksLikeCredential(s):
  1. If s holds `bearer` followed by U+0020 (SPACE), each letter of `bearer` in either case, return true.
  2. If s holds `-----BEGIN` or `PRIVATE KEY`, return true.
  3. For each run r of s, a longest sequence of the characters `A`..`Z`, `a`..`z`, `0`..`9`, `+`, `/`, `=`,
     `_`, `-` and `.`:
     a. If r starts with `eyJ`, holds more than 30 characters, and has exactly three non-empty parts when cut
        at each `.`, return true: a JSON Web Token. Empty parts are not counted.
     b. If r holds at least 16 characters and starts with one of `sk_live_`, `sk_test_`, `rk_live_`, `ghp_`,
        `gho_`, `ghs_`, `ghu_`, `github_pat_`, `glpat-`, `xoxb-`, `xoxp-`, `xoxa-`, `AKIA`, `ASIA`, `AIza` or
        `sk-`, return true.
     c. If HighEntropy(r), return true.
  4. Return false.

HighEntropy(r):
  1. Let c be r without its `.` characters, and N the number of characters in c.
  2. If N is less than 32, or c holds no capital letter, no small letter or no digit, return false.
  3. For each distinct character x of c, let n(x) be the number of times x occurs in c.
  4. Return whether H is at least 4, where H = log2(N) − (1/N) × Σ n(x) × log2(n(x)) is the entropy of c in
     bits per character. Compare exactly: H is at least 4 when N^N ≥ 16^N × Π n(x)^n(x).
```

- Characters are Unicode scalar values, and each count counts them.
- The test can refuse a string that holds no credential. Such a string needs other words, or a shorter
  name:
  - `the bearer of this card`, which step 1 reads as a bearer token;
  - a run of 32 or more characters, with capital and small letters and digits, such as a long name written
    in text, or a web address outside a URL place;
  - a long name written as a string literal, such as a backend's `credential`.

  A name that is not written as a string literal, such as a state's name, is never read.

Counter-example:

```
screen Token() {
  Text("Bearer abcdefghijklmnop")
}
```

N0116 at line 2, column 8. Write no secret in the source: a backend's `credential` names one that the host
supplies (8.8.1).

### 8.8 Declarations

Each property table below gives a property's name, the values it takes, and whether it is required. A
property that is not in its table is N0402, with the span of the property's name. A required one that is
missing is N0403, with the span of the declaration's or entry's name. A property given twice is N1104, with
the span of the second one's name. "Constant" means a constant of 8.5.7. Each value is checked by
CheckValue (8.9.2).

#### 8.8.1 The manifest

| Property | Value | Required |
|---|---|---|
| `edition` | the integer literal `1` | yes |
| `sourceLocale` | a string literal: the locale the source's text literals are written in | yes |
| `locales` | a list of string literals that holds `sourceLocale` | no; when left out, `[sourceLocale]` |
| `stringTable` | a string literal: the name of the catalog | no; when left out, the app's name |
| `theme` | a string literal: the id of a theme file | yes |
| `themeChoices` | a list of string literals: theme ids | no |
| `root` | a call, with no arguments, of a screen with no parameters | either `root` or `tab` entries |
| `imageHosts` | a list of string literals | no |
| `settings` | a string literal: the id of the settings file | no |

**The smallest app.** An app writes `edition`, `sourceLocale`, `theme`, and `root` or `tab` entries. A
property that the table gives a value for when it is left out takes that value, and is checked as if it
were written there, with the span of the app's name: an app whose name has more than 32 characters is not a
`stringTable` (8.12), so it writes one. `edition` and `sourceLocale` have no default: a default edition
would change what old files mean (2.5), and a default locale would guess the author's language. `theme` has
none either: the theme sets every colour, font and size (1.7), and IR 0.1 requires one. The catalog file may
be left out (8.7.3). So the smallest app is three files.

Example: the smallest app. `app.nms`:

```
app Hello {
  edition: 1
  root: Home()
  sourceLocale: "en"
  theme: "plain"
}
```

`Home.nms`:

```
screen Home() {
  Text("Hello")
}
```

`themes/plain.namus.json`, a theme file of the 0.1 format (0.1 §1):

```
{ "brand": { "accent": "#1F5FBF" }, "family": "solid", "id": "plain", "kind": "theme", "namus": "0.1" }
```

**Rule: an edition.** A manifest with no `edition` is N1101, with the span of the app's name. An `edition`
other than `1` is N1102, with the span of the value. There is no default (2.5).

Counter-example: `app.nms`.

```
app Corpus {
  locales: ["en"]
  root: Home()
  sourceLocale: "en"
  stringTable: "Corpus"
  theme: "plain"
}
```

N1101 at line 1, column 5. Write `edition: 1` in the manifest.

**Rule: one navigation.** A manifest has exactly one of a `root` property and `tab` entries. Both are N1109,
with the span of the first token of whichever comes second: the name `root`, or the word `tab` of the first
`tab` entry. Neither is N0403, with the span of the app's name.

**Rule: the source locale is listed.** `locales` holds the value of `sourceLocale`: the catalog keeps the
source's text under that locale (9.7), and the app shows only the locales it lists. A `locales` that does
not hold it is N0109, with the span of the `locales` list literal, as an error of step 3 of 8.1. The IR
has no such rule, so only the compiler applies it. Since `sourceLocale` is in `locales`, step 5 checks its
form there (8.12).

Counter-example: `app.nms`.

```
app Corpus {
  edition: 1
  locales: ["fr"]
  root: Home()
  sourceLocale: "en"
  stringTable: "Corpus"
  theme: "plain"
}
```

N0109 at line 3, column 12. Write `locales: ["en", "fr"]`.

**Members.** `needs` lists the capabilities the project uses, by their 0.1 names, such as `api.send`,
`link.open`, `share.show`, `permission.request` or a registered capability's name. A name given twice is
N0109, with the span of the second: the list lowers to `capabilities`, whose elements differ (11.10), and the
rule is the same in the source and in the IR (7.7). Each part of a name is an Identifier (5.10), so it
already has the form of a part of 0.1 §2's qualified name, and `needs Camera` is N1030 at `Camera`. A name
of more than four parts is N0109, and more than 128 names is N0110, both found at step 5 (8.12). A `state`
holds app state; `persist state` keeps it between runs (0.1 §6).

**Entries.**

| Entry | Its name | Properties |
|---|---|---|
| `tab` | an Identifier, the tab's id | `title` (text, required), `systemImage` (string literal, required), `root` (as the manifest's `root`, required), `badge` (an `integer?` expression, no), `role` (`TabRole`, no) |
| `backend` | an Identifier | `baseURL` (string literal, required), `route` (`Route`, required), `credential` (string literal: a name the host supplies, no), `writeBudget` (`WriteBudget(…)` of constants, no), `allowsSensitive` (bool literal, no; `false` when left out) |
| `link` | an Identifier | `url` (string literal whose interpolations name its parameters, required), `params` (a map literal from string literals to `LinkParameter` cases, required when `url` has an interpolation), `opens` (`LinkDestination`, no; 0.1's default when left out) |
| `deepLink` | a string literal: the URL pattern, whose interpolations name the screen's parameters | `screen` (a screen's name, written without arguments, required), `confirm` (text, no) |

Two entries of one word with the same name are N0318. A map literal is allowed only where a table gives a
map, as `params` does. A backend's `route` has no default: it says how the backend's requests travel (11.6,
rule 10), a privacy choice the author makes once, as a mark is (8.6).

#### 8.8.2 Screens

| Property | Value | Required |
|---|---|---|
| `title` | text | no |
| `titleDisplay` | `TitleDisplay` | no |
| `search` | `Search(text: $s, prompt: …)`, with `s` a `string` state of the screen | no |
| `componentTokens` | chapter 10's (D44) | |

- Parameters are value parameters with a mark (8.6). A screen's parameter has no default in M1.
- `on` handlers take the screen's events: `appear`, `disappear` and `refresh` (N0411 for another, N1104 for a
  second handler of one event).
- An `alert` holds the properties `title` (text, required), `message` (text, no) and `style` (`AlertStyle`,
  no; `.alert` when left out), then one or more buttons. A button has a title, an optional `role` and an
  optional block of action statements (8.11). An alert with no button is N0403, with the span of its name,
  as an error of step 3 of 8.1: lowering would leave out its `buttons` (9.1), which 0.1 requires.
  More than four buttons is N0110, a count that step 5 finds (8.12).
- A screen has a root view (5.4). The root view and `bottom` each hold one view, and a screen with no root
  view is N0403 (8.10.2). Each view statement of `toolbar` is a `ToolbarItem(placement: …) { … }` call
  holding one view; any other is N1107.

Counter-example: a screen with no root view.

```
screen Blank() {
  state count: integer plain = 0
}
```

N0403 at line 1, column 8. Give it a root view, such as `Text("{count}")`.

#### 8.8.3 Components

In M1 a component has value parameters with marks, and one view statement: its root view. It has no other
members; each other member is chapter 10's. A component may call atoms and other components; how deeply they
nest, and that they form no cycle, is checked as 0.1 checks fragments (N0603, N0604).

**Level.** A component's level is computed, never written. A component whose root view calls no component
has level 1. Any other component has one more than the highest level of the components called anywhere in
its root view. Calls form no cycle (N0603), so every component has a level. The level is not a diagnostic,
no rule reads it, and it does not reach the IR. This document defines no output that lists a project's
components, so how a tool shows the level is outside it.

#### 8.8.4 Records and enumerations

- A record's fields have marks (8.6) and are told apart by name: a field given twice is N0318, with the span
  of the second one's name. A field's type is any M1 type other than `loadable` and `text` (N0401).
- An enumeration's cases are told apart by name: a case given twice is N0318, with the span of the second
  one's name. The IR has the same rule, with the same code (11.10). A case with a payload is chapter 10's.

**Rule: fields and cases.** A record has 1 to 64 fields, and an enumeration has 1 to 64 cases, as the 0.1
shapes bound them (11.10). A record or an enumeration with fewer or more is N0110, with the span of its
name, as an error of step 3 of 8.1. Every field and case written counts, a case with a payload (D9)
included, and the rule applies to a record or an enumeration with type parameters (D8) too. So an
enumeration whose one case is `case done(code: integer)` has one case, and its first error is the N1901
of D9, at the case's `(`.

Counter-example: `kinds.nms`.

```
enum Kind {}
```

N0110 at line 1, column 6. Give it at least one case, such as `case general`.

#### 8.8.5 Endpoints

An endpoint says where data comes from. Its parameters and its result type have marks.

| Property | Value | Required |
|---|---|---|
| `backend` | a backend entry, as an implicit member such as `.api` | exactly one of `backend`, `provider`, `socket` and `bundled` |
| `provider` | a string literal: the name of a data provider in the vocabulary | |
| `socket` | a backend entry, as an implicit member | |
| `bundled` | a string literal `n`: the bundled content file `data/n.json` | |
| `method` | `Method` | with `backend`, yes; otherwise not allowed |
| `path` | a string literal of `/`-separated segments; an interpolation is a whole segment and names a parameter | with `backend` or `socket`, yes; otherwise not allowed |
| `query` | a map literal from string literals to string literals, or to an interpolation that names a parameter | no; only with `backend` |
| `body` | a map literal from string literals to parameter names | no; only with `backend` |
| `cache` | `Cache(…)` (8.5.1) | no; only on a source endpoint |
| `pageSize` | constant `integer`, from 1 to 500 | no; only on a source endpoint |
| `maxResponseBytes` | constant `integer`, from 1,024 to 8,388,608: the 8 MB of 0.1 §16, with 1 MB = 1,048,576 bytes | no; only with `backend` |
| `isIdempotent` | `bool` literal | no; only with `backend` |
| `timeout` | constant `duration`, more than 0s | no; only with `backend` |

- Two of `backend`, `provider`, `socket` and `bundled` are N1109, with the span of the second one's name. A
  property that its row does not allow on the endpoint is N1109 too, at its name: lowering has no place for
  it (9.5.4), so it would do nothing (P2). So `cache` on a `.post` endpoint and `query` on a `bundled` one
  are N1109.
- An endpoint with `.get`, a `provider`, a `socket` or `bundled` is a **source endpoint**: a `source` may
  read it. An endpoint with `backend` and any method is called from an action (8.11.2); a provider, socket
  or bundled endpoint is not.
- **Bundled content.** `bundled: "offers"` reads the resource file `data/offers.json` of the project (8.3),
  which lowering copies into the bundle as it is (9.1). The name is written without `.json`; its form is in
  8.12. The IR calls such a source `static` (9.5.4); the property is named `bundled` because `static` is a
  reserved word (4.10.3). When a `source` reads the endpoint, step 5 of 8.1 holds the file to the rules of
  static content (11.10): a project without the file is N0303, with the span of the string literal, and an
  error in the file itself is reported in that file, with a pointer (8.12). An endpoint that no `source`
  reads is not lowered (9.5.4), so its file is not looked for.
- In `path`, `query` and `body`, a name that is not a parameter is N0407, with the parameters as candidates.
- The segments of a path are the parts between its `/` characters, so `""` is one empty segment, and
  `"posts/"` ends with an empty one. A segment that is empty, `.` or `..`, or that mixes an interpolation
  with other text, is N0109, with the span of the literal. A socket's `path` has no interpolation (N0109).
- **Rule: values within bounds.** The parameters and the values of an endpoint are held to the bounds of 8.12,
  with the codes and spans it gives, as errors of step 3 of 8.1, whether or not they are lowered: a
  `cache` and a `pageSize` are lowered only into the source of an endpoint that a `source` reads, and a
  provider, socket or bundled endpoint only when one reads it (9.5.4). So a `pageSize`, a
  `maxResponseBytes`, a `timeout` or a cache's `maxAge` outside the bounds above is N0110, with the span of
  the value: no limit is zero (P5). The IR has the same rules (11.10).

#### 8.8.6 Sources

`source x = lib.e(args)` gives the screen a source named `x`. Its type is `loadable<T>`, with `T` the
endpoint's result type without its mark.

- The value is a call of a source endpoint (8.8.5) with labelled arguments (8.9.2). A call of any other kind
  is N1107.
- The type may be written: `source x: loadable<T> = lib.e(args)`. A written type MUST be that type: another
  is N0401, with the span of the type. It carries no mark (8.6, N0902). The formatter removes it (6.2).
- A source is **sensitive** when its endpoint's result is marked `sensitive`, and only then. Lowering writes
  that mark into the source (9.5.4).
- The arguments are formulas the screen computes. When a value they read changes, the source asks again,
  once they hold still (11.6, rule 8). So `source results = catalog.search(query: query)` follows the
  `query` state that a search field changes.

**Rule: a source that sends a sensitive value reads a sensitive result.** When an argument of the call is
sensitive, the endpoint's result MUST be marked `sensitive`. Otherwise each sensitive argument is N0505,
with the span of its expression. By the table of 8.6, the result of a request that sent a sensitive value is
sensitive whatever its mark. This rule makes the mark say so, so every source whose values are sensitive is
a marked one, and the IR carries it.

Counter-example: two files. `reviews.nms`:

```
endpoint rate(stars: integer plain) -> integer plain {
  backend: .api
  method: .post
  path: "ratings"
  body: ["stars": stars]
}
```

`Feed.nms`:

```
screen Feed() {
  source posts = reviews.rate(stars: 5)

  Text("Feed")
}
```

N1107 in `Feed.nms` at line 2, column 18. A source reads; a `post` endpoint is called from an action. Write
`await reviews.rate(stars: 5)` in an action.

Counter-example: a source that sends a sensitive value and reads a plain result. `app.nms` is the corpus
manifest with a second backend after `api`: `backend vault`, with `allowsSensitive: true`, the `baseURL`
`"https://vault.example.com/v1/"` and `route: .direct`.

`notes.nms`:

```
endpoint tags(noteID: id sensitive) -> list<string> plain {
  backend: .vault
  method: .get
  path: "notes/{noteID}/tags"
}
```

`Note.nms`:

```
screen Note(noteID: id sensitive) {
  source tags = notes.tags(noteID: noteID)

  Text("Note")
}
```

N0505 in `Note.nms` at line 2, column 36. The tags answer a request that sent the sensitive id, so they are
sensitive (8.6), and the mark says so. Write `-> list<string> sensitive`.

Note: an argument that an endpoint's `path` or `query` holds travels in the request's URL. So a sensitive one
may reach the logs of the backend, and of the servers in front of it, as well as the code that answers the
request. A backend's `allowsSensitive: true` accepts that too.

### 8.9 Calls, arguments and modifiers

#### 8.9.1 What a TypeName call is

A TypeName followed by arguments or a block is a call. What it means depends on its place.

| Place | The TypeName names | Meaning |
|---|---|---|
| a view statement | an atom or a component | draws it (8.10) |
| the argument of `navigate.push` or `navigate.present` | a screen or a native screen | the screen to show, with its arguments |
| the manifest's or a tab's `root` | a screen | the first screen |
| a deep link's `screen`, written without arguments | a screen | the screen the link opens |
| the argument of the `fallback` modifier | an atom or a component | what is drawn instead (0.1 §7) |
| a property whose table names a built-in record | that record | builds the record |

- A native screen is named by its 0.1 identifier with the first letter made upper case: the native screen
  `scanner` is called `Scanner(…)`.
- A TypeName in a place this table does not list, or one that names a kind the row does not take, is
  N1107: a screen drawn as a view, a component given to `navigate.push`, a record built in a view. Building
  a record of the project in an expression is chapter 10's.
- A TypeName that names nothing is N0311 in a view, N0301 where a screen is expected, and N0312 elsewhere.

Counter-example: a screen drawn as a view.

```
screen Loop() {
  Loop()
}
```

N1107 at line 2, column 3. Show a screen with `navigate.push(…)` from an action (8.11.2), or draw a component.

#### 8.9.2 Rule: arguments match parameters

A callee has a list of parameters, each **positional** (written without a label) or **labelled**, and each
required or optional:

| Callee | Positional parameters | Labelled parameters, in order |
|---|---|---|
| an atom | the one property the vocabulary marks, if any | its other properties, in the vocabulary's order |
| a component, a screen, a native screen, an endpoint, a capability, a built-in record | none | its parameters, in declared order |
| a built-in function | all, as 8.5.6 lists them | none |
| a built-in effect | as 8.11.2 lists them | as 8.11.2 lists them |

```
CheckArguments(call, callee):
  1. Let P be the callee's positional parameters and L its labelled parameters.
  2. For each argument a of the call, from the left:
     a. If a has no label:
        i. If an argument before a has a label, raise N1105 at a.
        ii. If every parameter of P is taken by an argument before a, raise N0409 at a.
        iii. Let p be the first parameter of P not taken by an argument before a.
     b. If a has a label:
        i. If the callee has no parameter with the label, raise N0402 at the label for an atom or a
           component, and N0414 otherwise, with the labels of L as candidates.
        ii. If an argument before a has the same label, raise N1104 at the label.
        iii. Let p be the parameter with the label.
        iv. If p is in P, or p comes before the parameter of a labelled argument before a, raise N1105 at a.
     c. Let problem be CheckValue(a, p). If problem is not none, raise it.
  3. If a required parameter has no argument, raise N0403 at the call's `)`, or at the callee's name if the
     call has no parentheses.
  4. Return.

CheckValue(a, p):
  1. If p has type `binding T`:
     a. If a's value is not a binding reference, return N0416 at the value.
     b. If the reference does not name a state, return N0405 at the reference.
     c. If the state's type is not T, return N0401 at the reference.
     d. Return none.
  2. If a's value is a binding reference, return N0401 at it.
  3. If p takes a constant and a's value is not a constant (8.5.7), return N0415 at the value.
  4. If a's value is not accepted as p's type (8.5.4), return the code 8.5 gives, at the value.
  5. Return none.
```

The steps find problems from left to right, so the first problem they raise is the one whose span comes
first. A compiler that reports every error goes on after each one, as 2.3 allows.

CheckValue gives at most one diagnostic for a value: that of the first step that fails, even where a later
step would fail too. The same steps check the value of a property (8.8), with p the property, and the
initial value of a `state`, with p taking a constant of the state's type.

A positional parameter is never given with a label, and labelled arguments are always in declared order. So
every call has one spelling.

**An event is not an argument.** When step 2.b.i raises N0402 for a label that is `action`, or that starts
with `on` and an upper-case letter, such as `onClick`, the message also says that a call's events are
handled in its block, `Button("Save") { on tap { save() } }`, and names the events the callee reports.

Counter-example: an event passed as an argument.

```
screen Notes() {
  state saved: bool plain = false

  action save() {
    saved = true
  }

  Button("Save", onClick: save)
}
```

N0402 at line 8, column 18. The message says that the events of `Button` are handled in its block. Write
`Button("Save") { on tap { save() } }`.

Counter-example: a label before the positional argument.

```
screen Hello() {
  Text(role: .title, "Hello")
}
```

N1105 at line 2, column 22. Write `Text("Hello", role: .title)`.

#### 8.9.3 Modifiers

A modifier names one key of the node its call lowers to. The modifiers of M1 are the node keys of 0.1 §7,
other than `concealed` (10.3) and `componentTokens` (D44). Each row gives the arguments, which of them take a constant (8.5.7), and the
key and value it lowers to (9.6):

| Modifier | Arguments | Constant | Lowers to |
|---|---|---|---|
| `a11y` | labelled, each optional, at least one: `label`, `hint` and `value` (text); `hidden`, `isHeader` and `combine` (`bool`); `sortPriority` (`integer`, from -100 to 100) | `hidden`, `isHeader`, `combine`, `sortPriority` | `a11y`: an object with one key per argument, each Value(argument, its type) |
| `componentTokens` | chapter 10's (D44) | | |
| `disabled` | one `bool` | no | `modifiers.disabled`: Value(argument, `bool`) |
| `fallback` | one view call (8.9.1) | | `fallback`: Node(the call, none) |
| `frame` | labelled, each optional, at least one: `width` and `height` (`Sizing`), then `alignment` (`FrameAlignment`) | yes | `modifiers.frame`: an object with one key per argument, each the case's name |
| `id` | one string literal that is an identifier | yes | `id`: its value |
| `legibilityScrim` | one `ScrimEdge` | yes | `modifiers.legibilityScrim`: the case's name |
| `padding` | one `Spacing`; then, optionally, `edges`: a list literal of 1 to 6 different `PaddingEdge` cases | yes | `modifiers.padding`: the case's name; with `edges`, `{"amount": the case's name, "edges": the edges' names, in order}` |
| `privacySensitive` | one `bool` | yes | `modifiers.privacySensitive`: the value |
| `skeleton` | one `bool` | no | `modifiers.skeleton`: Value(argument, `bool`) |
| `surface` | one `SurfaceRole` | no | `modifiers.surface`: Value(argument, `SurfaceRole`): the case's name, or a formula |

- An argument written "one" is positional; every other argument is labelled, in the order of its row (8.9.2).
- A modifier given no argument where its row asks for at least one is N0403, with the span of its `)`.
- **Rule: values within bounds.** A `sortPriority` outside -100 to 100 is N0110. An `edges` list with no
  element or more than 6 is N0110, and one that holds a case twice is N0109; a list that breaks both is
  N0110. An `id` that is not an identifier (0.1 §2) is N0109. These are rules of the IR (11.10), so step 5
  finds them (8.12), with the span of the argument's value.
- **Rule: modifiers are keyed.** A call holds each modifier at most once: a second one with the same name is
  N1104, at its name. The order they are written in has no effect: a runtime applies them in one order
  (11.6, rule 7), and the formatter prints them in that order (6.6).
- A modifier that is not in the table is N1108, with the table's names as candidates, `componentTokens`
  included.
- The arguments follow the argument rule (8.9.2).
- The vocabulary adds no modifier, and no modifier sets a colour, a font, a size or a radius (1.7).

Counter-example:

```
screen Pad() {
  Text("Hello")
    .padding(.small)
    .padding(.large)
}
```

N1104 at line 4, column 6. Keep one: `.padding(.large)`.

Counter-example: a sort priority out of bounds.

```
screen Heading() {
  Text("Shop")
    .a11y(isHeader: true, sortPriority: 101)
}
```

N0110 at line 3, column 41. Write a `sortPriority` from -100 to 100.

### 8.10 Views

#### 8.10.1 Calls in a view

- A call of an atom draws it. Its block's view statements fill the atom's content: its children if the
  vocabulary says it takes children, otherwise its `content` slot (N0412 if it has neither).
- `slot name { … }` fills the atom's slot `name` (N0410 for a slot it does not have). A slot fill with
  payload names is chapter 10's.
- `on event { … }` handles an event of the atom (N0411 for one it does not report). Its block holds action
  statements (8.11). A second handler of one event is N1104.
- **Rule: a name for VoiceOver.** A call of an atom that the vocabulary says needs a name for VoiceOver gets
  one from the property the vocabulary names for it, from the `label` of its `a11y` modifier, or by
  `hidden: true` in that modifier (0.1 §7). A property or a `label` whose value is the empty string literal
  `""`, alone or as `verbatim("")`, gives no name. A call that gets no name is N0608, with the span of its
  callee, as an error of step 3 of 8.1. `verbatim("")` is never valid itself: `verbatim(s)` holds 1 to 200
  characters, so it is N0110 at step 5 (8.12), wherever no N0608 is reported first.
- A call of a component draws its root view with the arguments given (0.1 §6, fragments). A block, slot
  fills or handlers on a component call are chapter 10's.
- An action or an effect where a view goes, as in `Button("Save") { save() }`, is N1053 or N1052 (5.6):
  it runs from an `on` handler.

Counter-example: an atom that gets no name for VoiceOver. `RatingSymbol` takes its name from its `a11y`
modifier only (12.3).

```
screen Stars() {
  RatingSymbol(fill: 1)
}
```

N0608 at line 2, column 3. Write `RatingSymbol(fill: 1).a11y(label: "One star")`.

#### 8.10.2 One view

These places hold one view: the root view of a screen or a component, a slot fill, the block of a `for`,
`bottom` and the block of a `ToolbarItem`. After lowering (9.6), the statements there MUST give exactly one
node. More than one is chapter 10's (D25). None is N0403, with the span of the place's opening `{`, or of the
declaration's name for a screen or a component with no root view.

An arm of a `match` over a source holds one view, or is `{}`. An arm that is `{}` draws nothing in its
cases, and changes how its `match` lowers (9.6, step 4). An arm with statements that give no node is N0403,
with the span of the arm's `=>`, and one whose statements give more than one node is chapter 10's.

A `match` over a source with no `{}` arm lowers to one node (9.6, step 4a). Any other `match` gives a node for
each arm that draws. So where one view goes, such a `match` with more than one arm that draws is D25: put it
inside a container, such as `VStack`.

#### 8.10.3 `if`

The condition is a `bool` (N0401). The block draws while the condition is true. An `else` block draws while
it is false. While it is unavailable at run time (0.1 §4), neither draws: a view fails closed. An
`else if` chain is read as nested `if` statements.

#### 8.10.4 `for`

In `for e, i in xs key k { … }`:

- `xs` is a `list<T>` (N0401). `e` is a `T`, and the optional `i` an `integer`, from 0.
- `k` gives each element its key. It is an `id`, a `string` or an `integer` (N0401), read with `e` bound.
  Two elements with the same key are a run-time matter, as in 0.1.
- In M1 the IR names a row's element by `e` itself and its position by the 0.1 name `index` (9.6). So `e`
  MUST NOT be one of the 0.1 root names `data`, `error`, `index`, `it`, `params`, `result` and `screen`, and
  inside a nested `for` an expression MUST NOT read the position name of an enclosing `for`. Each is chapter
  10's.

#### 8.10.5 `match`

The value matched is a source, or a value of an enumeration type (N0401 for another type).

- Each pattern `.c` names a case of the value's type (N0407, with the cases as candidates).
- **Rule: every case once.** Every case is matched by exactly one arm. A case no arm matches is N1202 at
  `match`, and the message lists the cases left. A case already matched by an arm above, an arm after
  `case _`, and `case _` when every case is already matched, are N1203 at the pattern.
- **Open enumerations.** A `match` over a value of an open enumeration (G8) MUST end with `case _`, even when
  every case is matched: N1202 at `match` otherwise. There, `case _` is never N1203, because it matches the
  cases a later revision or vocabulary adds.
- For a source of type `loadable<T>`: `.loaded(v)` names its value, a `T`; `.failed(e)` names its error
  (8.5.1), whose `kind` is an `ErrorKind`; `.loading` and `.empty` take no name. In an arm of one pattern,
  `.loaded` and `.failed` take one name or none, and a name the arm does not read is N1110 (8.4.5). An arm
  with several patterns names nothing: a name there, or more than one name, is N0409, with the span of the
  pattern.
- An enumeration case of M1 has no payload, so its pattern takes no name (N0409).

Counter-example: two files. `sizes.nms`:

```
enum Size {
  case small
  case large
}
```

`Shirt.nms`:

```
screen Shirt(size: Size plain) {
  match size {
    case .small => Text("Small")
  }
}
```

N1202 in `Shirt.nms` at line 2, column 3. The message names `.large`. Add `case .large => Text("Large")`.

### 8.11 Actions

#### 8.11.1 Where action statements are

Action statements are the blocks of `action` members, of `on` handlers (of a screen or of an atom call) and
of alert buttons. In M1 an `action` has no parameters (chapter 10). An action runs another one by calling it
by name, `addToCart()`, with no arguments (chapter 10).

#### 8.11.2 Effects

An effect is one of the built-in effects below, a call of an endpoint with a `backend`, or a call of a
capability in the vocabulary. An effect that **finishes later** may fail, and has a result.

| Effect | Arguments | Finishes later | Result |
|---|---|---|---|
| `x = e` (8.11.3) | | no | |
| `state.reset(x)` | a state | no | |
| `navigate.push(S(…))` | a screen call (8.9.1) | no | |
| `navigate.present(S(…), style: …)` | a screen call; `style`, a `PresentStyle` | no | |
| `navigate.back()`, `navigate.dismiss()` | none | no | |
| `navigate.tab(t)` | a tab, as an implicit member such as `.home` | no | |
| `alert.show(a)` | an alert of the screen | no | |
| `theme.choose(t)` | a string literal: a theme id in `themeChoices` | no | |
| an action, `a()` | none | no | |
| `data.reload(s)`, `data.loadMore(s)` | a source of the screen | yes | none |
| `lib.e(…)`, an endpoint with a `backend` | its parameters | yes | the endpoint's result |
| `link.open(l, …)` | a link, as an implicit member; then the link's parameters, labelled | yes | none |
| `share.show(text: …)`, `share.show(link: l, …)` | a `string`; or a link and its parameters | yes | none |
| `permission.request(p)` | a `Permission` case, as an implicit member such as `.camera` | yes | `bool`: whether it was granted |
| a capability, `c.name(…)` | its parameters, labelled | yes | its declared result |

- **Rule: effects only in actions.** An effect is called only as an action statement: on its own, as the
  value of `let n = await …`, or as the right side of an assignment it is the whole of. An effect
  anywhere else, such as inside an expression or a view's argument, is N1205 at the callee. A call of a
  built-in function as a statement does nothing, and is N1107.
- **Rule: `await` says it waits.** An effect that finishes later is written `await E`. One that finishes at
  once, and an action call, are written without `await`. Either mistake is N1206 at the callee, and so is
  `try` without `await`. `try await E` is read as `await E` (6.2). `try?` is chapter 10's.
- The capabilities a project uses MUST be in `needs`, and each needs the trigger 0.1 §8 gives it: the four
  built-in ones run only from a person's own action (N0501, N0504; 8.12).
- **A permission is named.** The argument of `permission.request` takes a constant (8.5.7), since IR 0.1
  names the permission and takes no formula there (9.8). So a `? :` of two cases there is N0415, and a
  string literal, the spelling of 0.1, is N0401.

Counter-example: waiting on an effect that finishes at once.

```
screen Back() {
  Button("Back") { on tap { await navigate.back() } }
}
```

N1206 at line 2, column 35. Write `navigate.back()` without `await`.

#### 8.11.3 Statements

| Statement | In M1 |
|---|---|
| `x = e` | `x` is a state of the screen, or `app.x` a state of the manifest. A field of a state is chapter 10's; anything else is N1204. `e` is accepted as the state's type (N0401). |
| a call | an effect of 8.11.2 or an action call |
| `if c { … }` | `c` is a `bool` (N0401). See the rule below. |
| `await E`, `let n = await E` | the shapes below |
| `do { … } catch n { … } finally { … }` | the shapes below; the name `n` and `finally` are optional |
| `else` after an `if`; `for`, `match`, `return`, and `let` of an expression | chapter 10's |

**Rule: a block runs whole.** In M1 the IR has no block `if` in an action: lowering repeats the condition on
each action the block lowers to (9.8), and each copy is read just before its action runs. So the block runs
whole only if its condition cannot change between its first action and its last. Two things could change it,
and both are chapter 10's:

1. a write, by an action of the block other than the last, to a state that the condition reads, directly or
   through the actions it runs, its `then`, `catch` and `finally` included (D33);
2. time passing within the block: a statement after a statement that waits (D43). A statement **waits**
   when it is a `do`, a call of an action that waits, or an `if` whose block holds a statement that waits.
   An action **waits** when its list holds an effect that finishes later, directly or through the actions it
   runs. While a list waits, `env`, sources, settings and state that other lists write may change.

Between two actions of a list that do not wait, nothing but the list's own writes changes a value (11.6).

**Rule: the shapes of an effect that finishes later.** An effect that finishes later is written in one of two
shapes. Any other place is chapter 10's.

1. **At the top level** of the block of an `action`, an `on` handler or an alert button: `await E` or
   `let n = await E`. The statements after it, to the end of that block, run only if `E` succeeds. If
   it fails, the action ends and the runtime shows its own words (0.1 §8).
2. **In a `do` block**: the block's statements before the first effect that finishes later; that effect,
   `await E` or `let n = await E`; then statements in which every effect that finishes later is in a
   nested `do` with a `catch`. If `E` fails, the `catch` block runs, with its name, if it has one, bound to the
   error, whose `kind` is an `ErrorKind`. The `finally` block runs after either. A `do` block with no effect
   that finishes later is chapter 10's (D32), and so is an empty `catch` block (D42): 0.1 runs no empty list,
   so the runtime would show its own words for a failure the source seems to handle.

`n` has the effect's result type. IR 0.1 has one name for a result and one for an error (9.2): a read of
`n` lowers to `result`, and a read of the name of a `catch` lowers to `error`. An action gives its result
only to its own `then` list, and its error only to its own `catch` list (9.8, 11.6 rule 6). So in M1 an
expression MUST NOT read a result name where `result` is another effect's: after a later effect that
finishes later at the top level of the same block, or, at any depth, in the statements after the effect of
a `do` nested in the name's scope, which lower into that effect's `then`. And it MUST NOT read the name of
a `catch`, at any depth, in the `catch` block of a `do` nested in that `catch` block. Each such read is D35.
Elsewhere in a nested `do` the name reads the value it names: a result name before the nested effect and in
the nested `catch` and `finally` blocks, and a catch name before the nested effect, after it and in the
nested `finally` block. An effect in a nested `do` is not later for the statements after that `do`, or
after the `if` that holds it: they lower into the same list as the name, which still reads the same
result.

**Rule: no empty block.** The block of an `action`, of an `on` handler, of an alert button, of an action
`if` and of a `finally` holds at least one statement. An empty one does nothing, and lowering would leave
out its list (9.1), so it is N0403, with the span of its `{`. An alert button that does nothing is written
with no block. An empty `do` block holds no effect, so it is D32, and an empty `catch` block is D42.

**Rule: lists nest at most 4 deep.** A block lowers to a list of the IR (9.8), and IR lists nest at most 4
deep, counted as 11.10 says. The list of an `action`, an `on` handler or an alert button is at depth 1. An
effect that finishes later puts the statements after it into its `then` list, and a `do` puts its `catch`
block, its `finally` block and the statements after its effect into lists one level deeper than the list
that holds the effect. A call of an action runs that action's own list, from depth 1. A statement that
lowers into a list deeper than 4 is N0606, with the span of its first token, at step 5. So after four
effects in a row that finish later, nothing follows in that block: call an action for the rest.

Counter-example: assigning to a parameter.

```
screen Counter(start: integer plain) {
  action reset() {
    start = 0
  }

  Text("{start}")
}
```

N1204 at line 3, column 5. Only state can be assigned: keep the value in a `state` and write that.

Counter-example: a handler that does nothing.

```
screen Later() {
  Button("Later") {
    on tap {}
  }
}
```

N0403 at line 3, column 12. Leave the handler out, or give it a statement.

Counter-example: a statement after four effects in a row. `app.nms` is the corpus manifest with
`needs permission.request` added, and `Ask.nms` is:

```
screen Ask() {
  state asked: bool plain = false

  action ask() {
    await permission.request(.camera)
    await permission.request(.microphone)
    await permission.request(.location)
    await permission.request(.contacts)
    asked = true
  }

  Button("Ask") { on tap { ask() } }
}
```

N0606 in `Ask.nms` at line 9, column 5. The assignment lowers into the `then` list of the fourth request, at
depth 5. Write the last two requests and `asked = true` in an action of their own, and call it after the
second request: a called action's list starts at depth 1.

### 8.12 The rules of the IR

After lowering, the compiler checks the bundle with every rule of the 0.1 format that applies to a project:
sections 2 to 16 of the 0.1 format, with the vocabulary and the limits of 0.1 §16. This is the same check a
runtime makes at load (11.4). So a source project is valid only if the IR it lowers to is valid, and the
rules are written once.

The compiler reports such an error with the code the 0.1 rule gives, and with a span in the source:

| Codes | Span |
|---|---|
| N0103 | the first token of the innermost source construct that gave an object or a list inside 48 others; of several, the first in the order of 7.4 |
| N0104 | the name of the declaration whose file is too large; for a library file, its first token; for the catalog, the manifest's `stringTable` value, or the app's name when it is left out |
| N0105, N0109, N0110, N0111 | the literal or expression that gave the value; for a count, as below |
| N0118 | the expression; for a condition that lowering built from the enclosing `if` statements and `match` arms (9.6), the part the innermost of them adds: the condition of an `if`, or the patterns of an arm, from the first to the last |
| N0203 | the app's name |
| N0301 to N0316 | the name; for a missing `bundled` file, the string literal (8.8.5) |
| N0317 | the argument of the second `id` modifier |
| N0401 to N0417 | the expression or argument |
| N0501, N0504 | the callee of the effect call |
| N0503 | the name in `needs` |
| N0505, N0506 | the expression whose value flows, or that reads the remote value |
| N0507 | the `persist` keyword |
| N0601, N0609 | the screen's name |
| N0602 | of the action calls in the cycle, the one whose span comes first |
| N0603, N0604 | the component call |
| N0605 | the name of the screen or the manifest |
| N0606 | the first token of the first statement that lowers into a list nested too deep (8.11.3) |
| N0607 | the deep link's pattern |
| N0608 | the callee of the view call |
| N0702, N0703 | the string literal |
| any other code | the innermost source construct that gave the IR value at the rule's pointer |

- **Bounds.** Many bounds of the IR are stated only by its shapes (11.1) and by 0.1 §16. The second table
  below lists every bound that a source can break, with its code, and a source that breaks one is refused
  at this step. A value that breaks both a bound and a form, or a list that breaks its count and holds an
  element twice, is N0110 only. Unless the row says otherwise, the span is:
  - for a number, a length or a form: the literal or expression that gave the value;
  - for a count of items that come from one literal, a list or a map literal included: that literal, as
    for the hosts of `imageHosts`, the segments of a path or the interpolations of a text;
  - for too many other items: the first token of the innermost source construct that gave the first item
    past the bound, with the items in the order of 7.4, such as the word `tab` of a seventh tab;
  - for too few other items: the name of the declaration or entry that holds them, such as the app's name
    for a manifest with one tab;
  - for an item given twice: the second one; or, when the items come from one list or map literal, that
    literal, as for a locale given twice in `locales`.
- An error in a resource file is reported in that file, with a pointer. N0116 is found at this step only
  there (8.7.4).
- An N01 or N02 error in a file the compiler wrote is a defect of the compiler, not of the project, except
  the codes of the two tables of this section.

**The bounds a source can break.** A bound that no source can break, such as the form of a derived key or of
an id that must name a file, is not listed. A row that names a section has its bound stated there. Some
bounds are found at step 3 of 8.1, not at this step:

- those on the parameters and the values of an endpoint (8.8.5), and on the fields and cases of 8.8.4;
- a name given twice in `needs`, and a `locales` that does not hold `sourceLocale` (8.8.1);
- an alert with no button (8.8.2);
- a string literal where an `id` or an `id?` is expected (8.5.4);
- a `SurfaceRole` or `Permission` case that IR 0.1 does not carry (8.5.1).

The span of each diagnostic is as the list above gives it, or, for a code with a row in the first table, as
that row gives it. In this table and the forms it states, a **letter** is an ASCII letter, `A` to `Z` or `a`
to `z`; a **small letter** is `a` to `z`; a **capital** is `A` to `Z`; and a **digit** is `0` to `9`. A
**host** is two or more labels joined by `.`, each of 1 to 63 small letters, digits and `-`, with no `-` first
or last. **URL text** is one or more letters, digits, `.`, `_`, `~` and `-`, not only `.`.

| What the source writes | Bound | Code |
|---|---|---|
| `locales` | 1 to 64 locales, none twice, `sourceLocale` among them (8.8.1) | N0110; N0109 for one twice or for no `sourceLocale` |
| a locale | 2 or 3 small letters; then, optionally, `-` and a script of a capital and 3 small letters; then, optionally, `-` and a region of 2 capitals: `en`, `hi-IN`, `zh-Hant-TW` | N0109 |
| `stringTable` | a capital letter, then at most 31 letters and digits | N0109 |
| `themeChoices` | at most 8, none twice | N0110; N0109 |
| `tab` entries | 2 to 6 | N0110 |
| a tab's `systemImage` | 1 to 6 runs of small letters and digits, joined by `.` | N0109 |
| the manifest's `state` members | at most 128 | N0110 |
| `needs` | at most 128 names; each a qualified name of 0.1 §2, of 1 to 4 parts; none twice (8.8.1) | N0110; N0109 for a name of more than 4 parts or one twice |
| `backend` entries | at most 16 | N0110 |
| a backend's `baseURL` | at most 512 characters: `https://`, a host, optionally `:` and 1 to 5 digits, then any number of `/` and URL text, then `/` | N0110; N0109 |
| a backend's `credential` | an identifier (0.1 §2) | N0109 |
| a backend's `writeBudget` | 8.5.1 | N0110 |
| `imageHosts` | at most 16 hosts, none twice | N0110; N0109 |
| `link` entries, `deepLink` entries | at most 64 of each | N0110 |
| a link's `params` | at most 4 keys, each an identifier | N0110; N0109 |
| a link's `url` | at most 512 characters: `https://`, a host, then any number of parts, each a `/` and then either URL text or one interpolation that fills the whole part, then an optional `/`; so `/item-{id}` is N0109 | N0110; N0109 |
| a deep link's pattern | at most 200 characters: a small letter and at most 31 small letters, digits, `+`, `.` and `-`; then `://`; then letters, digits, `/`, `.`, `_`, `-` and interpolations | N0110; N0109 |
| in one library file: the endpoints with a `backend`; the source endpoints a `source` reads; the `type` and `enum` declarations together, since both lower into one `types` map, and so the own types of one declaration file | at most 64; 64; 64 | N0110 |
| the endpoints with a `backend` in the project | at most 256 | N0110 |
| the fields of a `type`, the cases of an `enum` | 8.8.4 | N0110 |
| an endpoint's `path` | 1 to 8 segments (8.8.5); a fixed one is URL text of at most 64 characters | N0110; N0109 |
| a socket's `path` | at most 8 segments, each URL text of at most 64 characters | N0110; N0109 |
| an endpoint's `query` | at most 16 keys, each URL text of at most 64 characters; a fixed value of at most 256 characters | N0110; N0109 |
| an endpoint's `body` | at most 32 keys, each an identifier | N0110; N0109 |
| `pageSize`, `maxResponseBytes`, `timeout`, a cache's `maxAge` | 8.8.5 | N0110 |
| an endpoint's `bundled` | a small letter, then at most 47 letters, digits and `-`; so `"offers.json"` is N0109 | N0109 |
| the screens of the project | at most 300 | N0110 |
| the parameters of a screen, a component or an endpoint | at most 16 | N0110 |
| in one screen: `state` members; `source` members; `alert` members; `action` members; view statements of `toolbar` | at most 64; 16; 16; 32; 6 | N0110 |
| an alert's buttons | at most 4 (8.8.2) | N0110 |
| a state's refinement and the values written to the state | 8.5.3 | N0109; N0110; N0417 |
| a string literal where an `id` or an `id?` is expected | 8.5.4 | N0401 |
| in one atom call: its arguments; its `on` handlers; the slots it fills (below) | at most 32; 8; 8 | N0110 |
| the arguments of a capability call | at most 16 | N0110 |
| the children of a node | at most 200 | N0110 |
| the interpolations of a text | at most 8 | N0110 |
| `verbatim(s)` | 1 to 200 characters | N0110 |
| a constant list literal | at most 64 elements | N0110 |
| the `id`, `padding` and `a11y` modifiers | 8.9.3 | N0109; N0110 |
| a `SurfaceRole` case | one that IR 0.1 carries: one of the nine of 8.5.1, `outgoingBubble` or `incomingBubble` | N0111 |
| a `Permission` case | one that IR 0.1 carries: `notifications`, `location`, `camera`, `microphone`, `contacts` or `bluetooth` | N0111 |
| the actions of one list | at most 32 | N0110 |
| lists inside lists | 8.11.3 | N0606 |
| an expression that lowers to a formula | 11.10 | N0118 |
| the nodes of a screen, with its components inserted; the nodes of the app | at most 2,000; 50,000 | N0605 |
| components inside components | 8.8.3 | N0603; N0604 |
| a file of the bundle | at most 524,288 bytes; the catalog, at most 2,097,152 | N0104 |
| the bundle | at most 500 files and 4,194,304 bytes | N0203 |
| objects and lists inside one another, in a file | at most 48 deep, the outermost included | N0103 |

**The slots of an atom call.** An atom call fills one slot for each `slot` fill in its block, and the
`content` slot when the view statements of its block fill it (8.10.1). When the atom takes children, those
statements are its children and fill no slot. The construct that gives `content` is the first of those
statements: when `content` is the first slot past the bound, in the order of 7.4, the span is that
statement's first token.

Counter-example: a sensitive value written to plain state.

```
screen Notes() {
  state draft: string sensitive = ""
  state copy: string plain = ""

  action keep() {
    copy = draft
  }

  Text(copy)
}
```

N0505 at line 6, column 12. Write `state copy: string sensitive = ""`.

Counter-example: a capability from an event that is not a person's action. `app.nms` is the corpus
manifest with `needs share.show` added, and `Share.nms` is:

```
screen Share() {
  state headline: string plain = ""

  on appear {
    await share.show(text: headline)
  }

  Text(headline)
}
```

N0504 in `Share.nms` at line 5, column 11. Run it from a person's action:
`Button("Share") { on tap { await share.show(text: headline) } }`.

### 8.13 Static diagnostics

| Code | Name | Kind | Span | What is wrong, and the fix |
|---|---|---|---|---|
| N0901 | markRequired | static | the type, without a refinement | Add `plain` or `sensitive` after the type. |
| N0902 | markNotTaken | static | the mark | This place takes the sensitivity of what it reads. Remove the mark. |
| N1101 | missingEdition | static | the app's name | The manifest has no `edition`. Add `edition: 1`. |
| N1102 | unsupportedEdition | static | the value | This compiler implements edition 1 only. |
| N1103 | shadowedName | static | the new name | The name hides another one visible here. Rename one of them. |
| N1104 | givenTwice | static | the second one's name or label | A property, argument label, modifier or event handler is given twice. Remove one. |
| N1105 | argumentOrder | static | the argument | Write the unlabelled argument first, then labelled ones in declared order. A positional parameter takes no label. |
| N1106 | stringKeyCollision | static | the second literal | Two texts derive one key. Change one of the texts. |
| N1107 | wrongCallee | static | the callee | What is called does not fit here, such as a screen drawn as a view or a POST endpoint read as a source. |
| N1108 | unknownModifier | static | the modifier's name | No such modifier. The message names the nearest. |
| N1109 | exclusiveProperties | static | the first token of the second property or entry; for a property its endpoint does not take (8.8.5), its name | Two properties or entries exclude each other, or a property does nothing on this endpoint. Keep one, or remove it. |
| N1110 | unreadName | static | the name | Nothing reads this name. Leave it out: `case .loaded =>`, `} catch {`, `for e in xs key k`, `await E`. A warning in a debug build (7.3). |
| N1201 | interpolationNotText | static | the first `{` | Interpolation makes words, so it belongs in text. Choose between words with `if`, or pass the value. |
| N1202 | missingCase | static | the `match` keyword | Not every case is matched, or a match over an open enumeration has no `case _`. Add an arm for each case the message lists, or `case _`. |
| N1203 | unreachableCase | static | the pattern | An arm above already matches this case. Remove it. |
| N1204 | notAssignable | static | the left side | Only state can be assigned. |
| N1205 | effectOutsideAction | static | the callee | An effect runs only as an action statement. Move it into an action. |
| N1206 | awaitMismatch | static | the callee | Write `await` for an effect that finishes later, and only for one. `try` alone marks nothing. |
| N1207 | placeholderMismatch | static | the string literal | A translation has a placeholder at a position, or of a kind, that the text does not have; a `%` that starts no placeholder; or placeholders both with and without a position (8.7.3). Fix the translation in the catalog. |
| N1208 | untranslatedWords | static | the argument's value | These words reach a text place through a `string` parameter, so no locale translates them. Choose the words in the component or the screen that receives them, with an enumeration parameter, or pass the value they are built from (8.7.1). |

Every code in this table is an error, except N1110 in a debug build (7.3).

## 9. Lowering to the IR

Lowering turns a project that passed steps 1 to 3 of 8.1 into an IR bundle: the files of the 0.1 format.
This chapter defines every byte of it, so two conforming compilers write the same bundle for the same
project and vocabulary (2.3).

### 9.1 The bundle

| File | Written from |
|---|---|
| `app.namus.json` | the manifest (9.5.1) |
| `screens/<id>.namus.json` | each screen (9.5.2) |
| `fragments/<id>.namus.json` | each component (9.5.3) |
| `data/<id>.namus.json` | each library file that declares something, and each declaration file with own types (9.5.4) |
| `themes/<id>.namus.json`, the settings file, `data/<name>.json` | the resource files, copied byte for byte |
| `<stringTable>.xcstrings` | the project's catalog, with the derived keys (9.7) |
| `namus.lock.json` | the lock (9.9) |

- **Ids.** The id of a declaration named by a TypeName is that name with its first letter made lower case:
  `screen Product` is `screens/product.namus.json`, with the id `product`, and `app Shop` has the id
  `shop`. The id of a library file is its base name, and the id of the data file of a declaration file's
  own types is the id of its screen or component. The folder a source file is in plays no part (8.3).
- **Bytes.** Every JSON file the compiler writes is canonical JSON (11.3), except the resource files: those
  it copies byte for byte, as the author wrote them.
- **Shapes.** Every definition file holds the keys `namus` (`"0.1"`), `kind` and `id` (0.1 §2); the canonical
  form sorts them among the other keys. A key whose value this chapter says is left out is not written at
  all. The compiler writes no `$comment`.
- **Empty collections.** A key that a table of this chapter fills with one item or one key for each of some
  things, such as declarations, members, parameters, fields, entries, arguments, statements, cases or
  buttons, is left out when there are none. A value written by Literal
  (9.4), such as the initial value `[]` of a list state, is always written, and so is the `cache` of a
  source (9.5.4), `{}` included.
- Source files and `fixtures/` are not written into the bundle.

### 9.2 Names

A name in an expression lowers to a path of the 0.1 formula language (0.1 §4):

| The source name is | The formula path |
|---|---|
| a parameter `p` of a screen or a component | `params.p` |
| a `state` `s` of a screen | `screen.s` |
| a `state` `s` of the manifest: `app.s`, or `s` inside `app.nms` | `app.s` |
| `x.isRefreshing`, `x.hasMore`, for a source `x` | `data.x.isRefreshing`, `data.x.hasMore` |
| the payload name of `.loaded` in a `match` over the source `x` | `data.x.value` |
| the payload name of `.failed` in a `match` over the source `x` | `data.x.error` |
| `settings.k`, `env.k` | `settings.k`, `env.k` |
| the element name `e` of a `for` | `e` |
| the position name of a `for` | `index` |
| a lambda's parameter | `it` |
| the result name of `let n = await …` | `result` |
| the name of `catch` | `error` |

A field access `.f` or an index `[i]` that is not part of a row above is written after what it follows, by
Formula (9.3).

### 9.3 Formulas

```
Formula(e):
  1. If e is a name, or a path that a row of 9.2 lowers whole, such as `app.s`, `env.k` or
     `x.hasMore`, return the formula path 9.2 gives it.
  2. If e is a literal or an implicit member, return FormulaLiteral(e).
  3. If e is a parenthesised expression (x), return Formula(x).
  4. If e is a field access x.f, return Operand(x, 10, left), ".", f.
  5. If e is an index x[i], return Operand(x, 10, left), "[", Formula(i), "]".
  6. If e is a call of a built-in function, return its name, "(", the arguments joined by ", ", and ")".
     An argument that is a lambda is written as Formula of its body. Every other argument is written as
     Formula of it.
  7. If e is a prefix operation, return the operator, then Operand(x, 9, right) for its operand x.
  8. If e is a binary operation l op r of level p (5.9), return Operand(l, p, left), " ", op, " ",
     Operand(r, p, right).
  9. Otherwise e is c ? a : b. Return Operand(c, 1, left), " ? ", Operand(a, 1, left), " : ",
     Operand(b, 1, left).

Operand(x, p, side):
  1. If x is a parenthesised expression (y), return Operand(y, p, side).
  2. Let q be the level of x: 1 for a conditional; the operator's level (5.9) for a binary operation; 9
     for a prefix operation; 10 for anything else.
  3. If q < p, or q = p and side is right, or q = p and p is 1, 5 or 6, return "(", Formula(x), ")".
  4. Return Formula(x).

FormulaLiteral(e):
  1. If e is an integer or decimal literal, return its digits, with its point, as written.
  2. If e is a string literal, return "'", its value with each "\" written "\\" and each "'" written
     "\'", and "'".
  3. If e is an implicit member .c, return FormulaLiteral of the string literal "c".
  4. Otherwise e is true, false or null. Return it.
```

- The text has one space on each side of a binary operator and around `?` and `:`, a comma and one space
  between arguments, and no other space.
- Parentheses in the source group what they hold, and are not copied: Operand reads through them and
  writes the parentheses the levels need. So `a && (b || c)` keeps its parentheses, `!(a || b)` keeps
  them, and `(a && b) || c` is written `a && b || c`.
- Formula relies on 0.1 reading a formula as 11.10 says: by the levels of 5.9, which are those of 0.1 §4,
  with the operators of one level grouped to the left, a conditional grouped to the right, and a field
  access or an index allowed after any value. So `x - y - z` is written as it is, `x - (y - z)` keeps its
  parentheses, `a ?? b ?? c`, which groups to the right in the source (5.9), is written `a ?? (b ?? c)`,
  and `(a ?? b).title` keeps its parentheses.
- A string literal in a formula has no interpolation (8.7.2). A duration literal never reaches a formula: a
  formula has no duration literal, so an expression with one that is not a constant is chapter 10's (D39).
  Nor does a list or a map literal: a formula has none, so such a literal is D38.
- The limits of a formula (0.1 §16), counted as 11.10 says, apply to the text this algorithm writes: an
  expression whose formula is past one is N0118 (8.12).

### 9.4 Values

A value in a property, an argument, a state's initial value or an action's key lowers by its expected type.
Where a table of this chapter writes Value(e) without a type, T is the type of the parameter, property or
field that e is given to.

```
Value(e, T):
  1. If T is text, return Text(e) (9.7).
  2. If e is a binding reference, return {"bind": the path of its state (9.2)}.
  3. If e is a constant (8.5.7), return Literal(e, T).
  4. Return {"=": Formula(e)}.

Literal(e, T):
  1. If e is null, true or false, return it. If T is an optional type U?, let T be U.
  2. If e is an integer literal, with or without "-": if T is decimal, return a JSON string of its
     digits, with its "-"; otherwise return the JSON number of its value.
  3. If e is a decimal literal, with or without "-": if T is number, return the JSON number of its value;
     otherwise return a JSON string of the literal as written.
  4. If e is a string literal, return a JSON string of its value.
  5. If e is an implicit member .c, return the JSON string "c".
  6. If e is a duration literal, let s be its value in whole seconds. If s is 0, return the JSON string
     "PT0S". Otherwise return the JSON string "PT", then ⌊s / 3600⌋ and "H" unless it is 0, then
     ⌊s / 60⌋ mod 60 and "M" unless it is 0, then s mod 60 and "S" unless it is 0, each number in decimal
     without leading zeros.
  7. If e is money(a, c), return {"amount": Literal(a, decimal), "currency": the value of c}.
  8. If e is date(s), return the JSON string of the value of s.
  9. Otherwise e is a list literal. Return a JSON array of Literal(x, U) for each element x, where U is the
     element type of T.
```

So `money(12.50, "EUR")` lowers to `{"amount": "12.50", "currency": "EUR"}` and `money(1200, "JPY")` to
`{"amount": "1200", "currency": "JPY"}`, as 0.1 §3 writes money; `5m` to `"PT5M"`; and `90s` to
`"PT1M30S"`. The longest duration literal, 35,999,999 seconds (4.11.3), lowers to `"PT9999H59M59S"`,
which 0.1 reads.

### 9.5 Declarations

#### 9.5.1 The manifest

`app.namus.json` has the kind `app` and the id of the app's name.

| 0.1 key | Value |
|---|---|
| `minimumRenderer` | `"0.1"` |
| `strings` | `{"table": stringTable, "locales": locales}`, with the values 8.8.1 gives those left out |
| `theme` | `{"default": theme, "choices": themeChoices}`; `choices` left out when `themeChoices` is |
| `navigation` | `{"stack": {"root": the id of root's screen}}`, or `{"tabs": [...]}` with one object per `tab` entry, in source order |
| `state` | one key per `state`, by name: State(s) below |
| `capabilities` | the names of every `needs`, in source order; left out when there are none |
| `backends` | one key per `backend` entry, by name |
| `images` | `{"hosts": imageHosts}`; left out when `imageHosts` is |
| `links` | one key per `link` entry, by name |
| `deepLinks` | one object per `deepLink` entry, in source order |
| `settings` | `settings`; left out when it is |

An empty map or list is left out (9.1). The objects of the entries:

| Entry | Object |
|---|---|
| `tab` | `id`: its name; `title`: Text(title); `systemImage`; `root`: the id of the screen; `badge`: `{"=": Formula(badge)}`, if given; `role`: `"search"`, if given |
| `backend` | `baseURL`; `route`: the case's name; `credential`, if given; `writeBudget`: `{"burst": …, "refillPerSecond": …}`, if given; `allowsSensitive`: `true`, only when it is true |
| `link` | `url`: the url's text, each interpolation written `{name}`; `params`: one key per parameter, with `"id"` or `"string"`; `opens`: the case's name, if given |
| `deepLink` | `pattern`: the pattern's text, each interpolation written `{name}`; `screen`: the id of the screen; `confirm`: Text(confirm), if given |

```
State(s):
  1. Let o be {"type": TypeText(s's type), "initial": Literal(s's initial value, s's type)}.
  2. If s has `in a...b`, set o.range to [Literal(a, number), Literal(b, number)]: 0.1 §6 writes a range
     as two JSON numbers, for a `decimal` state too.
  3. If s has `max n`, set o.maxLength to n.
  4. If s's mark is sensitive, set o.sensitive to true.
  5. If s is a persist state, set o.persist to true.
  6. Return o.
```

`TypeText(T)` is the 0.1 text of a type: a built-in type by its name, a record or enumeration by its name,
`list<U>` as `list<` TypeText(U) `>`, and `U?` as TypeText(U) followed by `?`. A mark is never part of it.

#### 9.5.2 Screens

`screens/<id>.namus.json` has the kind `screen`.

| 0.1 key | Value |
|---|---|
| `title` | Text(title), if given |
| `titleDisplay` | the case's name, if given |
| `params` | one key per parameter: TypeText of its type |
| `state` | one key per `state`: State(s) |
| `data` | one key per `source x`: `{"source": "<library id>.<endpoint>", "with": {label: Value(argument)}}`; `with` left out when the call has no arguments |
| `on` | one key per `on` handler: Actions(its block, none) (9.8) |
| `actions` | one key per `action`: Actions(its block, none) |
| `alerts` | one key per `alert`: `title`, `message` and `style` as given (Text for the first two), and `buttons`: one object per button, in order, with `title`: Text(its title), `role` if given, and `do`: Actions(its block, none) if it has one |
| `toolbar` | one object per `ToolbarItem`, in order: `{"placement": …, "item": the node of its block}` |
| `search` | `{"text": the bind of its `text`, "prompt": Text(prompt)}`, if given |
| `body` | the node of the root view (9.6) |
| `bottomBar` | the node of `bottom`, if given |

#### 9.5.3 Components

`fragments/<id>.namus.json` has the kind `fragment`, `params` as a screen's, and `body`: the node of the
component's root view.

#### 9.5.4 Library files and own types

`data/<id>.namus.json` has the kind `data`. The table gives its keys for a library file. A declaration file
with own types writes a data file that holds only `types`, from its own types, with the id of its screen or
component: the own types of `SignIn.nms` go to `data/signIn.namus.json`.

| 0.1 key | Value |
|---|---|
| `types` | one key per `type`: one key per field, TypeText of its type, or `{"type": TypeText, "sensitive": true}` for a sensitive field; and one key per `enum`: `{"enum": [its cases, in order]}` |
| `endpoints` | one key per endpoint with a `backend`: the object below |
| `sources` | one key per source endpoint (8.8.5) that a `source` member of the project reads, with the endpoint's name: the object below |

An endpoint with a `backend` lowers to: `backend`: the entry's name; `method`: the case's name in capitals
(`"GET"`); `path`: a list with one item per segment, a string for a fixed segment and `{"param": p}` for an
interpolation; `params`: one key per parameter, TypeText of its type; `query` and `body` as given, each
interpolation or parameter name written `{"param": p}`; `response`: TypeText of the result type;
`sensitive`: `true` when the result is marked `sensitive` and `false` when it is marked `plain` (8.6); and
`maxResponseBytes`, `isIdempotent` and `timeout` (as Literal gives a duration) as given. Every result has a
mark (N0901), so `sensitive` is always written; 0.1 §9 treats an endpoint without it as returning personal
data to `api.send`.

A source endpoint's source holds one of these, then `cache`, `pageSize` and `sensitive`:

| The endpoint has | The source holds |
|---|---|
| `backend` with `.get` | `endpoint`: the endpoint's name |
| `provider` | `provider`: the provider's name |
| `socket` | `socket`: `{"backend": …, "path": the path as a list of strings, "message": TypeText of the result type}` |
| `bundled: "n"` | `static`: the name of the file in `data`, `n.json`; and `staticType`: TypeText of the result type |

`cache` is written when the endpoint has one: an object with one key per argument of `Cache(…)`, `maxAge` as
Literal gives a duration and `storage` the case's name, so `Cache()` gives `{}`. `sensitive` is `true` when
the result is marked `sensitive`, and left out otherwise.

### 9.6 Views

A view statement lowers to a list of nodes. `cond` is the condition the enclosing `if` statements and
`match` arms set, or none.

```
Nodes(s, cond):
  1. If s is a call of an atom or of a component, return a list of one node, Node(s, cond).
  2. If s is `if c { A } else { B }`, return the Nodes of each statement of A with And(cond, c), then
     the Nodes of each statement of B with And(cond, Not(c)), joined in order. An `else if` is an `if`
     inside the else block; an `if` with no `else` has an empty B.
  3. If s is `for e, i in xs key k { V }`, return a list of one node: "type" "ForEach"; "if" as Node
     step 1 sets it; "props" {"items": {"=": Formula(xs)}, "key": {"=": Formula(k)}, "as": "e"}; and
     "slots" {"content": One(V)}.
  4. If s is a `match` over the source x:
     a. If no arm is `{}`, return a list of one node: "type" "DataPhase"; "if" as Node step 1 sets it;
        "props" {"data": "x"}; and "slots" with the keys "loading", "loaded", "empty" and "failed", each
        One of the statements of the arm that matches that case.
     b. Otherwise, lower s as step 5 does, with the phase of x in place of v: the test of a case `.c` is
        the expression `P == "c"`, where P is the formula path `data.x.phase`, a path that only lowering
        writes. So `case .loaded(p) => V` gives the nodes of V with the condition
        `data.x.phase == 'loaded'`, under which 0.1 §4 proves `data.x.value` present, and an arm `{}`
        gives no node. For an arm `.failed(e)` that names its payload, the test is
        `P == "failed" && E != null`, where E is the formula path `data.x.error`, so that 0.1 §4 proves
        `data.x.error` present where the arm reads `e`: `e.kind` lowers to `data.x.error.kind`.
  5. Otherwise s is a `match` over a value v of an enumeration. Let out be an empty list. For each arm, in
     order, let m be `v == .c` for an arm of one case `.c`, the `||` of these for an arm of several
     cases, and Not(the `||` of every case the arms above name) for `case _`; append the Nodes of each
     statement of the arm with And(cond, m). Return out.

One(V):
  1. Let ns be the Nodes of each statement of V with no condition, joined in order.
  2. Return the one node of ns. (8.10.2 makes sure there is exactly one.)

Node(s, cond):
  1. Let n be an empty object. If cond is not none, set n.if to {"=": Formula(cond)}.
  2. If s calls an atom A: set n.type to A's name, with its qualifier if it has one, as in
     `app.VideoView`; and for each argument, set n.props[the property's name] to Value(the argument, the
     property's type).
  3. If s calls a component C: set n.type to "Fragment", n.props.fragment to the id of C, and, for each
     argument, n.props[its label] to Value(the argument, the parameter's type).
  4. If the call's block has view statements: if the atom takes children, set n.children to the Nodes of
     each with no condition, joined in order; otherwise set n.slots.content to One(them).
  5. For each slot fill `slot name { V }`, set n.slots[name] to One(V).
  6. For each handler `on event { B }`, set n.on[event] to Actions(B, none) (9.8).
  7. For each modifier, set the key and the value that its row of 8.9.3 gives.
  8. Return n.
```

- `And(a, b)` is `b` when `a` is none, `a` when `b` is none, and the expression `a && b` otherwise.
  `Not(c)` is the expression `!c`. Both build expression trees, so Formula adds the parentheses they need:
  `a && !(b || c)`.
- A key with an empty map or list is left out (9.1).

### 9.7 Text and the catalog

```
Text(e):
  1. If e is a string literal: let args be the Formula of each interpolation's path, in order.
     Return {"string": Key(e), "args": [{"=": arg} for each arg]}, with "args" left out when there
     are none (8.7.3).
  2. If e is verbatim(s), return {"verbatim": the value of s}.
  3. Return {"=": Formula(e)}.
```

The catalog `<stringTable>.xcstrings` the compiler writes is Catalog(c), where c is the project's catalog
read as JSON, or the empty catalog of 8.7.3 when the project has none:

```
Catalog(c):
  1. Set c.sourceLanguage to sourceLocale. If c has no member "strings", set c.strings to {}.
  2. For each derived key k, with its format string f (8.7.3), let u be
     {"stringUnit": {"state": "translated", "value": f}}:
     a. If c.strings has no member k, set c.strings[k] to {"localizations": {sourceLocale: u}}.
     b. Otherwise let e be c.strings[k]. If e.localizations[sourceLocale] has a member "variations" that
        holds "plural", leave it as it is. Otherwise set e.localizations[sourceLocale] to u, adding
        "localizations" to e if e has none.
  3. In a debug build, for each derived key k, with its format string f, and each locale l of locales
     other than sourceLocale: if c.strings[k].localizations has no member l, set it to
     {"stringUnit": {"state": "new", "value": f}} (8.7.3).
  4. Return c.
```

Catalog changes nothing else: every other member of an entry, every other locale, and every key that is not
derived are kept as they are. The file is written as canonical JSON (11.3).

### 9.8 Actions

A block of action statements lowers to a list of 0.1 actions (0.1 §8).

```
Actions(B, cond):
  1. Let out be an empty list.
  2. For each statement s of B, in order:
     a. If s is `x = e`, append Act({"do": "state.set", "path": the path of x, "value": Value(e, the
        state's type)}, cond).
     b. If s is `if c { C }`, append the actions of Actions(C, And(cond, c)).
     c. If s is a call of an effect that finishes at once, append Act(Effect(s), cond).
     d. If s is `await E` or `let n = await E`: let a be Effect(E). (Such a statement is at the top
        level of its block (8.11.3), so cond is none.) If statements follow s in B, set a.then to
        Actions(those statements, none). Append a, and return out.
     e. Otherwise s is `do { D } catch n { C } finally { F }`, with or without the name n and the finally
        block. Let D1 be the statements of D before its effect call E, and D2 those after it. Append the
        actions of Actions(D1, cond). Let a be Act(Effect(E), cond). Set a.catch to Actions(C, none),
        which is never empty (D42); set a.then to Actions(D2, none) and a.finally to Actions(F, none),
        leaving out each that is empty. Append a.
  3. Return out.

Act(a, cond):
  1. If cond is not none, set a.if to {"=": Formula(cond)}.
  2. Return a.
```

An action in `then`, `catch` or `finally` carries no condition of the `if` around its effect: it runs only
after that effect ran. In `then`, the result's name reads as `result` (9.2); in `catch`, the error's name
reads as `error`.

`Effect(s)` gives the 0.1 action of an effect call:

| Call | 0.1 action |
|---|---|
| `state.reset(x)` | `{"do": "state.reset", "path": the path of x}` |
| `navigate.push(S(args))` | `{"do": "navigate.push", "screen": the id of S, "with": {label: Value(arg)}}` |
| `navigate.present(S(args), style: st)` | as `navigate.push`, with `"do": "navigate.present"` and `"style"` |
| `navigate.back()`, `navigate.dismiss()` | `{"do": "navigate.back"}`, `{"do": "navigate.dismiss"}` |
| `navigate.tab(.t)` | `{"do": "navigate.tab", "tab": "t"}` |
| `alert.show(a)` | `{"do": "alert.show", "alert": "a"}` |
| `theme.choose("t")` | `{"do": "theme.choose", "theme": "t"}` |
| `a()`, an action | `{"do": "run", "actions": "a"}` |
| `data.reload(x)`, `data.loadMore(x)` | `{"do": "data.reload", "source": "x"}`, and the same for `data.loadMore` |
| `lib.e(args)` | `{"do": "api.send", "endpoint": "<library id>.e", "with": {label: Value(arg)}}` |
| `link.open(.l, args)` | `{"do": "link.open", "link": "l", "with": {label: Value(arg)}}` |
| `share.show(text: t)` | `{"do": "share.show", "text": Value(t)}` |
| `share.show(link: .l, args)` | `{"do": "share.show", "link": "l", "with": {label: Value(arg)}}` |
| `permission.request(.p)` | `{"do": "permission.request", "permission": "p"}` |
| `c.name(args)`, a capability | `{"do": "c.name", "with": {label: Value(arg)}}` |

`with` is left out when there are no arguments.

### 9.9 The lock

After writing every other file, the compiler writes `namus.lock.json` as 0.1 §12 defines: the kind `lock`,
and `files`, the digest of every file of the bundle but the lock, by its path. The file is canonical JSON
(11.3).

### 9.10 What the bundle depends on

The bundle is a function of the syntax trees of the source files, after the changes of 6.2; of the base names
of the source files; of the bytes of the resource files; and of the vocabulary. Nothing else changes it: not
the time, not the machine, not the order in which files are read, and not the layout of a source file. So
formatting a project never changes its bundle, and a conformance vector can compare the bundle byte for
byte.

### 9.11 Example

The screen `Counter.nms`:

```
screen Counter() {
  state count: integer in 0...9 plain = 0

  action add() {
    if count < 9 {
      count = count + 1
    }
  }

  Button("Added {count}") { on tap { add() } }
}
```

lowers to `screens/counter.namus.json`, shown here with line breaks added:

```json
{
  "actions": {
    "add": [ { "do": "state.set", "if": { "=": "screen.count < 9" }, "path": "screen.count", "value": { "=": "screen.count + 1" } } ]
  },
  "body": {
    "on": { "tap": [ { "actions": "add", "do": "run" } ] },
    "props": { "title": { "args": [ { "=": "screen.count" } ], "string": "counter.te954440d7502" } },
    "type": "Button"
  },
  "id": "counter",
  "kind": "screen",
  "namus": "0.1",
  "state": { "count": { "initial": 0, "range": [0, 9], "type": "integer" } }
}
```

The format string of the button's title is `Added %1$lld`, and its key is `counter.te954440d7502`. The
action keeps the condition `count < 9` in its `if`. The block of that `if` writes `count`, which the
condition reads; 8.11.3 allows it, because the write is the block's last action.

## 10. Constructs whose meaning comes later

The grammar of chapter 5 covers all of version 1.0. This revision defines the meaning of the M1 subset only
(8.2). This chapter lists every other construct, and says what a compiler of this revision does with it.

### 10.1 The diagnostic

| Code | Name | Kind | Span | What is wrong, and the fix |
|---|---|---|---|---|
| N1901 | notYetSupported | static | the construct's first token, unless 10.2 says otherwise | A later revision of this document defines this construct. The message names the construct and its milestone. Write it with the constructs of chapter 8 meanwhile. |

- A compiler of this revision MUST report N1901 for each construct of 10.2, and MUST NOT give such a
  construct a meaning of its own (2.3).
- **Extent.** A construct is what its row names, from its first token, or the token its Span column gives,
  to the last token of that part of the source. Where a row names a part of a declaration, a member, a
  statement or a call, the construct is that part alone, and the rest is checked as usual: for D8, the
  type parameters, from `<` to `>`; for D9, the payload, from `(` to `)`; for D17 and D26, the payload
  names; for D18, the `=` and the default value; for D20 to D24 and D45, the type or the refinement; for
  D29, the parameters or the arguments. So the name and the fields of `type Box<T> { … }` are checked as
  usual. The construct of D25 starts at the statement that gives the second node, and runs to the end of
  its place; the statements before it are checked as usual.
- A name declared inside a construct, such as a type parameter, a parameter of an action or a payload
  name, is visible where the construct would put it. A name that resolves to such a name, or to a
  declaration of 10.2, is N1901 at the name: in `type Box<T> { value: T plain }`, at the `<` and at the
  field's `T`.
- No other static rule is applied inside such a construct, with two exceptions: the value checks of 4.1
  (N1004, N1006, N1008, N1021), which a compiler applies to each token as it reads it, and the credential
  test of 8.7.4 (N0116), since a secret in the source is a secret whether or not its construct has a
  meaning yet. So in `tell("Bearer abcdefghijklmnop")`, a call of an action with an argument (D29), N0116
  and N1901 have the same span, and N0116 comes first (2.3). Lexical and syntax errors inside a construct
  are still reported, since the file must parse, and so are the structure checks of 5.12, such as N1047
  for two imports with the same name (12.1.6).
- A name of 8.4.5 that a construct reads is read: the read counts, though no rule checks it.
- A static rule that compares two constructs, such as N1104 for a modifier given twice, ignores a
  construct of 10.2. So two `.componentTokens(…)` on one call are two N1901, and no N1104. A static rule
  that bounds a count counts it (8.8.4).
- An action whose parameters are a construct (D29) is declared as usual, so a call of it with no
  arguments, such as `add()` for `action add(k: integer plain)`, is not a construct. Holding a call's
  arguments to the parameters compares the call with a construct, so by the rule above it gives no
  diagnostic: the call is accepted, and the project has the N1901 at `k`.
- N1901 counts as an error of step 3 of 8.1.
- The milestones M2, M3 and M4 are those of the reference implementation (1.5). A later revision moves each
  row into chapters 8 and 9.

Note: this document is a draft. Until version 1.0 is final, a later revision may refuse a project that this
revision accepts. From 1.0 on, 2.5 applies.

### 10.2 The constructs

| # | Construct | Grammar | Milestone | Span, if not the first token |
|---|---|---|---|---|
| D1 | `import` | 5.2 | M4 | |
| D2 | `package.nms` and the `package` declaration | 5.3 | M4 | |
| D3 | `public` | 5.3 | M4 | |
| D4 | test files and `test` declarations | 5.3, 5.10 | M3 | |
| D5 | `func` declarations | 5.3, 5.8 | M2 | |
| D6 | `model` declarations | 5.3 | M3 | |
| D7 | `prompt` declarations, with `instructions`, `asks` and `limits` | 5.3, 5.10 | M4 | |
| D8 | type parameters of a record, an enumeration, a component or a function | 5.3, 5.5 | M2 | the `<` |
| D9 | an enumeration case with a payload | 5.3 | M2 | the case's `(` |
| D10 | `derived` | 5.4 | M2 | |
| D11 | `event` | 5.4 | M2 | |
| D12 | in a component: `state`, `source`, `action`, `on` and `alert` | 5.4 | M2 | |
| D13 | `preview` | 5.4 | M3 | |
| D14 | the clauses `uses`, `may`, `must` and `never` | 5.10 | M3 | |
| D15 | `example` | 5.10 | M3 | |
| D16 | `says`, and `gen` regions with their GenHash | 5.10 | M4 | |
| D17 | an `on` handler with payload names | 5.4 | M2 | the `(` |
| D18 | a parameter with a default value | 5.5 | M2 | the `=` |
| D19 | `slot` parameters, and slot placements other than those N1053 refuses | 5.5, 5.6 | M2 | |
| D20 | `binding` in a declared parameter's type | 5.5 | M2 | |
| D21 | a function type | 5.5 | M2 | |
| D22 | the types `map` and `result`, a qualified type name, and type arguments on a declared type | 4.10.5, 5.5 | M2 | the type's first token |
| D23 | a refinement anywhere but on a `state` (8.5.3), and `max` on a `list` | 5.5 | M2 | `in` or `max` |
| D24 | a component parameter of type `text` | 5.5 | M2 | the type |
| D25 | more than one view where one goes (8.10.2) | 5.6 | M2 | the first token of the statement that gives the second node |
| D26 | a slot fill with payload names | 5.6 | M2 | the `(` |
| D27 | a block, a slot fill or a handler on a call of a component | 5.6 | M2 | the `{` |
| D28 | a `for` element named `data`, `error`, `index`, `it`, `params`, `result` or `screen`, and a nested `for` that reads the position name of an enclosing one | 5.8 | M3 | the name |
| D29 | an `action` with parameters, and an action call with arguments | 5.4 | M2 | the first parameter or argument |
| D30 | `else` in an action | 5.7 | M2 | the `else` |
| D31 | `for`, `match`, `return`, and a `let` of an expression, in an action | 5.7, 5.8 | M2 | |
| D32 | an effect that finishes later outside the shapes of 8.11.3, a `do` with none, and `try?` | 5.7 | M3 | the `try` or `await` that starts the effect call, or the `do` |
| D33 | an action `if` whose block writes, before its last action, a state its condition reads (8.11.3) | 5.7 | M2 | the `if` |
| D34 | assigning a field of a state, such as `cart.count = 1` | 5.7 | M2 | the left side |
| D35 | reading a result name after a later effect that finishes later at the top level of the same block, or after the effect of a `do` nested in its scope; reading the name of a `catch` in the `catch` block of a `do` nested in its block (8.11.3) | 5.7 | M3 | the name |
| D36 | a lambda with two parameters, and a lambda that reads the parameter of an enclosing lambda | 5.9 | M2 | the lambda, or the name read |
| D37 | building a record of the project in an expression, and `.with(…)` | 5.9 | M2 | the TypeName, or the `with` |
| D38 | a map literal outside a property whose table gives a map; a list literal that would be part of a formula (9.3), since a formula has none: one inside an expression that is not a constant, such as `contains(["new", "sale"], tag)`, and the list of a `for` | 5.9 | M2 | the `[` |
| D39 | a duration literal in an expression that is not a constant | 5.9 | M2 | the literal |
| D40 | a string literal whose value holds U+0009, U+000A or U+000D (11.7) | 4.11 | M3 | the literal |
| D41 | named accessibility actions: the label `actions` in `.a11y(…)` | 8.9.3 | M2 | the label |
| D42 | an empty `catch` block: handle the error in it, or leave out the `do` so that the runtime shows its own words (8.11.3) | 5.7 | M3 | the `catch` |
| D43 | in the block of an action `if`, a statement after a statement that waits: a `do`, a call of an action that waits, or an `if` whose block holds one (8.11.3) | 5.7 | M3 | the statement's first token |
| D44 | `componentTokens`, as a modifier or a screen property | 8.8.2, 8.9.3 | M2 | the name |
| D45 | a list of lists or of optional values, such as `list<list<integer>>` or `list<string?>`, wherever a type is written: the form of a type in the 0.1 schemas has no such list (11.1), and IR 1.0 will carry them | 5.5, 8.5.1 | M3 | the type |

### 10.3 What the later revisions define

These topics belong to this chapter until a revision defines them. Each is refused by the rows named, and
each row of 10.2 is in exactly one topic. A topic may also name a need that no row of 10.2 refuses, because
no construct writes it yet, or because a rule of chapter 8 refuses it until then. 1.7 lists these needs, and
what to write meanwhile.

**Order.** The topics are listed in the order the reference implementation builds them (1.5). M2 makes a
component as able as a screen: the composable core comes first, before the contracts, examples and tests
that M3 brings. Until then, 1.5 says what to write in M1 instead.

- **The composable core** (D10 to D12, D17, D19, D20, D24 to D27, D29 to D31, D33, D34, D41, M2): a
  component's content and slots, with slot fills that name a payload; the events a component reports, and
  handlers that name an event's payload; bindings; a component's own state, sources, actions and alerts;
  derived values; text parameters, of components and of screens (a screen's is a need no row refuses: N1208
  until then, 8.7.1); words kept in a state, which a text place shows untranslated until then (8.7.1); a state
  that starts from a parameter or another value that is not a constant, which a component's own state needs
  (N0415 until then, 8.5.7); more than one view where one goes; actions with parameters; every block statement
  of an action: `else`, `for`, `match`, `return`, a `let` of an expression, assigning a field of a state, and
  an `if` whose block writes what its condition reads; and named accessibility actions.
- **Functions and generic code** (D5, D8, D18, D21 to D23, D36 to D38, M2): functions, type parameters and
  their constraint words, default values, function types, the types `map` and `result`, refinements other
  than a state's, lambdas, building records, and map and list literals in formulas.
- **Types and values** (D9, D39, M2; D40, D45, M3): enumeration cases with a payload, a duration in an
  expression that is not a constant, and, with IR 1.0, a string value that holds a tab or a line break and
  a list of lists or of optional values.
- **Component tokens** (D44, M2): how a vocabulary registers the token groups of a component, what a key of
  `componentTokens` names, and which tokens a screen may set while the theme owns colours, fonts, sizes and
  radii (1.7).
- **Models, previews and effects that wait** (D6, D13, D28, D32, D35, D42, D43, M3): models, previews,
  the `for` names that the IR keeps for itself, every shape of an effect that finishes later, `try?`,
  deadlines and cancellation; and two needs that no construct writes yet, a construct that runs when a value
  changes and a value that a screen gives back, since each runs or finishes later and needs that
  cancellation.
- **Contracts, examples and tests** (D4, D14, D15, M3): what `uses`, `may`, `must` and `never` allow, the
  check words of a phrase and the operands each takes; how an example runs on the drawn screen; and the
  steps of a test, such as `render`, `tap` and `advance`.
- **Modules and packages** (D1 to D3, M4): what the string of an `import` names, visibility, the package
  manifest and its `needs`, and what a package may declare.
- **Prompts and generated code** (D7, D16, M4): run-time prompts with their `instructions`, `asks` and
  `limits`; `says`; and `gen` regions: what a GenHash covers, how the drafting tool writes it, and the
  record that holds it.

Two 0.1 forms have no 1.0 source and are not coming back: the `concealed` modifier is N1108 (write `if`),
and `count` with a predicate is N0409 (write `count(filter(xs, x => p))`).

### 10.4 Counter-examples

`else` in an action:

```
screen Light() {
  state isOn: bool plain = false

  action flip() {
    if isOn {
      isOn = false
    } else {
      isOn = true
    }
  }

  Text("Light")
}
```

N1901 at line 7, column 7. Write `isOn = !isOn`.

A refinement on a parameter:

```
screen Page(number: integer in 1...99 plain) {
  Text("{number}")
}
```

N1901 at line 1, column 29. Write `number: integer plain`.

Two views where one goes:

```
screen Two() {
  Text("One")
  Text("Two")
}
```

N1901 at line 3, column 3. Put them in one container, such as a `VStack`.

A function, in `math.nms`:

```
func double(x: integer) -> integer {
  return x * 2
}
```

N1901 at line 1, column 1. Write the formula where its value is needed.

A result read after a later effect. `app.nms` is the corpus manifest with `needs api.send` added, and
`receipts.nms` is:

```
type Receipt {
  count: integer plain
}

endpoint first() -> Receipt plain {
  backend: .api
  method: .post
  path: "first"
}

endpoint second() -> Receipt plain {
  backend: .api
  method: .post
  path: "second"
}
```

`Notes.nms`:

```
screen Notes() {
  state total: integer plain = 0

  action send() {
    let a = await receipts.first()
    await receipts.second()
    total = a.count
  }

  Text("{total}")
}
```

N1901 in `Notes.nms` at line 7, column 13. After `receipts.second()` the IR's `result` is the second receipt,
so `a` can no longer be lowered (D35). Write `total = a.count` before `await receipts.second()`.

## 11. The IR

### 11.1 The 0.1 format is the IR

- The IR of this revision is the Namus format 0.1, defined in [../SPEC.md](../SPEC.md), sections 1 to 17.
  This chapter does not repeat it. A rule this chapter adds binds a conforming runtime, and the bundles a
  conforming compiler writes.
- A compiler of this revision writes IR version `0.1`, so a runtime that implements 0.1 loads its bundles.
- The 0.1 document describes each file in words, and leaves its exact shape to the JSON Schemas published
  with it in [../schema](../schema) (0.1 §1, §16): the keys each object holds and which of them are
  required, the shape and the form of each value, and every count. For these the schemas are normative.
  Where the 0.1 document states a rule that a schema states otherwise, the document wins. The schemas give
  no codes; 0.1 §14 and 11.10 do. 8.12 lists each bound of the schemas and of 0.1 §16 that a source can
  break, with its code.
- The constructs of chapter 10 need IR version 1.0, which a later revision defines. It is not a superset of
  0.1: some 0.1 forms, such as the `DataPhase` node, have no source of their own in 1.0. A bundle of 0.1 is
  brought to 1.0 by a migration (11.2).

### 11.2 Versions

```
IRVersion :: Number `.` Number
Number ::
  - `0`
  - NonZeroDigit Digit{0,2}
```

- Versions are ordered by the first number, then the second, as numbers.
- While the first number is 0, a new version MAY remove or change a form. A migration brings a file of an
  older version up to date, one version at a time, before its shape is checked (0.1 §17).
- From 1.0, a new version of the same first number only adds. A runtime of version 1.y reads a file of
  version 1.x, for every x up to y, with the meaning it had.
- Every IR file states its version in `namus`. A runtime MUST refuse a file of a version newer than the newest
  it implements (N0112), and a file of an older version that no chain of migrations brings up to date
  (N0113).
- `minimumRenderer` in the manifest is the oldest IR version the bundle needs. A compiler of this revision
  writes `"0.1"`. A runtime older than it refuses the bundle (N0209).
- The IR version, the edition and the language version are independent (2.5). In this revision edition 1
  lowers to IR 0.1. A later revision MAY lower edition 1 to a later IR version; that never changes what a
  source file means.

### 11.3 Canonical JSON

- Every JSON file a conforming compiler writes is in the canonical form of RFC 8785, the JSON Canonicalization
  Scheme: UTF-8 with no byte order mark, members sorted by the UTF-16 code units of their names, no white
  space outside strings, each number in the shortest form that reads back as the same double, and strings
  with only the escapes RFC 8785 requires.
- The IR writes a JSON number for an integer, always within ±2^53, which a double carries exactly, and for
  a `number` (9.4), which RFC 8785 writes as the nearest double: the literal `0.1` is written `0.1`, and
  reads back as the same double. A `decimal` is a string, so its digits are kept exactly.
- A runtime reads any strict JSON (0.1 §2). It does not require the canonical form: the lock (11.5) makes sure
  it reads the bytes the compiler wrote.

### 11.4 What a runtime checks before anything draws

A runtime MUST make these checks, in this order, before it draws a screen, runs an action or reads content
for the bundle. A failure refuses the whole bundle: nothing of it is used.

1. **Where it comes from.** A bundle is read only from the app's own signed bundle (0.1 §15). No interface
   of a runtime takes bytes, a file path or a network address as a bundle.
2. **The lock.** Every file is hashed and compared with the lock before any file is parsed (0.1 §12):
   N0205, N0206, N0207, N0208.
3. **Reading.** The bundle is held to its size (N0203). Each file is read as strict JSON and checked
   against its closed shape (0.1 §2, 11.1, 11.10): the N01 codes, but N0116 and the counts across files.
4. **Versions.** 11.2: N0112, N0113, N0209.
5. **The project.** Every rule of 0.1 §3 to §16, with the vocabulary of the running binary and the limits of
   0.1 §16: references (N03), types and properties (N04), capabilities and privacy (N05), navigation and
   structure (N06), words (N07), and static content (N08, 11.10). The credential test of 8.7.4 (N0116) is
   made here, because it needs the types this step computes, and so are the counts across files, such as
   the screens of the bundle or its endpoints (11.10), because they need every file read.

Rules for these checks:

- **Release.** A release build of a runtime checks as release, whatever it is asked; a debug build checks as
  its host asks (0.1 §14, 7.3).
- **What a runtime takes as given.** The declarations of the IR are the author's: `sensitive` on a state, a
  field, a source or an endpoint, a backend's `allowsSensitive`, `capabilities`, `route`, and every other
  choice a definition writes down. A runtime takes them as given; the app's signature and the lock (11.5)
  keep them as the compiler wrote them. Every fact the compiler derived from them, such as a type, a
  sensitivity or a cost, the runtime computes again. IR 0.1 records no such fact. A later IR version that
  records one MUST also be checked by computing it again: a runtime MUST refuse a bundle whose recorded value
  differs from the one it computes, and MUST NOT use a recorded value in place of its own.
- **What only the compiler checks.** A rule that reads what the IR does not carry, such as the marks on
  parameters and the rule for decisions (8.6), binds the compiler alone. So do the sensitive status values of
  a sensitive source (8.6): the IR makes them plain (11.10), so a runtime accepts what they decide and where
  they flow, such as a slot of a `DataPhase` node that writes plain state, or a `state.set` that writes
  `data.x.hasMore` into plain state. So does the rule against words through a `string` parameter (8.7.1): 0.1
  §6 lets a fragment or a screen show a value given to it. So do the types an interpolation may have
  (8.7.2). A bundle whose declarations were changed consistently, such as `sensitive` removed from both a
  source and the state it fills, passes these checks; only the signature and the lock stop it.
- **The running binary's vocabulary.** A bundle that names an atom, a capability, a provider or a native
  screen the binary did not register is refused (N0311, N0502, N0314, N0301).
- **Limits.** The limits are those of 0.1 §16. A host MAY lower one and MUST NOT raise one (P5, 2.3).

### 11.5 The lock and hashes

- The lock is as 0.1 §12 defines it: for every file of the bundle but the lock, by its path, `sha256-` and 43
  characters of unpadded base64url of the SHA-256 of its bytes. A path is relative, `/`-separated, with no
  empty, `.` or `..` segment.
- A compiler writes the lock last (9.9), in the canonical form (11.3). A runtime reads it as strict JSON and
  does not compare its own bytes.
- The derived keys of the catalog (8.7.3) use SHA-256 to name text, not to protect it. A GenHash (4.11.9)
  is chapter 10's.

### 11.6 Execution rules

These rules say what a bundle does while it runs, where the 0.1 document leaves it unstated. Chapter 9
relies on rules 1 to 7. A conforming runtime MUST follow them all.

1. **A list runs in order.** The actions of a list run one at a time, in order. The next action starts only
   after the previous one has finished, with its `then`, `catch` and `finally`.
2. **A skipped action does not stop its list.** An action whose `if` is false or unavailable is skipped, and
   the list goes on with the next action.
3. **A view fails closed.** A node whose `if` is false or unavailable is not drawn (0.1 §4).
4. **Operators are lazy.** `&&`, `||`, `??` and `? :` evaluate only the operands 8.5.5 names.
5. **Values hold while a list does not wait.** From the start of an action to the start of the next action
   of its list, when the first does not wait (8.11.3), no state, source, setting or `env` value changes,
   except by the writes of those actions. A runtime that reads a clock or the network for `env` reads them
   between such runs, not inside one. Lowering relies on this for each block it splits into actions (9.8).
6. **A list keeps its result and error.** In a `then` list, `result` is the result of the action the list
   belongs to, and in a `catch` list, `error` is that action's error. Each holds for the whole list, at any
   depth, except where an action inside it gives its own: an action gives its result only to its own
   `then` list, and its error only to its own `catch` list. So that action's `catch` and `finally` lists
   read the `result` of the list around it, and its `then` and `finally` lists read the `error` of the list
   around it.
7. **Modifiers apply in one order.** A node's modifiers apply around what its component draws, in this
   order, from the inside out: `padding`, `frame`, `surface`, `legibilityScrim`, `skeleton`, `concealed`,
   `disabled`, `privacySensitive`, `a11y`. So the padding lies inside the surface, and a `frame` of `fill`
   sizes the padded view. The IR writes the modifiers as the keys of one object (9.6), which carry no order,
   so this order is the only one. `fallback` and `id` are not applied around the view: `fallback` is drawn in
   its place, and `id` names it (0.1 §7).
8. **A source asks again when its arguments change.** A source's arguments are formulas, computed in its
   screen (8.8.6). When a value they read changes, the runtime waits until the arguments have held still for
   the source delay. If they then differ from those of the request the source holds, it asks again and stops
   reading the request it replaced. Only the newest request sets the source, so a slow answer to an old
   request never replaces a newer one. While the runtime waits, the source keeps its phase and its value. If
   an argument is unavailable, no request is sent, and the source fails with the kind `failed`, keeping its
   value. The source delay is at least 300 ms. A host MAY raise it, and MUST NOT lower it, as 0.1 §19 holds
   a renderer's bounds. So a search screen whose source reads the text a person types asks once they pause.
9. **Kept state is checked again when it is read back.** When an app starts, each value kept for a `persist`
   state (0.1 §6) is read back through the checks of a write: its type, its bounds and its cases. A value
   that fails them is dropped, and the state starts from its initial value. So an update that narrows a
   state's range, or removes a case of its type, never shows a value the new bundle refuses. A runtime MAY
   log the number of values it dropped. A kept value of a state the bundle no longer declares is never read,
   and the next save leaves it out.
10. **A request travels as its backend's route says.** Every request a runtime sends to a backend goes so:
    - `direct`: over the device's own network.
    - `private`: only through a route the host provides that hides the device's network address from the
      backend. When the host has no such route, or it is down, the request fails. It is never sent direct.
    - `switchable`: as `private` while the person has turned on the host's setting for it, and as `direct`
      otherwise. The setting is the host's: no source reads or writes it.

    A request that does not reach its backend fails with the kind `offline` while the device has no
    network, and `failed` otherwise.

### 11.7 Text the IR can carry

- The clean-text rule of 0.1 §2 refuses, in every string of a definition file, every C0 control character,
  U+0009, U+000A and U+000D included, as well as DEL, the C1 controls and the bidi controls. So IR 0.1 has no
  way to carry those characters.
- In this revision a string literal whose value holds U+0009, U+000A or U+000D is chapter 10's (D40), in
  every place, text included. IR 1.0 will carry them.
- Any other character the clean-text rule refuses, such as a bidi control written as an escape (4.11.4),
  reaches the IR and is refused there: N0105, with the span of the literal (8.12). A literal in a text place
  lowers into the catalog (9.7), so a direction mark that the text rule allows reaches people there (4.5).

Counter-example: a direction mark in a string that is not words. `verbatim(s)` lowers to `{"verbatim": …}`,
which holds the value of `s` in the screen's file (9.7).

```
screen Brand() {
  Text(verbatim("\u{200f}Acme"))
}
```

N0105 at line 2, column 17. Write `Text("\u{200f}Acme")`: the words go through the catalog, where the mark
is allowed.

### 11.8 Source positions

- The IR holds no source position. A position would change the bundle when a file is only reformatted
  (9.10), and the closed shapes of 0.1 have no key for one.
- A compiler keeps a map from IR values to source spans, for its own diagnostics (8.12). Its form is not
  specified, and it is never written into the bundle.
- A runtime reports with pointers (7.1). A tool may use a compiler's map to show a source span instead.

### 11.9 Mutation vectors

Each vector starts from the bundle of the corpus's golden app (chapter 12), changes it as its row says,
and, unless the row says otherwise, recomputes the lock, so that only the checks of 11.4 can stop the
change. A conforming runtime MUST refuse every one at load, with the code given. Each mutation breaks
exactly one rule, so the code does not depend on the order of 7.4. Vectors compare the code; the pointer
is informative.

| # | Mutation | It stands for | Code |
|---|---|---|---|
| V1 | Add `{"do": "link.open", "link": …}` for a declared link to a screen's `on.appear`, with `link.open` in `capabilities` | an effect added after the check | N0504 |
| V2 | Remove `link.open` from `capabilities`, so that the tap that opens a declared link uses an undeclared capability | an undeclared effect | N0501 |
| V3 | Remove `"sensitive": true` from a state that an action fills from a sensitive source | a label dropped on one side | N0505 |
| V4 | Raise an endpoint's `maxResponseBytes` above 8,388,608, the ceiling of 0.1 §16 | a raised bound | N0110 |
| V5 | Change the value of a `state.set` to `{"=": "settings.x"}`, for a setting `x` marked `remote` | a forged origin | N0506 |
| V6 | Make two named lists run each other, with no person's action between | added recursion | N0602 |
| V7 | Make a fragment insert itself | added recursion | N0603 |
| V8 | Point an `api.send` that sends a sensitive value at an endpoint on a backend without `allowsSensitive` | a swapped sink | N0505 |
| V9 | Change one byte of a screen file, keeping the old lock | a changed file | N0207 |
| V10 | Add a screen file the lock does not list, keeping the old lock | an added file | N0206 |
| V11 | Set the `namus` of one file to a version newer than the runtime implements | a newer IR | N0112 |
| V12 | Add a node whose `type` is an atom the binary did not register | a different vocabulary | N0311 |

So the golden app MUST hold at least: a declared link; a sensitive source whose value an action writes into
sensitive state; a remote setting; a named list; a fragment; and an `api.send` that sends a sensitive value
to a backend with `allowsSensitive`.

### 11.10 Rules the 0.1 document leaves unstated

The 0.1 document names some rules without a test, leaves some keys and bounds to its schemas (11.1), and
gives no code for a shape. This section states what this revision relies on. A compiler applies these
rules at step 5 (8.12). A runtime applies them at load, at the steps that 11.4 gives.

**Formulas.** 0.1 §4 gives the grammar of a formula by its levels alone. A runtime MUST also read a
formula so:

1. A field access `.name` and an index `[formula]` may follow any primary: a path, a call or a formula in
   parentheses. So `take(params.xs, 2)[0]` and `(params.a ?? params.b).title` are formulas.
2. The binary operators of one level group to the left: `a - b - c` is `(a - b) - c`, and `a ?? b ?? c` is
   `(a ?? b) ?? c`. A conditional groups to the right: `a ? b : c ? d : e` is `a ? b : (c ? d : e)`.
3. The limits of 0.1 §16 count so. The length is the number of Unicode scalars of the whole text, spaces
   included, and is checked first. A syntax node is each literal, each name other than a function's, each
   `.name`, each index, each call, each prefix operator, each binary operator and each conditional; a pair
   of parentheses is not one, so `screen.count + 1` has four. The whole formula is at depth 1, and each
   parenthesised formula (parentheses that only group, not those of a call), each argument of a call, each
   index, each branch of a conditional and the operand of each prefix operator is one level deeper than what
   holds it. So in `abs(abs(x))`, `x` is at depth 3. A formula of more than 512 characters, of more than 128
   syntax nodes, or with a part at depth 17 is N0118.

**Action lists** nest so: the list of a screen's `on` event, of a node's `on` event, of a named action and
of an alert button's `do` is at depth 1. The `then`, `catch` and `finally` lists of an action are one level
deeper than the list that holds the action, and `run` starts its named list at depth 1. A list at depth 5
or more is N0606 (0.1 §16).

**Durations.** An endpoint's `timeout`, a cache's `maxAge` and the `refresh` of a settings file's `remote`
are more than zero: a duration of zero, such as `PT0S`, is N0110, since no limit is zero (P5).

**Sources.** A formula reads a source `x` of a screen as `data.x`, with `phase`, `value`, `error`,
`isRefreshing` and `hasMore` (0.1 §4). When the source is `sensitive`, `value` is sensitive and the other
four are plain: a runtime holds only `value` to the rules of a sensitive value. The compiler holds the other
four to more (8.6).

**Static content.** A source's `static` names a file in the bundle's `data` folder (0.1 §9). Step 3 of 11.4
reads that file as it reads every file: strict JSON (N0101) of at most 524,288 bytes (N0104). The other
checks need the types, so a runtime makes them at step 5. A bundle without the file is N0303, with a pointer
to `static`. The file's value is rebuilt from the source's `staticType` as 0.1 §3 rebuilds content. A value
that does not fit the type, or a list that drops an item because it does not fit, is N0801, reported in that
file with the pointer `""`. A field that the type's record does not declare is dropped, as from any content,
and is no error.

**Limits.** Each limit of 0.1 §16 that a bundle can break at load has one code:

| Limit of 0.1 §16 | Code |
|---|---|
| a file; the String Catalog | N0104 |
| a project: its files and its bytes | N0203 |
| JSON nesting | N0103 |
| nodes in a screen, with fragments inserted; nodes in an app | N0605 |
| fragment nesting | N0604, and N0603 for a cycle |
| a formula: its length, syntax nodes and depth | N0118 |
| actions nested in `then`, `catch` and `finally` | N0606 |
| a declared bound: a state's `initial` value, or a literal a `state.set` writes, outside the state's `range` or longer than its `maxLength`; a setting's `default` outside its `range`, not one of its `choices`, or longer than its `maxLength` | N0417 (0.1 §6, §10) |
| every other count and length: children of a node, a literal string, state keys, a declared `maxLength`, actions in a list, screens, backends, image hosts, endpoints, links and deep links | N0110 |

N0417 is only for a bound that a state or a setting declares. A literal string holds at most 4,096
characters wherever it is, so a longer one is N0110 at step 3 of 11.4, as a literal, and no N0417 follows,
whatever its state declares. `null`, the `initial` value of a state of an optional type, is inside every
bound. A `range` or a `maxLength` that is N0109 or N0110 (below) holds no value, so no N0417 follows from it.

The other limits apply at run time: a response, the items of a page, remote settings and a content string
are checked when they arrive, and the steps of a formula bound one evaluation, which is unavailable when it
runs out (0.1 §4).

**Component tokens.** Two keys that the 0.1 document does not name are keys of the shapes: a screen's
optional `componentTokens` and a theme's optional `components`. So neither is an unknown key (N0106). Each
of them, and the `componentTokens` modifier of a node (0.1 §7), is a map of at most 32 entries from an
identifier (0.1 §2) to a map of at most 64 tokens, each from an identifier to a literal of 0.1 §2: `null`,
`true` or `false`, a number, a string of at most 4,096 characters, or a list of at most 64 literals. What
a key or a token names is chapter 10's (D44).

| Rule | Code |
|---|---|
| A string value of a definition file that is not a name, with a piece for which LooksLikeCredential returns true, as 8.7.4 defines them | N0116 |
| A number, a count of items or the length of a string, outside the bounds its shape or 0.1 §16 gives it. For one: an `a11y.sortPriority` outside -100 to 100; a backend's `writeBudget` whose `burst` is not from 1 to 1,000, or whose `refillPerSecond` is not more than 0 and at most 100; a `padding.edges` list with no element or more than 6; a map of component tokens with more than 32 keys, or a key with more than 64 tokens; a record with no field or more than 64; an enumeration with no case or more than 64; `navigation.tabs` with fewer than 2 tabs or more than 6; a `timeout`, a `maxAge` or a `remote.refresh` of zero; a `range` whose first number is more than its second, on a state or a setting; and a `maxLength` of more than 128 on a state of type `id` or `id?`, the most an id holds (0.1 §3). A bound that 0.1 §14 gives a code of its own keeps it, as the table of limits above says: N0103, N0104, N0118, N0203, N0417, N0604, N0605 and N0606 | N0110 |
| A list whose shape requires its elements to differ, with an element twice, such as a `padding.edges` list that holds an edge twice, or `capabilities` that holds a capability twice. A list that also breaks its count is N0110. The `enum` list of an enumeration type is the one exception: see the next row | N0109 |
| An enumeration type of a data file (0.1 §9) whose `enum` list holds a case twice, with a pointer to the second. The list declares the cases, and a name declared twice is N0318 (8.4.4, 8.8.4), so this is a rule of names, at step 5, and not N0109 | N0318 |
| A string, or a key of a map, that does not have the form the pattern of its shape gives, such as a key of a map of component tokens, or the name of a token, that is not an identifier. A string that breaks both its form and its length is N0110 only, as in 8.12: a `baseURL` of more than 512 characters that starts with `http://` is N0110 | N0109 |
| A `range` on a state whose type, without `?`, is not `integer`, `number` or `decimal`, or on a setting whose type is not `integer` or `number`; a `maxLength` on a state whose type, without `?`, is not `string` or `id`; and `choices` or a `maxLength` on a setting whose type is not `string` | N0109 |
| A literal where a value of type `id` or `id?` is expected that is not an id of 0.1 §3: a string of 1 to 128 Unicode scalars, none of them `White_Space`, counted as 8.5.4 counts them. Such a literal may be a state's `initial`, a literal a `state.set` writes, a literal argument, an element of a literal list, or a string literal inside a formula whose type is `id` as item 2 of the list of names in 8.7.4 reads a literal's type, from its operator or its place: an operand of `==` or `!=` whose other operand is an `id` or an `id?`, as in `screen.picked == 'p 1'`, a branch of `? :` or the right operand of `??` whose whole is one, or the value of `contains(xs, v)` when `xs` is a `list<id>`. This is what the source literals of 8.5.4 lower to | N0401 |
| A formula in a text place (0.1 §7) that gives a constant string, as 8.7.1 defines it for literals, conditionals and `??`, such as `screen.isOn ? 'On' : null`. Where the place requires a value and the formula may give `null`, N0406 has the same pointer, and N0404, the lower code, comes first (7.4) | N0404 |

The 0.1 format also leaves some execution rules unstated: which result and error a `then` or `catch` list
reads after an action inside it has run, the order in which a node's modifiers apply, when a source asks
again, what happens to kept state that no longer fits, and how a request travels on each route. Rules 6 to
10 of 11.6 state them.

## 12. Appendices

This chapter is normative, except 12.6, which is informative. It gives the layout of the conformance corpus
that 2.6 promises, the files a counter-example is checked with (8.1), the vocabulary every vector is
built against, the golden app of 11.9, and how the shop example relates to the 0.1 example.

### 12.1 The corpus

The corpus is the folder [vectors](vectors). Its manifest is `vectors/vectors.json`, a JSON object:

| Field | Value |
|---|---|
| `corpus` | the corpus's title |
| `languageVersion` | the language version the vectors test: `1.0` |
| `notes` | a sentence for people; it is not part of any outcome |
| `untestable` | the codes no vector can show, each with `code`, `rule` and `why` |
| `vectors` | a list of vectors, in no particular order |

A **vector** is an object:

| Field | Present | Value |
|---|---|---|
| `id` | always | a name unique in the corpus: the kind, then the code it shows or a few words |
| `kind` | always | `lex`, `parse`, `format`, `lower` or `check` |
| `classes` | always | the conformance classes (2.3) that MUST give the outcome: `compiler`, `formatter`, `runtime` |
| `rule` | always | the section of this document, or `0.1 §n`, that the vector tests |
| `input` | always | a path from the `vectors` folder: a source file, a project folder, or a bundle folder |
| `corpus` | `lower` vectors, and `check` vectors of the class `compiler` | `true` when the corpus project (12.2) is added to the input; `false` when it is not |
| `mutation` | runtime vectors that change the bundle | the change made to the bundle before it is loaded (12.1.5) |
| `build` | `check` vectors of the class `compiler`, sometimes | `release` when the project is checked as a release build (7.3); left out, it is checked as a debug build |
| `expect` | always | the outcome |
| `others` | sometimes | more diagnostics of the same input, for a compiler that reports every error (2.3, item 3) |
| `note` | sometimes | a sentence for people; it is not part of the outcome |

The **outcome** `expect` is one of:

- `{"outcome": "refused", "code", "file", "span", "candidates"}`: the first diagnostic (2.3, item 2). `file`
  is the path in the project, as 7.1 writes it. `span` is a span of 7.2. A diagnostic in a JSON file gives
  `pointer` (7.1) in place of `span`, a diagnostic about a whole file gives neither (7.1), and a runtime
  vector gives only `code`. `candidates` is there when the diagnostic has candidates: the list of 7.5, in
  its order.
- `{"outcome": "accepted", …}` with one of `tokens`, `outline`, `formatted` or `files`, each the path of an
  expected file, or for `files` a map from paths in the bundle to such paths. A runtime vector's accepted
  outcome is `{"outcome": "accepted"}` alone (12.1.5).

A vector passes when the implementation gives exactly the outcome: the same code, file, span or pointer, and
candidates for a refused input, and the same bytes for each expected file. The diagnostics in `others`
SHOULD also be reported; their order is not tested.

#### 12.1.1 Lexical and syntax vectors

A `lex` or `parse` vector is one source file. Its input is read alone, with no project around it. A
compiler and a formatter MUST give the same outcome for it.

- A refused vector gives the first lexical or syntax error, by detection point (4.6).
- An accepted `lex` vector gives `tokens`: a text file with one line per token, in order, NEWLINE tokens
  included. A line is the token's line and column (3.6) joined by `:`, a space, its kind, a space, and its
  text as written in the source, as RFC 8785 writes a string (11.3). The kinds are `Name`, `IntegerLiteral`,
  `DecimalLiteral`, `DurationLiteral`, `StringLiteral`, `BlockStringLiteral`, `GenHash`, `Punctuator` and
  `NEWLINE`. Ignored text (4.6) has no line.
- An accepted `parse` vector gives `outline`: one line for each `return` statement of the file, in order,
  holding its expression in prefix form. Items are separated by one space. Each Expression production is
  written so:

  | Expression | Outline |
  |---|---|
  | a name; an integer, decimal or duration literal; `true`, `false`, `null` | as in the source |
  | a string literal | as in the source, with its quotes and escapes |
  | a block string literal | the string literal of the same value, written as 6.9 writes a string, so each line feed of the value is `\n` |
  | `(e)` | the outline of `e`: parentheses are not written |
  | a binary operation | `(op a b)` |
  | a prefix operation | `(op a)` |
  | `c ? a : b` | `(?: c a b)` |
  | `e.name` | `(. e name)` |
  | `e[i]` | `([] e i)` |
  | a call `f(a, …)` | `(call f a …)`, with each labelled argument `(: label value)` |
  | an implicit member `.c` | `.c`; with arguments, `(call .c a …)` |
  | a lambda `x => body` | `(=> x body)` |
  | a lambda `(x, y) => body` | `(=> (x y) body)` |
  | a list literal `[a, …]` | `(list a …)`; the empty list is `(list)` |
  | a map literal `[k: v, …]` | `(map (entry k v) …)`; the empty map is `(map)` |
  | a binding reference `$a.b` | as in the source: `$a.b` |
  | `e.with(l: v, …)` | `(with e (: l v) …)` |

  An effect call is a statement, not an expression (5.7), so no outline holds `try` or `await`.

#### 12.1.2 Format vectors

A `format` vector's input is one source file and `formatted` is its canonical form (chapter 6). A
formatter MUST print the input as exactly those bytes, and MUST print the expected file unchanged (FP1). A
refused `format` vector is run as `namus fmt --check`.

#### 12.1.3 Check vectors

A `check` vector with the class `compiler` is a project. Its files are the files under `input`, and, when
`corpus` is `true`, every file of the corpus project (12.2) that the input does not replace with a file of
the same path. The project is checked as a debug build, or as a release build when `build` is `release`,
with the vocabulary of 12.3, and the first diagnostic is compared (2.3, 8.1).

#### 12.1.4 Lowering vectors

A `lower` vector is a project, put together as 12.1.3 says. A compiler MUST accept it and MUST write each
file that `files` names with exactly the bytes of the expected file. A file of the bundle that `files` does
not name is not compared by that vector.

#### 12.1.5 Runtime vectors

A `check` vector with the class `runtime` starts from the bundle in its `input` folder, and loads it as it
is when the vector has no `mutation`. A `mutation` holds:

- `row`: the row of 11.9 the vector stands for, when it stands for one;
- `patches`: a list of `{"file", "ops"}`, where `ops` is an RFC 6902 JSON Patch applied to that file read as
  JSON. An `add` at the path `""` to a file that does not exist creates it. Each changed file is written in
  the canonical form (11.3);
- `relock`: `true` if the lock is then written again over the changed files (9.9), `false` if the old lock
  stays.

A runtime MUST give the outcome at load (11.4), checking as release: refuse the bundle with the code given,
or, for an accepted outcome, load it with no error. The pointer is not compared.

#### 12.1.6 What no vector can show

N1106 needs two texts whose SHA-256 values share their first 48 bits. No such pair is known, so
`untestable` lists it. Each other code this document defines has at least one vector. N1047 can only follow
N1901 in this revision, because every import is D1 (10.2); its vector shows it in `others`.

Rules 7 to 10 of 11.6 say what a runtime does while an app runs: the order its modifiers apply in, when a
source asks again, how kept state is read back, and how a request travels. A runtime vector gives its
outcome at load (12.1.5), so no vector shows them. A runtime's own tests do, with a clock they control.

### 12.2 The corpus project

The corpus project is in `vectors/corpus`. A counter-example of chapter 8 that shows one file is checked
with these files (8.1).

`app.nms` is the manifest of 8.1. `Home.nms`:

```
screen Home() {
  Text(verbatim("Home"))
}
```

`themes/plain.namus.json`:

```json
{
  "brand": { "accent": "#1F5FBF" },
  "family": "solid",
  "id": "plain",
  "kind": "theme",
  "namus": "0.1"
}
```

`Corpus.xcstrings` holds no strings: `{"sourceLanguage": "en", "strings": {}, "version": "1.0"}`. The
corpus has one locale, so the compiler writes every text the source gives, and no translation is needed.

### 12.3 The vocabulary of the vectors

Every vector, the shop example included, is built against this vocabulary. It adds the role `tile` to
`SurfaceRole`, and the permission `calendar` to `Permission`, which its one capability asks for (8.5.1).
IR 0.1 carries neither, so a project that writes either is N0111. The capability is `calendar.add`: its
parameters are `title: string`, which takes sensitive values, and `start: date`, which does not; it gives no
result, runs only from a person's action, and asks for the permission `calendar`. The vocabulary registers no
data provider, no native screen and no record type. Each property is optional unless marked required.
"Constant" is as 8.5.7 says.

| Atom | Written without a label | Other properties | Slots, children and events | Needs a name for VoiceOver |
|---|---|---|---|---|
| `AvailabilityText` | `status: Availability`, required | | | no |
| `Badge` | | `count: integer`, `fraction: number` | | no |
| `Banner` | `title: text`, required | `message: text`, `systemImage: string` (constant), `tone: Tone`, `isPresented: binding bool` | | no |
| `Button` | `title: text`, required | `style: ButtonStyle` | event `tap`, a person's action | no |
| `EmptyState` | `title: text`, required | `systemImage: string` (constant), `description: text` | slot `actions` | no |
| `HStack` | | `alignment: VerticalAlignment`, `spacing: Spacing` | takes children | no |
| `Icon` | | `systemImage: string` (constant, required), `name: text` (required) | | yes, from `name` |
| `List` | | | takes children | no |
| `ListRow` | `title: text`, required | | slot `trailing`; event `tap`, a person's action | no |
| `OriginalPriceText` | `price: money`, required | `caption: text` | | no |
| `PriceText` | `price: money`, required | `emphasis: Emphasis` | | no |
| `ProductImage` | `image: image`, required | | | no |
| `ProgressView` | | | | no |
| `RatingSymbol` | | `fill: number`, required | | yes, from `a11y` only |
| `ScrollView` | | | takes children | no |
| `Stepper` | `label: text`, required | `value: binding integer` (required), `minimum: integer`, `maximum: integer` | | no |
| `Text` | `text: text`, required | `role: TextRole` | | no |
| `VStack` | | `alignment: HorizontalAlignment`, `spacing: Spacing` | takes children | no |

The properties of each atom are in the order the table lists them, which is the order of labelled
arguments (8.9.2). The last column says which atoms need a name for VoiceOver, and the property it may
come from; 8.10.1 gives the rule (N0608). `Spacing` is the built-in enumeration of 8.5.1.

| Enumeration | Cases |
|---|---|
| `Availability` | `inStock`, `lowStock`, `outOfStock` |
| `ButtonStyle` | `primary`, `secondary` |
| `Emphasis` | `regular`, `prominent` |
| `HorizontalAlignment` | `leading`, `center`, `trailing` |
| `TextRole` | `title`, `headline`, `body`, `secondary`, `caption` |
| `Tone` | `info`, `success`, `warning`, `danger` |
| `VerticalAlignment` | `top`, `center`, `bottom`, `firstTextBaseline` |

### 12.4 The golden app

The golden app is the project in `vectors/golden`, and its bundle, which a compiler MUST write byte for
byte, is in `vectors/lower/golden`. The runtime vectors of 11.9 start from that bundle. It holds what
11.9 asks for:

| 11.9 asks for | The golden app has |
|---|---|
| a declared link | the link `help`, opened from a tap |
| a sensitive source whose value an action writes into sensitive state | the source `profile`, whose result is `sensitive`, and a tap that writes `p.name` into `state draft: string sensitive` |
| a remote setting | `greeting` in its settings file, signed by the `settings` endpoint |
| a named list | the actions `keep` and `clear` |
| a fragment | the component `Card` |
| an `api.send` of a sensitive value to a backend with `allowsSensitive` | `keep` sends `draft` to `account.save` on the backend `vault`; the backend `api`, without `allowsSensitive`, has the endpoint `ping` that V8 points it at |

### 12.5 The shop example

The folder [examples/shop](examples/shop) is the 0.1 shop example written as a 1.0 project: the manifest
`app.nms`, the library file `shop.nms`, the screens in `screens/`, and the resource files, which stay in the
0.1 format (8.3). Its bundle is in `vectors/lower/shop`, and the `lower-shop-*` vectors compare it file by
file. Building it is the exit test of the M1 subset.

### 12.6 How the shop bundle differs from the 0.1 example

This section is informative. The bundle runs the same actions and reads the same content as
[../examples/shop](../examples/shop). It draws the same screens, except for an empty product (item 4). The
differences in the JSON:

1. **Keys.** Each text has a derived key, such as `product.te5b5382e500d`, in place of a chosen one, such
   as `product.quantity` (8.7.3). The catalog holds the same Hindi words under the new keys, with numbered
   placeholders, and the English plural forms as variations (8.7.3, plural forms).
2. **The record `Product` is `ProductDetail`.** Screens and records share one set of TypeNames, and the
   screen is `Product` (8.3).
3. **`ForEach`** writes its element's name, `"as": "item"`, which 0.1 takes as the default (9.6).
4. **An empty product.** The product screen's `match` has an arm for every phase, so its `DataPhase` has an
   `empty` slot, which shows the same view as `failed`. The 0.1 example has no `empty` slot, so a runtime
   draws its `loaded` slot with no value there.
