# Text screen format

The one definition of a text screen's document, and of what each detector finds in a text, for an app and for a server
that screens the same text.

## Overview

A ``TextScreen`` is read from one JSON document with ``TextScreen/init(document:)`` and written with
``TextScreen/document()``. The document carries everything the screen needs: its detectors, and the named lists they
read. A server that screens text reads the same document and must find the same things: this article is what both
sides follow.

```json
{
  "v": 1,
  "detectors": [
    {"id": "number", "type": "digits", "class": "contact", "minRun": 8},
    {"id": "links", "type": "links", "class": "contact", "schemes": ["https"], "tlds": ["tlds"],
     "allowedHosts": ["example.org"]},
    {"id": "email", "type": "email", "class": "contact", "spelledForms": ["ats.en"]},
    {"id": "offers", "type": "words", "class": "scam", "lists": ["offers.en"]}
  ],
  "limits": {"maxLength": 20000, "maxFindings": 100},
  "lists": {
    "tlds": ["com", "org"],
    "ats.en": ["at", "(at)"],
    "offers.en": ["lottery", {"text": "easy money", "mode": "phrase"}]
  }
}
```

### The document

The document is one JSON object, in UTF-8, read strictly as NamusKitWire's `JSONValue(parsing:)` reads JSON: a key
repeated in an object, a byte order mark, a lone surrogate or a number a double can't hold is refused. Every key below is
checked; a key the format doesn't have, at any level, is refused.

