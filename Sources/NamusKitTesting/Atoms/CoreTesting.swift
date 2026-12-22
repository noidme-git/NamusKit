// The doubles for Core's seams (the clocks, the stores that fail, the waiters, the sample data) live in
// NamusKitCoreTesting, which builds with Core alone, so the base kits' tests can use them without building Nostr and
// secp256k1. This kit gives them too: a test target that imports NamusKitTesting gets every double, as before.
@_exported import NamusKitCoreTesting
