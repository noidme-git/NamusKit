# Contributing to NamusKit

Thank you for helping. Read [docs/KITS.md](docs/KITS.md) first: it maps the kits and their layers, and sets the rules
every kit follows, from naming and the five folder levels to logging and tests.

## Build and test

```sh
swift build
swift test
```

Tests use Swift Testing, with injected clocks and in-memory stores: no network, no sleeps and no real keychain. A test
sits at the same level as the code it drives, under `Tests/<Kit>Tests/`. Add a test that fails before your change and
passes after it.

## Cross-check NamusKitNostr with nostr-tools

NamusKitNostr is also checked against an independent Nostr implementation,
[nostr-tools](https://github.com/nbd-wtf/nostr-tools), in both directions: nostr-tools verifies the events, NIP-44
payloads, gift wraps, filters and messages NamusKitNostr writes, and NamusKitNostr verifies the same made by
nostr-tools. Run it after changing NamusKitNostr, with Node.js 20 or later installed:

```sh
Tools/nostr-conformance/run.sh
```

It takes `swift test`'s options, such as `--scratch-path`, and `SWIFT="xcrun swift"` picks Xcode's toolchain. It's a
separate step: `swift test` alone needs no Node, and skips the tests that read nostr-tools' output.
[Tools/nostr-conformance/README.md](Tools/nostr-conformance/README.md) says what it checks and how to move to a newer
nostr-tools. When the check finds a difference, fix it in NamusKitNostr, with a test that fails first.