| Key | Holds | |
|---|---|---|
| `v` | a whole number | The format's version, `1`. A newer version is refused, so a reader never half-reads a format it doesn't know. |
| `detectors` | an array of detectors | Required. The detectors in order: findings that start at one place are listed in this order. |
| `lists` | an object of lists | Optional. Each key is a list's name, each value an array of entries. |
| `limits` | an object | Optional. How much of a text is read, and how many findings are given (see <doc:TextScreenFormat#Limits>). |

A detector's ID, a class and a list's name are **names**: lowercase ASCII letters and digits, in words joined by single
`.` or `-`, at most 64 bytes (`contact`, `numbers.en`, `payment-card`). Detector IDs are unique in a document.

Numbers are whole. Where a key's range is given, a number outside it is refused.

### Lists and entries

A list is an array of entries. An entry is a string, its text, or an object:

| Key | Holds | For |
|---|---|---|
| `text` | a string | Required. The entry's text. |
| `value` | a whole number | A number word's digit (0 to 9), or a multiplier's count (2 to 9). |
| `class` | a name | A word's class, when it isn't its detector's. |
| `mode` | `token`, `phrase`, `prefix` or `skeleton` | How a word matches; `token` when absent. |

Which keys an entry may have depends on the detector key that names its list: a number word or a multiplier needs a
`value`, a word may have a `class` and a `mode`, and every other entry is its text alone. A list may be named by several
detectors, and its entries must suit each of them. Every entry's text must hold at least one word (see
<doc:TextScreenFormat#Reading-the-text>), and a number word, a multiplier and a `token`, `prefix` or `skeleton` word
exactly one. A host (in `tlds`, `hosts` and `allowedHosts`) is labels of letters, digits and hyphens joined by single
dots, such as `com`, `co.uk` or `go.example.com`.

### Detectors

Every detector has an `id`, a `type` and a `class`, the class its findings carry. The other keys depend on its type, and
those naming lists hold arrays of list names.

**`digits`**: runs of digits, such as phone numbers.

| Key | Holds | Default |
|---|---|---|
| `minRun` | 1 to 64 | 8: how many digits a number needs. |
| `maxGap` | 0 to 16 | 1: how many characters may sit between two digits. |
| `numberWords` | list names | none: number words, each with its digit as its `value`, that count as digits. |
| `multipliers` | list names | none: words, such as "double", that repeat the digit after them `value` times. |
| `prefixes` | strings of 1 to 8 ASCII digits | none: digits a number may start with before its leading digit. |
| `leading` | digits, 0 to 9 | none: the digits a number may start with, after a prefix; any when absent. |

**`checkedNumber`**: numbers of one length that pass a checksum, such as an identity or a card number.

| Key | Holds | Default |
|---|---|---|
| `length` | 2 to 64 | Required: how many digits the number has. |
| `checksum` | `verhoeff` or `luhn` | Required: the check its last digit makes. |
| `maxGap` | 0 to 16 | 1, as for `digits`. |

**`links`**: links in each of their forms. Each key is optional, and a form whose key is absent isn't looked for.

| Key | Holds | |
|---|---|---|
| `schemes` | ASCII letters then letters and digits, at most 32 | The schemes a link may start with, such as `https`. |
| `tlds` | list names | The endings, of one label or more, a bare domain is found by. |
| `spelledForms` | list names | Endings spelled out, such as "dot com", found with the word before them. |
| `hosts` | list names | Hosts found whatever their ending, such as messaging and short-link hosts. |
| `allowedHosts` | hosts | Hosts not found with or without a scheme, nor the hosts under them, such as the app's own. |

**`email`**: email addresses. `spelledForms` (list names, optional) names the ways the at sign is spelled out, such as
"at" or "(at)".

**`words`**: listed words. `lists` (list names, required) names the lists; each entry matches by its mode, and its
finding carries its own class or the detector's.

**`reservedNames`**: names only an operator may use, such as "support". `lists` (list names, required) names the lists
of names, each matched as whole words.

### Limits

| Key | Holds | Default |
|---|---|---|
| `maxLength` | 1 to 1,000,000 | 20,000: how many characters of a text are read, counted as below; the rest isn't. |
| `maxFindings` | 1 to 10,000 | 100: how many findings are given for a text, the first in their order. |

An app or a server that takes longer texts limits its fields to `maxLength`, or writes a longer one: what's past it
isn't screened.

### The default screen

``TextScreen/contactDetails`` is a document an app starts from. It knows no country's numbers or endings, nor any
language's spelled-out forms; an app adds its own detectors and lists beside these. Its document, here on four lines:

```json
{"detectors":[{"class":"contact","id":"number","maxGap":1,"minRun":8,"type":"digits"},
{"class":"contact","id":"links","schemes":["http","https"],"tlds":["tlds"],"type":"links"},
{"class":"contact","id":"email","type":"email"}],"limits":{"maxFindings":100,"maxLength":20000},
"lists":{"tlds":["com","net","org"]},"v":1}
```

Its `digits` detector lets one character sit between two digits, so a bracket and a space together end a run:
"(1234) 5678" isn't found. An app whose numbers are written that way gives its own `digits` detector a `maxGap` of 2.

## Reading the text

A text is read as its characters: Unicode's extended grapheme clusters, as Swift's `Character` and UAX #29 define them.
Only its first `maxLength` characters are read.

1. **The fold.** Each character is folded alone with NamusKitCore's fold, in no language's case rules: case, accents
   and width are ignored, compatibility forms are plain letters, invisible formatting, variation selectors, skin tones
   and keycaps are left out, and digits in any script are 0 to 9 (the relay vectors' `fold` area holds its cases). One
   exception: a Devanagari nasal with a virama, written as an anusvara because a consonant follows in the next
   character, belongs to its own character. A character can fold to nothing, such as a zero-width space, or to several
   characters, such as "ﬁ".
2. **Folded characters.** Each character's folded text is read as characters again, each remembering the character
   of the text it came from. Everything below reads these folded characters.
3. **Roles.** A folded character is a **digit** when it's one code point whose Unicode numeric value is a whole number
   from 0 to 9 (so "❶" and "五" are digits too); otherwise part of a **word** when its first code point is a letter, a
   mark or a number (general categories L, M and N); otherwise a **separator**: a space, punctuation, a symbol such as
   an emoji, or a control character.
4. **Words.** A word is a run of digits and word characters between separators. A list entry's text is read the same
   way, so it matches a word when their folded texts are the same.
5. **Gaps.** Where a detector counts the characters between two digits, it counts characters of the text as given, not
   folded ones: a family emoji or a flag is one, however many it folds to.

### Digits

A run is read from left to right. Its units are digits, number words (a whole word listed in `numberWords`, standing for
its `value`), and multipliers (a whole word listed in `multipliers`, followed by a digit or a number word, standing for
that digit repeated `value` times). Between two units there may be at most `maxGap` separators; a word that isn't a
number word or a multiplier with its digit, or more separators, ends the run. A digit inside a word still counts, so
"id12345678" holds a run of eight.

A `digits` detector finds a run when its digits, or its digits after one of the `prefixes`, number at least `minRun` and,
when `leading` is given, start with one of the leading digits. A `checkedNumber` detector reads runs of digits alone, with
no number words, and finds a run of exactly `length` digits whose check passes:

- **Luhn**: from the last digit, every second digit is doubled, less 9 when that passes 9; the sum is a multiple of 10.
- **Verhoeff**: the check of the dihedral group D5, with its standard multiplication, permutation and inverse tables;
  the check over all the digits, the last included, is 0.

A finding covers the run from its first unit to its last.

### Links

- **With a scheme**: a listed scheme, as a whole word directly before `://`, then a host of one or more labels.
- **Bare domains**: a host of two or more labels whose last labels are on a `tlds` list, with at least one label before
  them, or whose last labels are on a `hosts` list, with or without labels before them.
- **Spelled out**: the words of a `spelledForms` entry, in order, after another word: "example dot com".

A host is labels of letters, digits and hyphens, joined by single dots, read as far as it goes. A host on
`allowedHosts`, or under one (`www.example.org` under `example.org`), isn't found, with or without a scheme. Spelled-out
forms aren't checked against `allowedHosts`: "example dot org" is found whatever the list holds. A bare domain inside a
link with a scheme is part of that link, not a finding of its own. A finding covers the scheme, when there is one, to
the end of the host; a spelled-out link covers the word before the ending to the ending's last word.

### Email addresses

An address is a name, an at sign and a domain. The name is letters, digits and `.`, `_`, `%`, `+` and `-`, not starting
with a dot; the domain is a host of two or more labels whose last label is two or more letters. Spaces may sit on either
side of the at sign. A spelled-out at sign is the words of a `spelledForms` entry with at least one character between
them and the name, and at least one between them and the domain, each a space, a bracket, or other punctuation or a
symbol that can't be in an address: "name (at) example.org". The "at" in "stay-at-home.com" isn't one. A finding covers
the name to the end of the domain.

### Words

Each entry matches by its mode, on folded words:

- **`token`**: its one word is a whole word of the text.
- **`phrase`**: its words are whole words of the text, in order, with only separators between them.
- **`prefix`**: its one word starts a word of the text, as a stem starts its inflections.
- **`skeleton`**: its one word and a word of the text have one skeleton, each run of a repeated character written once:
  "sweeet" and "swet".

A reserved name matches as a phrase. A finding covers the words matched.

## Findings

A ``TextScreen/Finding`` names its detector's ID and its class, and its range is in the text as given, from the start of
the character its first folded character came from to the end of the character its last came from. Findings come in
the order they start; those starting at one place in the order of their detectors, then the shorter first, then by
class. A detector gives one finding for each class and range, however many entries match there. Different detectors
may find the same text: an email address's domain is also a bare domain. Only the first `maxFindings` are given.

## Bounded work

Every detector reads the folded text from left to right and never backtracks: it looks ahead or back only as far as a
bound the document sets (the `maxGap` characters after a multiplier, the words of a phrase) or to the next separator
(the name before an at sign, the labels of a host). Each such stretch is read only from its edge, never again from a
match inside it, which is why a spelled-out at sign needs a character between it and the name and the domain; so each
character is read a bounded number of times. The work a text takes grows in proportion to the characters read, which
`maxLength` bounds, and a server that screens every text it takes can't be held up by one made to be slow. A reader of
the format that needs a regular expression uses one that runs in linear time, such as RE2, never one that backtracks.

The kit counts its work as steps (one for each character folded, and one each time a detector reads a folded character
or a word), and its tests check that a 10 KB text of any shape takes no more than 4 steps a character for each
detector.

## Relay vectors

The relay vectors' `text-screen` area holds documents, texts and the findings the kit makes of them, each as its
detector's ID, its class and its span in Unicode-scalar offsets into the text as given, the end excluded; and
documents the kit refuses, each with its path and problem. A server that reads this format checks itself against
them.

## Problems

A document that breaks a rule here is refused with a ``TextScreen/DocumentError``: its
``TextScreen/DocumentProblem`` and the JSON Pointer (RFC 6901) of the value it's at, such as `/detectors/0/minRun`,
`/lists/numbers.en/3/value`, or the empty pointer for the whole document. A missing key's pointer is where the key
would be. A screen built in code is checked the same way, at the paths its document would have.

## Writing

``TextScreen/document()`` writes canonical JSON (RFC 8785): keys sorted, no spaces, so one screen is always the same
bytes. It writes `v`, every detector with its numbers (`minRun`, `maxGap`, `length`), its `checksum`, its `lists`, and
only the other arrays that aren't empty; `limits` with both its numbers; and `lists` when there are any, each entry as
its text alone when it has nothing else.
