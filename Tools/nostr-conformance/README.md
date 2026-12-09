# Nostr conformance check

NamusKitNostr's tests check it against the specifications' own test vectors. This check goes further: an
independent Nostr implementation, [nostr-tools](https://github.com/nbd-wtf/nostr-tools), verifies what NamusKitNostr
writes, and NamusKitNostr verifies what nostr-tools writes, from the same parts and the same test keys.

## Run it

You need Node.js 20 or later, with npm, and a Swift toolchain that builds the package. From the package's root:

```sh
Tools/nostr-conformance/run.sh
```

Options go to `swift test`, such as `--scratch-path`. Set `SWIFT="xcrun swift"` to use Xcode's toolchain, and
`NOSTR_CONFORMANCE_DIR` to keep the fixtures in a folder of your choice. The first run installs nostr-tools here, in
`node_modules`, at the exact versions `package-lock.json` pins, without running any package's install scripts.

`swift test` alone doesn't need Node: it builds the fixtures and reads them back, but writes nothing, and skips the
tests that read nostr-tools' fixtures.

## What it checks

`run.sh` runs three steps:

1. NamusKitNostr's `ConformanceOutputTests` and `RelayConformanceOutputTests` write its fixtures into
   `namuskit-nostr/`: signed events of every kind class with tags of every shape, both ends of the date range and text
   that needs every JSON escape; NIP-44 version 2 conversation keys and payloads, at each padding step and the longest
   text; NIP-59 gift wraps with their seals and rumors; filters with the events each matches; and the messages a client
   and a relay send, including the response to a challenge (NIP-42), as a `Relay` sent them.
2. `check.mjs` verifies each with nostr-tools: event IDs, Schnorr signatures and NIP-19 forms; conversation keys,
   opening each payload and sealing its text again with its nonce; unwrapping each gift wrap with nostr-tools' NIP-59
   and NIP-17 code; each filter's matches; and the messages, by playing them to nostr-tools' own relay client. It
   checks that it refuses changed values too. Then it makes the same fixtures with nostr-tools into `nostr-tools/`, and
   verifies its own the same way.
3. NamusKitNostr's `ConformanceInputTests` verify nostr-tools' fixtures: they read its events, open and seal its
   payloads, unwrap its gift wraps, match its filters, and read its messages.

Every protocol value in a fixture is the exact JSON text its implementation wrote, so each side reads the bytes that
would go over the wire. The fixtures' shapes are in `Tests/NamusKitNostrTests/Atoms/Conformance.swift`. Their keys come
from NamusKitTesting's test seeds; they're public, and must never protect anything.

## Known differences

The two implementations differ where the specifications leave room. The check doesn't cover these cases:

- **NIP-44 text longer than 65,535 bytes.** The current NIP-44 text adds an extended length prefix for longer text,
  and nostr-tools 2.26.1 seals and opens it. NamusKitNostr refuses text above 65,535 bytes, as the published test
  vectors (`nip44.vectors.json`) still do, and as the specification allows an implementation's own maximum. So
  NamusKitNostr can't open a payload, or a gift wrap whose seal is that long, that nostr-tools sealed from longer text.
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
