# Nostr conformance check

NamusKitNostr's tests check it against the specifications' own test vectors. This check goes further: two
independent Nostr implementations verify what NamusKitNostr writes, and NamusKitNostr verifies what each writes, with
the same test keys. They are [nostr-tools](https://github.com/nbd-wtf/nostr-tools), in JavaScript, which writes its
fixtures from the same parts as NamusKitNostr's, and the relay module's Go packages in `relay/`, which write theirs
from parts of their own.

## Run it

You need Node.js 20 or later, with npm; Go 1.26 or later, for the relay module's tests in `relay/`; and a Swift
toolchain that builds the package. From the package's root:

```sh
Tools/nostr-conformance/run.sh [swift test options...]
```

Options go to both `swift test` runs, such as `--scratch-path`. Set `SWIFT="xcrun swift"` to use Xcode's toolchain,
and `NOSTR_CONFORMANCE_DIR` to keep the fixtures in a folder of your choice. The first run installs nostr-tools here,
in `node_modules`, at the exact versions `package-lock.json` pins, without running any package's install scripts. Go
runs with `GOTOOLCHAIN=local`, so the relay module's tests run on the Go you have, and Go never fetches another.

`swift test` alone needs neither: it builds the fixtures and reads them back, but writes nothing, and skips the tests
that read the other implementations' fixtures. In `relay/`, `go test ./...` alone needs neither Node nor Swift: the
relay module's conformance tests build its fixtures and check them, and the ones that write or open fixtures skip.

## What it checks

`run.sh` runs five steps:

1. NamusKitNostr's `ConformanceOutputTests` and `RelayConformanceOutputTests` write its fixtures into
   `namuskit-nostr/`: signed events of every kind class with tags of every shape, both ends of the date range and text
   that needs every JSON escape; NIP-44 version 2 conversation keys and payloads, at each padding step, at the longest
   text the two-byte length carries and beyond it, in the six-byte length; NIP-59 gift wraps with their seals and
   rumors, one with a seal longer than 65,535 bytes; filters with the events each matches; the messages a client and
   a relay send, including the response to a challenge (NIP-42), as a `Relay` sent them; and a count (NIP-45): the
   `COUNT` a client sends, with a filter that searches (NIP-50), and a relay's exact and estimated answers.
2. `check.mjs` verifies each with nostr-tools: event IDs, Schnorr signatures and NIP-19 forms; conversation keys,
   opening each payload and sealing its text again with its nonce; unwrapping each gift wrap with nostr-tools' NIP-59
   and NIP-17 code; each filter's matches; and the messages and the count's answers, by playing them to nostr-tools'
   own relay client, whose `COUNT` must be the one NamusKitNostr sent. It
   checks that it refuses changed values too, and that each fixture holds the cases the check is about (every kind
   class, both length forms, a response from every key, and so on), so a list cut short by mistake fails. Then it
   makes the same fixtures with nostr-tools into `nostr-tools/`, with public keys and NIP-19 forms it derives from the
   secrets itself, and verifies its own the same way; its count holds the `COUNT` only, as a client writes no
   answers.
3. The relay module's conformance tests in `relay/nostr`, `relay/seal` and `relay/wrap` run with
   `RELAY_CONFORMANCE_WRITE=1`, on the same folder. They open NamusKitNostr's NIP-44 payloads and gift wraps: each key
   is its seed's, each conversation key is the one both people agree, each payload opens to its text and seals again
   with its nonce to the same payload, and each gift wrap opens for its recipient alone, under the default limits, to
   its rumor from its sender, dated within the spread. Then they write the module's own into `relay-go/`:
   `events.json`, signed events of every kind class; `nip44.json`, conversation keys and payloads of text from one
   byte to past the two-byte length; and `gift-wraps.json`, a direct message, the copy for its sender, a long message,
   and one whose seal is longer than the two-byte length carries. These name each person by the seed their key comes
   from, and give the public key, with no secret key or nsec; the events give no NIP-19 note, and the rumors are in
   the gift wraps.
4. NamusKitNostr's `ConformanceInputTests` verify nostr-tools' fixtures: they check that each holds every case the
   output tests wrote, by name; read its keys' NIP-19 forms, read its events, open and seal its payloads, unwrap its
   gift wraps, match its filters, and read its messages and its `COUNT`. They verify the relay module's too: its keys
   as the seeds', its events, its payloads, opened and sealed again, and its gift wraps, unwrapped through a signer,
   and check that each holds the cases the check is about. Each entry is checked on its own, so every one
   NamusKitNostr refuses is reported by name.
5. The publish guard (`Tools/publish-guard/guard.py`) reads every fixture in its tree mode, as CI reads the
   repository, so a fixture holding more than the keys and texts the tests made, such as a path into a home folder or
   an email address, fails the run.

A test that skips fails the run, among the relay module's tests and NamusKitNostr's input tests: each skips only when
it hasn't the fixtures it reads, or, in the relay module, isn't told to write, so a skip is a check not made.

Every protocol value in a fixture is the exact JSON text its implementation wrote, so each side reads the bytes that
would go over the wire. The fixtures' shapes are in `Tests/NamusKitNostrTests/Atoms/Conformance.swift`, and the
count's in `Conformance+Count.swift` beside it; the relay module's conformance tests write and read the same shapes.
Their keys come from NamusKitTesting's test seeds, from which the relay module's `nostrtest` package works out the
same keys; they're public, and must never protect anything.

## Known differences

NamusKitNostr and nostr-tools differ where the specifications leave room. The check doesn't cover these cases:

- **How long a NIP-44 text may be.** The current NIP-44 text carries text of 65,536 bytes and more with a six-byte
  length (two zero bytes, then four for the length), up to 4,294,967,295 bytes, and leaves each implementation to set
  its own maximum. nostr-tools 2.26.1 seals and opens up to that. NamusKitNostr's limits are its own
  (`ConversationKey.Limits`): it opens up to 1 MiB of text in either form, so it opens nostr-tools' longer payloads and
  gift wraps, and it seals up to 65,535 bytes, which every reader opens, unless an app raises the limit. The check
  raises it so that nostr-tools verifies the six-byte form both ways; `ConformanceInputTests` opens nostr-tools' and
  the relay module's under the default limits. The published test vectors (`nip44.vectors.json`) still list 65,536
  bytes as too long to seal, which the default sealing limit keeps to.
- **Empty tags.** nostr-tools accepts a tag with no strings (`[]`). NIP-01 says each tag is an array of one or more
  strings, and NamusKitNostr refuses such an event.
- **The relay URL in a challenge response (NIP-42).** nostr-tools writes the relay URL normalized
  (`wss://relay.example.com/`), and NamusKitNostr writes it as the app gave it. Relays compare them normalized, as
  NIP-42 suggests, and the check does too.

## Updating nostr-tools

`package.json` pins one exact version. To move to another, read its changes, then:

```sh
cd Tools/nostr-conformance
npm install --ignore-scripts --save-exact nostr-tools@<version>
```

and commit `package.json` with `package-lock.json`.

## Credits

The check relies on [nostr-tools](https://github.com/nbd-wtf/nostr-tools), by fiatjaf and its contributors, released
into the public domain under the [Unlicense](https://unlicense.org). It brings Paul Miller's
[noble](https://paulmillr.com/noble/) cryptography (`@noble/curves`, `@noble/hashes`, `@noble/ciphers`) and
[scure](https://github.com/paulmillr/scure-base) encodings (`@scure/base`, `@scure/bip32`, `@scure/bip39`), each under
the MIT licence. Thank you.

Only this check uses them, from `node_modules`, which isn't committed. Nothing from nostr-tools or its dependencies
ships in NamusKitNostr or any other kit.
