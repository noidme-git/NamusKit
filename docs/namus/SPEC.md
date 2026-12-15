# The Namus format, version 0.1

Namus describes an app's screens as JSON: what each screen shows, the data it reads, the state it keeps and what each
control does. A renderer draws those screens with the native components of the kits an app links. NamusKitLanguage
reads, checks and loads the format; this document is its reference.

The format is deliberately small. It can arrange components, read typed data, keep bounded state and run a closed
list of actions. It can't define a component, run code, loop, reach the network except through declared endpoints,
or change what an app can do after it ships.

- [1. A project](#1-a-project)
- [2. Common rules](#2-common-rules)
- [3. Types and values](#3-types-and-values)
- [4. Formulas](#4-formulas)
- [5. The manifest](#5-the-manifest)
- [6. Screens and fragments](#6-screens-and-fragments)
- [7. Nodes](#7-nodes)
- [8. Actions](#8-actions)
- [9. Data](#9-data)
- [10. Settings, and remote settings](#10-settings-and-remote-settings)
- [11. Words](#11-words)
- [12. The lock](#12-the-lock)
- [13. Registrations](#13-registrations)
- [14. Validation](#14-validation)
- [15. Security model](#15-security-model)
- [16. Limits](#16-limits)
- [17. Versions and migrations](#17-versions-and-migrations)
- [18. The Swift API](#18-the-swift-api)
- [19. Running an app](#19-running-an-app)

## 1. A project

A project is a folder that ships inside the app's bundle, by default as the resource folder `Namus`:

```
app.namus.json            the manifest: navigation, state, capabilities, backends, links
screens/<id>.namus.json   one file per screen
fragments/<id>.namus.json node trees with parameters, inserted into screens
themes/<id>.namus.json    brand colours and type design over a theme family
data/<id>.namus.json      record types, endpoints and sources
data/<name>.json          bundled content a static source reads
<id>.namus.json           the settings file the manifest names
<Table>.xcstrings         the String Catalog the manifest names
namus.lock.json           the SHA-256 of every other file
fixtures/                 sample content for previews and tests; never read at launch, never locked
```

A file's name is its `id`, so `screens/product.namus.json` holds `"id": "product"`. Any other file, a hidden file
aside, is an error: nothing is read by accident. Links (symlinks) are refused.

Two examples are complete projects: [`examples/shop`](examples/shop) (a product list, a product screen and
add-to-cart over HTTP, with signed remote settings) and [`examples/chat`](examples/chat) (an inbox and a conversation
fed by on-device providers, with sensitive text). The JSON Schemas of every file kind are in [`schema/`](schema),
generated from the same grammar the reader checks.

## 2. Common rules

Every definition file is a JSON object that starts with the same three keys:

```json
{ "namus": "0.1", "kind": "screen", "id": "product" }
```

- **Strict JSON.** UTF-8 only, no byte order mark, no comments, no trailing commas. A duplicate key is an error, at
  any depth, including two keys that differ only in their Unicode normalisation form. A number a double can't carry
  exactly as written, or an integer beyond ±2⁵³, is refused rather than rounded.
- **Closed shapes.** Every object has a fixed set of keys. An unknown key is an error, at every depth, with the JSON
  Pointer to it. The one key allowed everywhere is `$comment`, a string of at most 1,000 characters that nothing
  reads.
- **Clean text.** No string holds a C0 or C1 control character, DEL, or a Unicode bidi embedding, override, isolate or
  mark. A string that looks like a credential (a bearer token, a PEM block, a JSON Web Token, a well-known key prefix,
  or a long high-entropy token) is an error: credentials are supplied by the app's Swift, never written in a file.
  The settings file's `signedBy` public key is the one exception.
- **Names.**

  | Name | Rule | Example |
  |---|---|---|
  | identifier | lower camel case ASCII, 1–48 characters | `productID` |
  | qualified name | 1–4 identifiers joined by `.` | `shop.addToCart` |
  | component type | upper camel case, optionally after `app.` | `ListRow`, `app.VideoView` |
  | type name | upper camel case, 1–48 characters | `Product` |
  | string key | lower camel case parts joined by `.` | `product.addToCart` |
  | state path | `screen.` or `app.` and an identifier | `screen.quantity` |

- **Values in definitions** take one of five shapes, told apart by their JSON shape, never by what a string says:

  | Shape | JSON | Where |
  |---|---|---|
  | literal | `true`, `3`, `"prominent"`, `[1, 6]` | anywhere a value goes |
  | formula | `{"=": "screen.quantity + 1"}` | anywhere a value goes |
  | words | `{"string": "cart.count", "args": [{"=": "app.count"}]}` | text |
  | untranslated words | `{"verbatim": "ACME"}` | text |
  | binding | `{"bind": "screen.draft"}` | a property the component writes |

## 3. Types and values

| Type | Holds | JSON form in content |
|---|---|---|
| `bool` | true or false | `true` |
| `integer` | a 64-bit whole number | `3`; beyond ±2⁵³, a string of digits: `"9007199254740993"` |
| `number` | a double | `4.5` |
| `decimal` | an exact decimal, up to 18 digits and 8 places | `"499.00"` (a string) |
| `string` | text, held to the content string rule below | `"Blue mug"` |
| `id` | an opaque identifier, 1–128 characters, no whitespace | `"p-1042"` |
| `date` | a moment, from the year 0000 to 9999 in UTC | `"2026-12-11T09:30:00Z"` (RFC 3339 with an offset) |
| `duration` | a length of time, from none to 9,999 days | `"PT5M"` (ISO 8601) |
| `money` | an amount and an ISO 4217 currency | `{"amount": "499.00", "currency": "EUR"}` |
| `image` | an `https` image on a declared host | `{"url": "https://img.example.com/a.jpg", "label": "…"}` |
| `text` | words for a person to read: only a component property's type | |
| `Name` | a record or enumeration a data file or a registration declares | |
| `list<T>` | a list of `T` | |
| `T?` | a `T`, or nothing | |

The built-in types are general on purpose. An idea of one domain, such as a message's delivery status, a product's
availability or a rating, is an enumeration or a record that the kit owning that domain registers, or that the app's
data file declares, so the language itself holds no product's rules.

**Content is rebuilt, never passed along.** Content read from an endpoint, a socket, a provider or a bundled file is
rebuilt field by field from its declared type. There's no type for a node, a formula, an action, a string key, a
screen or a URL to open, so no content can become one. A value a kit's or the app's Swift built, a provider's, a data
loader's or a capability's result, is rebuilt by the same rules, read as the JSON content would carry for it, so it
fits exactly when that JSON would; only a moment and a length of time keep their fractions of a second, held to the
same range.

- **A record is all or nothing.** It keeps only its declared fields, counting the others as dropped. A required field
  that's missing or doesn't fit, or an optional field that's present but doesn't fit, makes the whole record unfit;
  an optional field that's missing or `null` is nothing.
- **A list keeps the items that fit**, at any depth, and counts the ones it drops; a page holds at most 10,000
  items. Content nests at most 128 deep, each list, record, money and image a level, as JSON's arrays and objects
  do; content nested deeper is refused as a whole.
- **Money and images keep their own members** (`amount` and `currency`; `url` and `label`) and count any other as
  dropped.
- **An integer** is a JSON number within ±2⁵³, which every JSON reader carries exactly, or, for the rest of the
  64-bit range, a string of digits with an optional `-` and no leading zero.
- **A date** names a moment from the first of the year 0000 to the last of 9999, in UTC: a longer year, or an offset
  that carries the moment past either end, names none.
- **A string** keeps what writing needs and nothing that hides or reorders it. It's refused when it holds a control
  character other than tab, line feed and carriage return (C0, DEL or C1), a bidi embedding, override or isolate, an
  interlinear annotation character (U+FFF9–U+FFFB), or a default-ignorable code point (Unicode's invisible
  characters: the zero-width space, the word joiner, U+FEFF, the soft hyphen, the Hangul fillers, the tag characters
  and the rest) other than these, which writing needs and each of which sits beside a character that's drawn:
  - one variation selector, directly after a character that's drawn and isn't whitespace;
  - a zero-width joiner or non-joiner, or a left-to-right, right-to-left or Arabic letter mark (U+200C, U+200D,
    U+200E, U+200F, U+061C), at the start, after a character that's drawn or after such a variation selector, and
    never directly after another of these five;
  - the tags of one of the subdivision flags Unicode recommends for general interchange: U+1F3F4, then the tags of
    `gbeng`, `gbsct` or `gbwls`, then U+E007F. Any other run of tags draws as nothing, so it's refused.

  So invisible characters come at most two together, beside a drawn one, and no run of them can spell hidden text. A
  string has at most 4,096 characters and an `id` at most 128.

**Literals are held tighter than content.** In a definition, an integer is a JSON number, never a string of digits,
and a decimal or a date is written in the string form above.

## 4. Formulas

A formula is a pure, typed, finite expression, as in a spreadsheet cell: `{"=": "min(screen.quantity, 10)"}`.

**What it reads.** A formula starts each path with a root; there's no global object and nothing to fall back on:

| Root | What it is | Where |
|---|---|---|
| `app` | the app's state | everywhere |
| `screen` | the screen's state | a screen |
| `params` | the screen's or fragment's parameters | screens, fragments |
| `data` | the screen's sources, each with `phase`, `value`, `error`, `isRefreshing`, `hasMore` | a screen |
| `settings` | the settings | everywhere |
| `env` | `locale`, `layoutDirection`, `colorScheme`, `dynamicTypeSize`, `isAccessibilitySize`, `reduceMotion`, `horizontalSizeClass`, `isOnline`, `now` | everywhere |
| `item` (or the name `as` gives) and `index` | the current element and its position | inside a `ForEach` |
| `result` | the finished action's result | inside `then` |
| `error` | the failed action's error, with `kind` | inside `catch` |
| `it` | the element a list function is testing | inside a list function's predicate |

**Grammar.** Literals (`null`, `true`, `false`, integers, decimals written with a point, single- or double-quoted
strings), paths (`a.b.c`, `list[0]`), `!` and unary `-`, and these binary operators, loosest first:

| Precedence | Operators |
|---|---|
| 1 | `? :` (conditional) |
| 2 | `??` (a fallback for a missing value) |
| 3 | `\|\|` |
| 4 | `&&` |
| 5 | `==` `!=` |
| 6 | `<` `<=` `>` `>=` |
| 7 | `+` `-` |
| 8 | `*` `/` `%` |

**Functions**, a closed list:

| Area | Functions |
|---|---|
| Lists | `count(list)`, `count(list, predicate)`, `isEmpty(x)`, `contains(list, value)`, `first(list)`, `last(list)`, `take(list, n)`, `filter(list, predicate)`, `any(list, predicate)`, `all(list, predicate)`, `sum(list, term)`, `sum(list, term, zero)` |
| Numbers | `min`, `max`, `abs`, `round`, `floor`, `ceil`, `clamp(x, low, high)` |
| Text (never for display) | `length`, `isBlank`, `search(text, query)`, `startsWith` |
| Money and ratios | `money(amount, currency)`, `ratio(part, whole)` (two numbers, or money in one currency; null when the whole is zero) |
| Dates | `date(text)`, `isBefore(a, b)` |

`sum` of an empty list is its `zero`, read only then, or the integer 0 when there's none, which widens to a decimal or
a number as arithmetic does. Money has no zero without a currency, so a sum of money needs one:
`sum(cart.items, it.price, money(0.00, 'EUR'))`.

**Integers** are 64-bit. An integer literal has at most 18 digits, and arithmetic past the 64-bit range fails with
`overflow` rather than wrapping.

There are no loops, no recursion, no user functions and nothing that reads the network, the disk, the clock or a
random source; `env.now` is a value the renderer binds. Every formula ends, and a **step budget** of 10,000 bounds its
cost, native work included. A step is each syntax node evaluated, each time a predicate or term runs, each element
`contains` visits or `take` copies, each list element or record field an equality compares, and each 64 Unicode
scalars of text a text function walks (`search` pays for the text once for each scalar of the query). A formula that
runs out is unavailable.

**Names.** The roots above, `index`, `it`, `true`, `false` and `null` are reserved: a `ForEach`'s `as` can't take one.
A name bound again hides the outer one: a `ForEach` inside another that names its element `item` too, or a predicate
inside a predicate, reads only the inner element, and nothing proven about the outer one (a `!= null`, say) holds for
the inner one. Name the inner element with `as` to read both.

**Typing, with narrowing.** Every formula is type-checked when the project is validated. A value that may be missing
(`T?`) is used as a `T` only where it's proven present: after `x != null &&` in the same formula, inside the `if` of
the node or an enclosing node that checks it, inside a `DataPhase`'s `loaded` or `empty` slot for that source's
`value`, or after `data.x.phase == 'loaded'`. Elsewhere `??` gives a fallback.

**Sensitivity is part of the type.** A value is sensitive when it comes from sensitive state, a sensitive source, a
sensitive record field, a parameter that receives one, the response to a request that sent one, or a result whose
declaration doesn't say otherwise. A result takes the sensitivity its declaration states, and one that states none
is sensitive: what `api.send` gives is sensitive unless its endpoint says `"sensitive": false`, and a capability's
result unless its registration says it follows its arguments (sensitive when one of them was) or is never sensitive.
A source is sensitive when it says so or its endpoint says `"sensitive": true`, and on a screen that asks it with a
sensitive value, since what it gives back is the response to that request. An endpoint that doesn't say makes
`api.send`'s result sensitive, but not a source that reads it: the source is as sensitive as it says and as its
request sent.
Every operator and function carries the flag, and a selection is as sensitive as what made it: `count`, `any`, `all`,
`contains`, `sum`, `first` and `last` are sensitive when the list, the predicate, the term or the count is, and so is
the list `filter` or `take` gives, since which elements it holds can tell what chose them.

The elements of a list a sensitive value chose are one case of their own, so a person can act on the row they
picked. Inside a `ForEach` over such a list, each element keeps its own sensitivity in actions a person's own action
runs, so a tap on a row of search results may open or send that row. Anywhere else the element is sensitive: in an
action an event that isn't a person's runs, such as `appear`, and as a fragment's argument. `index` is as sensitive
as the list. What a nested `ForEach` binds from a list computed from such an element, its element and its `index`, is
chosen in the same way, at any depth.

**Rows a sensitive value decides run only a person's actions.** In a row of a `ForEach` over a sensitive list, or one
a sensitive value chose, and in every row nested inside one, how often an event that isn't a person's runs tells how
many rows there are. So an action list there, under `appear`, `change` or any other event that isn't a person's, is
refused, and so is a `Fragment` there whose body runs one. A person's own action, such as a tap, runs as usual.

**At run time a formula fails closed.** Division by zero, an index out of range, two currencies in one sum, a value
missing where one is needed or an exhausted budget makes the formula unavailable: an `if` counts as false, an optional
property gets nothing, and a required one, of any type including text, replaces the node with its `fallback`, or with
the renderer's neutral placeholder when it has none. An unavailable required value never draws the node.

## 5. The manifest

`app.namus.json`:

| Key | Holds |
|---|---|
| `minimumRenderer` | the oldest format version the project needs |
| `strings` | `table` (the String Catalog's name) and `locales` (each must be translated) |
| `theme` | `default` and optional `choices` for `theme.choose` |
| `navigation` | `{"stack": {"root": "home"}}`, or `{"tabs": [...]}` with 2–6 tabs, each `id`, `title` (words), `systemImage`, `root`, optional `badge` formula and at most one `"role": "search"` |
| `state` | app state declarations (section 6) |
| `capabilities` | every capability the project uses, by name (section 13) |
| `backends` | each with an `https` `baseURL` ending in `/`, a `route`, an optional `credential` the app's Swift supplies, an optional `writeBudget` (`burst`, then `refillPerSecond`), and `allowsSensitive` |
| `images` | `hosts` images may load from |
| `links` | addresses the app may open, `https` with `{parameter}` path segments, each parameter `id` or `string` |
| `deepLinks` | URL patterns with `{parameter}`s, each naming a screen and optionally words to confirm with |
| `settings` | the settings file's id |

## 6. Screens and fragments

A screen has a `title` (text), a `titleDisplay`, `params` (typed), `state`, `data` (sources, by the name formulas read
them under), `actions` (named lists for `run`), `alerts`, a `toolbar`, a `search` field bound to string state, events
under `on` (`appear`, `disappear`, `refresh`), a `body` node and an optional `bottomBar` node.

A **state declaration** has a `type`, an `initial` literal and optional bounds every write is held to:

```json
"quantity": { "type": "integer", "initial": 1, "range": [1, 20] },
"draft": { "type": "string", "initial": "", "maxLength": 4096, "sensitive": true }
```

`range` applies to numbers and `maxLength` to text; text without a `maxLength` holds at most 4,096 characters, and
an `initial` value or a literal a `state.set` writes is checked against the bound. Only app state may `persist`
between runs, and sensitive state never does.

A **fragment** is a node tree with typed `params`, inserted with a `Fragment` node. It has no state, data, alerts,
named lists or toolbar of its own: a screen passes what it needs as parameters.

A fragment's parameters are values, and words aren't a value, so a fragment can't be given a label to show as words:
a literal string passed in would reach the screen untranslated. A fragment that shows a label either writes its own
words, chooses among them with an enumeration parameter (`{"if": …}` on each choice), or takes the value the label is
built from, such as a name from content, and passes it to its own words as an argument.

## 7. Nodes

```json
{
  "type": "Button",
  "id": "addToCart",
  "if": { "=": "data.product.phase == 'loaded'" },
  "props": { "title": { "string": "product.addToCart" }, "style": "primary" },
  "modifiers": { "padding": "medium", "disabled": { "=": "screen.isAdding" } },
  "a11y": { "hint": { "string": "product.addToCart.hint" } },
  "on": { "tap": [ { "do": "run", "actions": "addToCart" } ] }
}
```

| Key | Holds |
|---|---|
| `type` | the component, which a kit or the app registers (section 13) |
| `id` | unique within its file |
| `if` | drawn only while true |
| `props` | the component's properties, each by its declared input: a value (literal or formula), a constant (a literal), or a binding |
| `slots` | the component's slots, by label |
| `children` | a container's content |
| `on` | action lists for the component's events |
| `modifiers` | `padding` (a theme spacing), `surface` (a theme role or a formula choosing one), `frame` (`fill`/`fit` and an alignment), `disabled`, `concealed`, `skeleton`, `privacySensitive`, `legibilityScrim`, `componentTokens` |
| `a11y` | `label`, `hint`, `value`, `hidden`, `isHeader`, `combine`, `sortPriority`, named `actions` |
| `fallback` | what's drawn instead of the node when a required property has no value or its formula is unavailable at run time; with no fallback, the renderer draws its neutral placeholder |

There are no sizes, colours, fonts or radii: those come from the theme and the components.

**Text** properties take words, untranslated words, or a formula of type `string`. A plain string, or a formula that
only gives a constant string, is an error: no translation would reach it.

**Built-in nodes:**

| Type | Properties | Slots |
|---|---|---|
| `ForEach` | `items` (a list formula), `key` (each element's `id`, `string` or `integer`), `as` (the element's name; `item` by default) | `content` |
| `DataPhase` | `data` (a source's name, as a literal) | `loading`, `loaded`, `empty`, `failed` |
| `Fragment` | `fragment` (its id, as a literal), then the fragment's parameters | |

**Accessibility.** A component whose registration needs a name for VoiceOver gets one from its named property, the
node's `a11y.label`, or is marked `a11y.hidden`. A screen with no title and no node marked `isHeader` is warned about.
Only components that report a `tap` event take taps, so a tappable area is always a control.

## 8. Actions

An action is `{"do": "<effect>", …}` with the effect's own keys, an optional `if`, and, for an effect that finishes
later, optional `then` (with `result`), `catch` (with `error.kind`) and `finally`.

| `do` | Keys | Finishes later |
|---|---|---|
| `state.set` | `path`, `value` | |
| `state.reset` | `path` | |
| `navigate.push` | `screen`, `with` | |
| `navigate.present` | `screen`, `with`, `style` (`sheet`, `fullScreen`) | |
| `navigate.back`, `navigate.dismiss` | | |
| `navigate.tab` | `tab` | |
| `alert.show` | `alert` | |
| `data.reload`, `data.loadMore` | `source` | yes |
| `theme.choose` | `theme` | |
| `run` | `actions` (a named list) | |
| `api.send` | `endpoint`, `with` | yes, `result` is the response |
| `link.open` | `link`, `with` | yes |
| `share.show` | `text`, or `link` and `with` | yes |
| `permission.request` | `permission` | yes, `result` is whether it was granted |
| any registered capability, by name | `with` | yes, `result` is its result rebuilt as content of its declared type (section 3); one that doesn't fit fails the action |

The areas of these actions, `state`, `navigate`, `alert`, `data`, `theme`, `api`, `link`, `share` and `permission`,
belong to the language: a capability registered under one, such as `state.clear`, is refused as a `reservedName`, so
a misspelt action is reported as one, with the actions there are, and never runs a kit's capability instead. The
manifest's `capabilities` keep to the same rule: there, any of these actions but the four capabilities below, such
as `state.set` or `run`, and any other name in their areas is a `reservedName` too.

`api.send`, `link.open`, `share.show`, `permission.request` and every registered capability are **capabilities**:
the manifest declares each one used, and each runs only from an event its trigger allows. The built-in four always
need a person's own action: a `tap`, a `submit`, a pull to `refresh`, an alert's button or a VoiceOver action. A named
list run from anything else, such as `appear`, isn't a person's action, and neither is any list it runs. Named lists
that run each other in a loop with no person's action between are an error.

## 9. Data

A data file declares record and enumeration `types`, `endpoints` and `sources`.

```json
"types": {
  "Product": { "id": "id", "title": "string", "price": "money", "image": "image?" },
  "Account": { "id": "id", "holder": { "type": "string", "sensitive": true } },
  "Size": { "enum": ["small", "medium", "large"] }
},
"endpoints": {
  "product": {
    "backend": "shop", "method": "GET", "path": ["products", { "param": "id" }],
    "params": { "id": "id" }, "response": "Product", "sensitive": false
  }
},
"sources": {
  "product": { "endpoint": "product", "cache": { "maxAge": "PT1M", "storage": "memory" } }
}
```

- A record's **field** is a type, or `{"type": …, "sensitive": true}` for a field whose value is sensitive wherever
  it's read (section 15).
- An **endpoint** names a backend, a method, a path of fixed segments and whole `{"param": …}` segments, a fixed
  `query`, a `body` built from parameters, the `response` type and limits. There are no headers: credentials come
  from the app's Swift. `"sensitive": false` says the response holds personal data only when the request sent some;
  `"sensitive": true` says it always does, and makes a source that reads it sensitive too. An endpoint that doesn't
  say is treated as returning personal data to `api.send`; a source that reads it is as sensitive as it says and as
  its request sent (section 4).
- A **source** reads with one of: a `GET` `endpoint` of the same file, a registered `provider`, a `socket` on a
  backend, or `static` content bundled beside the data file with its `staticType`. A source may be `sensitive`; a
  sensitive source is never cached on disk, and nor is what a source gives back to a screen that asks it with a
  sensitive value: a source cached on disk refuses such a request. `pageSize` is for sources that page.
- A screen uses a source as `data.<name>` with `{"source": "<data file>.<source>", "with": {…}}`.
- An endpoint's `timeout` and a cache's `maxAge` are longer than no time: one of no time, such as `PT0S`, is refused
  as `outOfRange`. A limit of no time has always passed, so a call to that endpoint would fail as it starts while its
  request might still reach the server, and a value kept for no time is never fresh: a source that keeps nothing has
  no `cache`.

## 10. Settings, and remote settings

The settings file declares typed values with bundled defaults, which formulas read as `settings.<key>`:

```json
"values": {
  "maximumQuantity": { "type": "integer", "default": 10, "range": [1, 20], "remote": true }
},
"remote": { "endpoint": "shop.settings", "signedBy": "<Ed25519 public key, base64url>", "refresh": "PT6H" }
```

A value marked `remote` may be replaced by the declared `GET` endpoint's payload, and only when all of this holds:

1. The response is at most 64 KB and is exactly `{"payload": "<text>", "signature": "<base64url>"}`.
2. `signature` is a valid Ed25519 signature of the UTF-8 bytes of `payload` by the key `signedBy` names. The
   signature is checked before `payload` is read.
3. `payload` is the canonical JSON text (keys sorted by UTF-16 code units, no insignificant whitespace) of exactly
   `{"app": "<manifest id>", "expires": "<RFC 3339>", "sequence": <n>, "values": {…}}`, so the signed bytes have one
   reading.
4. `app` is the manifest's `id`, so a payload signed for one app can't be used by another that shares the key.
5. `expires` is later than the time the app checks it at, and at most 30 days after it, so a payload signed to last
   longer is refused and one that leaks is good for a bounded time by a true clock.
6. `sequence`, a whole number from 0, is at least the sequence of the last payload the app accepted, which the app
   keeps; so an older payload, cached or replayed, can't roll a setting back.

Two of these rest on the app. It passes the time to check against, and should pass the most trustworthy time it
has: a clock set back makes an expired payload valid again for as long as the clock stays back, and the lifetime
doesn't stop that. Only the sequence does, so the app keeps the sequence of the last payload accepted where clearing
its caches doesn't reach, and passes it every time, none only before it has accepted any. After a wipe that loses it,
any payload the clock calls unexpired is accepted again.

Otherwise the whole payload is refused and every bundled default stays. Each key is then held alone: one that isn't
declared, isn't `remote`, or is outside its type, `range`, `choices` or `maxLength` is dropped and counted, and the
rest apply.

`refresh` is how long the app waits before it fetches the payload again, and is longer than no time: a `refresh` of
no time, such as `PT0S`, is refused as `outOfRange`, since it would send every device to the backend without pause. A
renderer may also hold a short `refresh` to a minimum of its own.

**What a setting can't do.** A setting is a value, never behaviour. A remote value is only shown: the validator
follows it through every formula that reads it, and through a `ForEach` element taken from a list it chose. One rule
decides, for every kind of node, whether a remote value gates the node, and it fails closed. A `Fragment` node is
first expanded: its properties other than `fragment` are bound, as arguments, to the parameters of the fragment it
names, and the fragment's body is checked with a parameter followed as bounded when any `Fragment` node binds a
bounded value to it (a value a remote value chose is refused as an argument, below). Then every value in the node that a remote value reaches is collected: its `if`, `disabled`,
`concealed`, `skeleton` and `surface`, what VoiceOver reads, and every property, declared or not, required or not,
of any type, including the arguments of words and the formulas nested in them. The node is gated unless every one
of those values is on this allowlist, and each entry needs the node to have no `fallback` and every formula that
reads the remote value to be a plain read of a value that's always there (a setting has its default, bounded state
its initial value, and a value that may be missing has an optional type), so it's never unavailable at run time and
can't swap the node for its fallback or placeholder:

| Shape | Where | What it decides | Why |
|---|---|---|---|
| words read as they are, such as `{"string": "cart.limit", "args": [{"=": "settings.maximumQuantity"}]}` | a text property the component declares, or an `a11y` label, hint, value or action name | nothing: the node isn't gated | words only show |
| a value read as it is, such as a `Stepper`'s `maximum` | a non-text value property the component declares | the node is gated, but keeps its own binding | a limit only bounds what the node's own binding holds |
| a bounded value read as it is, such as `screen.quantity` | an argument to a parameter the fragment declares | nothing: the node isn't gated | the parameter is followed as bounded in the fragment's body |

Everything else gates the node: a guard, a surface, a property or parameter nothing declares, any formula that can be
unavailable (an index, arithmetic, a function, a conditional, `??` or a value that may be missing), any value on a
node with a `fallback`, and any place or shape this list doesn't name, including a node kind, property or parameter
added later.

A gated node, and everything it holds (children, slots, fallback, events, accessibility actions and inserted
fragments), may not navigate, open a link, use a capability or write state (a `state.set`, a `state.reset` or a
binding, which a later `if` could read), directly, through a named list, through an alert's options, or through a
fragment. An action's own `if` gates the action the same way.

Only the node's own binding stays, and only when the gate is the allowlist's second entry: a remote limit bounds what a person can
pick, so the bound state is then followed as bounded by a remote value, and so is every piece of state written from
it and every screen or fragment parameter given it. A guard, a `ForEach`'s items or a fallback choice that reads
bounded state gates its node as a remote value does, so a remote limit can't decide through the state it bounds
whether a person can reach anything. A bounded value may still be sent to an endpoint, a source, a link, a capability
or a native screen: it's a person's own choice, and what comes back is data.

A remote value itself, or an element of a list one chose, is refused anywhere as an argument to a parameter (of a
screen, a fragment, an endpoint, a source, a link or a capability) and in every state write, so it can't be carried
somewhere else and decide there.

Remote settings can change a limit or a wording choice, never what the app can do, so what was reviewed is
everything there is.

## 11. Words

Words come from the String Catalog (Apple's `.xcstrings` format) the manifest's `strings.table` names, with
positional arguments matching the format's placeholders: `{"string": "product.rating", "args": [{"=": "r.average"},
{"=": "r.count"}]}` for `%1$@ from %2$lld ratings`. A sentence with values in it is always a key with arguments,
never text built by a formula. The validator requires every key used to exist, with a translation for every declared
locale and the number of arguments its format places; a key nothing uses is a warning.

## 12. The lock

`namus.lock.json` lists the SHA-256 of every file in the project but the lock and the fixtures:

```json
{
  "files": { "app.namus.json": "sha256-…", "screens/home.namus.json": "sha256-…" },
  "kind": "lock",
  "namus": "0.1"
}
```

Digests are `sha256-` and 43 characters of unpadded base64url. The build writes the lock after validating, with keys
sorted and no dates, so the same files always give the same bytes. At launch every file is hashed and compared before
any is read: a missing lock, a file the lock doesn't list, a different digest, or a listed file that's gone refuses
the project.

## 13. Registrations

A project can only use what the app's Swift registers, through a `Registry`, before it's validated:

| Registration | What it adds |
|---|---|
| `ComponentSchema` | a component: its properties (each a value, a constant or a binding, with a type), slots, events (each a person's action or not), whether it takes children, and whether VoiceOver needs a name for it |
| `Capability` | an action effect with typed parameters (each accepting sensitive values or not), a result type and its sensitivity (`always` by default; `followsArguments`, sensitive when an argument was, or `never`, for a result it vouches for such as a yes or no, only when the kit says so), effects, a trigger (`userAction` by default, or `anyEvent` when a kit opts in), a permission, its exclusivity (`exclusive` by default for money and communication) and its timeout (the renderer's standard one by default, a time of its own longer than none, or none for one that waits on the person) |
| `DataProvider` | a source of on-device records, live and paged or not, with typed parameters |
| `NativeScreen` | a screen drawn in Swift that navigation may reach, with typed parameters |
| `RecordType`, `EnumerationType` | types content and parameters may use |

Each name is registered once, no capability is registered in the areas of the language's own actions (section 8),
and nothing a project holds can add to what's registered.

## 14. Validation

The validator reads every file strictly, then checks how they fit together. Each problem is a diagnostic with a
stable code, the file, a JSON Pointer to the exact place, and a fix in plain words:

```
screens/product.namus.json#/body/slots/loaded/children/0/props/title: error N0404 textNeedsWords: Text takes words: …
```

| Group | Codes |
|---|---|
| N01 reading | N0101 `invalidJSON`, N0102 `duplicateKey`, N0103 `tooDeep`, N0104 `fileTooLarge`, N0105 `forbiddenCharacter`, N0106 `unknownKey`, N0107 `missingKey`, N0108 `wrongKind`, N0109 `invalidFormat`, N0110 `outOfRange`, N0111 `notOneOf`, N0112 `unsupportedVersion`, N0113 `unknownVersion`, N0114 `kindMismatch`, N0115 `idMismatch`, N0116 `looksLikeSecret`, N0117 `invalidFormula`, N0118 `formulaTooComplex`, N0119 `invalidType` |
| N02 the project | N0201 `missingManifest`, N0202 `unexpectedFile`, N0203 `projectTooLarge`, N0204 `unreadableFile`, N0205 `lockMissing`, N0206 `unlockedFile`, N0207 `hashMismatch`, N0208 `lockedFileMissing`, N0209 `rendererTooOld` |
| N03 references | N0301 `unknownScreen`, N0302 `unknownFragment`, N0303 `unknownSource`, N0304 `unknownEndpoint`, N0305 `unknownBackend`, N0306 `unknownLink`, N0307 `unknownAlert`, N0308 `unknownActionList`, N0309 `unknownTheme`, N0310 `unknownStringKey`, N0311 `unknownComponent`, N0312 `unknownType`, N0313 `unknownState`, N0314 `unknownProvider`, N0315 `unknownSettings`, N0316 `unknownTab`, N0317 `duplicateNodeID`, N0318 `duplicateName`, N0319 `reservedName` |
| N04 types | N0401 `typeMismatch`, N0402 `unknownProperty`, N0403 `missingProperty`, N0404 `textNeedsWords`, N0405 `bindingNotWritable`, N0406 `optionalNotProven`, N0407 `unknownName`, N0408 `unknownFunction`, N0409 `wrongArgumentCount`, N0410 `unknownSlot`, N0411 `unknownEvent`, N0412 `childrenNotAllowed`, N0413 `missingSlot`, N0414 `parameterMismatch`, N0415 `constantRequired`, N0416 `bindingRequired`, N0417 `valueOutOfRange` |
| N05 capabilities and privacy | N0501 `capabilityNotDeclared`, N0502 `capabilityNotRegistered`, N0503 `capabilityUnused`, N0504 `userActionRequired`, N0505 `sensitiveFlow`, N0506 `remoteSettingGatesFeature`, N0507 `sensitivePersisted`, N0508 `invalidSettingsEndpoint` |
| N06 structure | N0601 `unreachableScreen`, N0602 `runCycle`, N0603 `fragmentCycle`, N0604 `fragmentTooDeep`, N0605 `tooManyNodes`, N0606 `actionsTooDeep`, N0607 `deepLinkParameters`, N0608 `missingAccessibleName`, N0609 `missingHeader` |
| N07 words | N0701 `missingStringCatalog`, N0702 `missingLocalization`, N0703 `argumentCountMismatch`, N0704 `unusedString` |
| N08 content | N0801 `contentMismatch` |

**Numbers are permanent.** Each code's number is fixed: a new code takes the next free number of its group, a
code that's retired keeps its number unused, and no number is ever reused, so a tool that stored `N0409` always reads
the same problem. The kit's tests pin every number above.

**What a diagnostic says.** For a name nothing declares (a screen, a fragment, a source, an endpoint, a backend, a
link, an alert, a named list, a theme, a tab, a type, state, a provider, a component, a capability, a string key or
an action's `do`), the diagnostic carries `candidates`: the names declared there, nearest first by the fewest letters
to add, remove or change, at most eight. The message ends with "Did you mean …?" when the nearest is a near miss, or
names the nearest otherwise. A formula that breaks the grammar at one place carries `offset`, the place in Unicode
scalars from 0, and its message begins with the same place for a person: "At character 12 of the formula: …",
counted in user-perceived characters from 1, so an accent written as its own scalar counts once. A diagnostic encodes
as JSON for tools and models, `{"code": "N0303", "name": "unknownSource", "severity": "error", "file": …, "pointer":
…, "message": …, "candidates": [ … ], "offset": 4}`, with `candidates` only when there are some and `offset` only
when there's one; its message may quote the document, so it's for the author's tools, never a log.

**Errors and warnings.** Warnings (a declared capability nothing uses, an unused string, a screen with no header, a
stray catalog, a screen only a deep link reaches) don't stop an app. A screen nothing reaches is a warning in a debug
build and an error in a release build. A screen only a deep link reaches is a warning in every build: a deep link
names it, but the renderer doesn't route links yet. `AppLoader` from a release build of the kit checks as release
whatever configuration it's given, so a shipped app can't relax the check. The kit's own build decides, not the
app's: a kit linked prebuilt for release checks as release in a debug app too.

## 15. Security model

Every input is untrusted: files, content, providers' values and remote payloads.

- **Definitions come only from the app's signed bundle.** The only way to load a project for rendering takes a
  `Bundle`; there's no API that turns bytes, a file path or a network address into a renderable app. The lock makes
  the boundary checkable.
- **The network brings content and settings only**, both typed, bounded and rebuilt from declared types. Neither can
  add a screen, a formula, an action or a capability.
- **The paths out of the device are closed lists:** declared endpoints on declared `https` backends, declared links
  (the person confirms), declared image hosts, the share sheet (the person chooses), and registered capabilities.
  `ValidatedApp.url(for:arguments:)` and `url(forLink:arguments:)` build every request and link URL: each value is
  one segment, percent-encoded down to RFC 3986's unreserved characters, never empty, `.` or `..`, and the URL must
  stay under its base. No path segment in a definition is only dots.
- **Content strings** keep what writing needs and refuse control characters, bidi embeddings, overrides and isolates
  (the marks stay) and hidden text (section 3), so a name from a server can't reorder what's drawn beside it or carry
  text nothing shows.
- **Sensitive values** (section 4) may flow only where the table below allows. Anywhere else is a `sensitiveFlow`
  error. Sensitive state that persists, a sensitive source cached on disk, and a source cached on disk that a screen
  asks with a sensitive value are `sensitivePersisted` errors.

  | A sensitive value… | into | |
  |---|---|---|
  | from sensitive state, a sensitive source or record field, a parameter given one, a response to a request that sent one, a response or a capability's result whose declaration doesn't say otherwise, or a selection one made | sensitive state | allowed |
  | | a capability's or a native screen's parameter marked sensitive | allowed |
  | | an endpoint on a backend with `allowsSensitive` | allowed |
  | | the screen, in a component's properties | allowed |
  | | the share sheet's `text` | allowed: the person sees it and chooses where it goes, and only from their own action |
  | | state that isn't sensitive | refused |
  | | a link | refused |
  | | an endpoint on a backend without `allowsSensitive` | refused |
  | | a capability's or a native screen's parameter not marked sensitive | refused |
  | | a fragment's parameter | allowed, and sensitive inside the fragment |

  An element of a list a sensitive value chose is the one exception, as section 4 says: in an action a person's own
  action runs, it's as sensitive as it is on its own. In such a row only a person's own action runs actions, so how
  often an `appear` runs can't tell how many rows a sensitive value chose. What a row draws is outside this check: an
  image a row loads is fetched for each row shown.
- **Capabilities** need a declaration, a registration and an allowed trigger. One that spends money, reaches other
  people, or uses the camera, the microphone or the location never runs on `anyEvent`, and a second registration of
  any capability, component, provider or native screen name is refused, so none can quietly replace another.
- **Formulas** can't loop, recurse or reach anything outside their scope, and fail closed.
- **No analytics.** The format has no way to send events.
- **Logs** hold counts, codes, type names and durations, never a document's text, a value or an identifier.

## 16. Limits

| Limit | At most |
|---|---|
| A file | 512 KB (a String Catalog: 2 MB) |
| A project | 500 files, 4 MB |
| JSON nesting | 48 |
| Nodes in a screen, with fragments inserted | 2,000 |
| Nodes in an app | 50,000 |
| Children of one node | 200 |
| Fragment nesting | 8, with no cycles |
| A formula | 512 characters, 128 syntax nodes, 16 deep, 10,000 evaluation steps |
| A literal string | 4,096 characters |
| State | 64 keys a screen, 128 for the app; strings 4,096 characters unless declared up to 65,536 |
| Actions | 32 in a list, nested 4 deep |
| Screens | 300 |
| Backends, image hosts | 16 each |
| Endpoints | 256 |
| Links, deep links | 64 each |
| A response | 1 MB, or as declared up to 8 MB |
| Items in a page, and in a list gathered from pages | 10,000 each |
| Remote settings | 64 KB, 256 keys, valid for at most 30 days |
| A content string | 4,096 characters; a content `id`, 128 |

Every bound above is a `Limits` value an app may tighten and never loosen: each is the most this version of the
language allows, so no app accepts more than the table says, and setting a `Limits` value past one stops the program.
The kit's tests hold each at its value and one past it. The grammar's own counts, such as the properties a node holds
or the cases of an enumeration, are in the published JSON Schemas in `schema/`.

## 17. Versions and migrations

Each file says the format version it's written in. A file newer than the reader is refused by name. A file in an
older version is brought up to date by migrations, one step at a time, before its shape is checked; tools that rewrite
files and apps that run them use the same steps. `minimumRenderer` in the manifest refuses a project a renderer is too
old for. 0.1 is the first version.

## 18. The Swift API

| Type | Use |
|---|---|
| `Vocabulary(registry:log:)` | what kits and the app registered |
| `AppLoader(vocabulary:limits:configuration:clock:log:)` | `load(from: Bundle)`: the only way to a `ValidatedApp`; checks as release in an app compiled for release |
| `ValidatedApp` | a project that passed every check; no public initialiser |
| `ContentDecoder(app:log:)` | `decode(_:as:maximumBytes:)` for endpoint and socket content |
| `SettingsVerifier(app:log:)` | `verify(_:at:lastSequence:)` for a remote settings payload |
| `FormulaEvaluator` | runs a formula in an `EvaluationScope` |
| `ProjectCheck(vocabulary:limits:configuration:log:)` | `validate(projectAt:checksLock:)` and `lockfile(forProjectAt:)`, for build tools |
| `SchemaWriter` | the JSON Schemas of every file kind |
| `Lockfile` | the lockfile's digests and bytes, and its read `Contents` |

## 19. Running an app

This section states what a renderer does while a project runs. The key words "MUST" and "MUST NOT" in it are to be
interpreted as described in BCP 14 ([RFC 2119](https://www.rfc-editor.org/rfc/rfc2119),
[RFC 8174](https://www.rfc-editor.org/rfc/rfc8174)) when, and only when, they appear in all capitals, as shown here.
They bind a renderer, not a definition. Where NamusKitRenderer lets an app tighten a bound, never loosen it, its
`RendererLimits` name and default follow in parentheses.

**A run's budget.** A run is the action list one event starts, with every list it runs: its `then`, `catch` and
`finally`, and the named lists it runs. A renderer MUST bound the actions one run takes, counted across all of them
(`actionsPerRun`, 1,000), and the time they take on the app's clock (`timePerRun`, 10 minutes), less the time the run
waits on the person, who is never hurried (see the time limits below). A run that reaches either bound MUST stop where
it is, at the step that reached it, as a cancelled run does: no `then`, `catch` or `finally` of it runs after, since
one that ran could start the very lists the bound stopped. So a definition can't count on a `finally` to undo state
in a run that long. A wait for work outside the app MUST end by the time its run has left, whatever its own time
limit: when the run's time is what ends it, the work is cancelled, no `catch` runs, and the run stops there.

**Time limits.** A renderer MUST stop waiting for work outside the app once its time limit on the app's clock has
passed:

| Work | Its time limit |
|---|---|
| `api.send` | its endpoint's `timeout`, or else the standard one (`capabilityTimeout`, 60 seconds) |
| a registered capability | the timeout its registration states (section 13), or else the standard one |
| the status of the permission a capability or `permission.request` needs | the standard one |
| `link.open` of a link into the app | the standard one |
| `data.reload`, `data.loadMore` | the `timeout` of the endpoint the source reads, when it declares one, or else the load time (`loadTimeout`, 60 seconds) |
| a fetch of the remote settings | the settings endpoint's `timeout`, or else the load time |

Work that waits on the person has none: a permission's prompt, the share sheet, the question before a link leaves the
app and the system opening the link, and a capability registered with none. Such a wait MUST end when the person
answers, and at once, as cancelled, when its screen leaves every stack, even when what shows the question goes on
showing it. A list that runs as its screen leaves MUST NOT start one: no one is left to answer it, so the action ends at
once, as cancelled. When a time limit passes, the call MUST fail at once: an action's `catch` runs with `error.kind`
`offline` while the device is known to be offline, and `failed` otherwise, and a fetch of the remote settings counts as
a fetch that failed. A result that comes after its time limit, or after its list was cancelled, MUST be dropped. A
capability that runs one call at a time MUST stay busy until the call itself ends, whatever its time limit, so that
another call is refused meanwhile, and a call that never started MUST NOT keep it busy.

**When `change` runs.** A control's `change` list MUST run only when a person's edit of the control has changed the
state it's bound to: never for an edit the state refused, and never when that state changes any other way, such as
by a `state.set`, so two controls can't feed each other. The list still doesn't count as a person's action for a
capability (section 8).

**When a source is asked again.** A source's arguments follow the state they read. When what they read changes, a
renderer MUST wait until it has held still for a settle delay (`sourceArgumentsDelay`, 300 milliseconds) before it
asks the source again, so a person typing into a search field is asked for once they pause. It MUST ask again only
when the settled arguments differ from those of the request the source holds, and it MUST end the older request
then: a state the older request reports after that MUST NOT reach the screen.
