# ``NamusKitTesting``

Test doubles for apps built on the kits: clocks you move by hand, stores that fail on demand, a fake HTTP server, keys
from a seed, and sample data.

## Overview

> Important: This kit is for test targets only. Link it to your test targets, never to an app, extension or framework
> that ships: its keys come from public seeds, and its server answers requests meant for the network.

The kits take their time, storage and network through seams: a `some Clock<Duration>` and a `now` closure, Core's
`SecretStore`, `KeyValueStore` and `FileStore`, and API's `NetworkRoute`. This kit fills those seams for tests, so an
app's own tests run fast, the same way every time, and without the network, the keychain or the disk.

- **Clocks.** ``ManualClock`` moves only when the test moves it, and tells the test when code has started waiting.
  ``ImmediateClock`` ends every sleep at once and records how long it asked for. Both stand for a ``ManualClock/date``
  too, for the `now` closures that date entries and records.
- **Stores that fail.** ``FaultInjectingSecretStore`` and ``FaultInjectingFileStore`` keep data in another store and
  fail the operations a test picks, with the error it picks, as a keychain or disk does while the device is locked or
  full. They count every call.
- **A fake server.** ``StubServer`` answers requests inside the process with ``StubResponse``s, records each
  ``RecordedRequest``, and delays answers on the test's clock. ``StubServer/makeRoute()`` gives a route for an
  `APIClient`.
- **Keys from a seed.** `Identity(testSeed:)`, `SigningKey(testSeed:)`, `PrivateAgreementKey(testSeed:)`,
  `SecretKey(testSeed:)` and NamusKitNostr's `PrivateKey(testSeed:)` give the same keys every run, so tests can name
  their people.
- **Sample data.** ``SeededRandomNumberGenerator`` repeats its numbers and bytes for a seed, and ``SampleText`` holds
  text that breaks code assuming one byte per character, left to right.

The other kits ship doubles of their own, which this kit doesn't repeat: NamusKitCore's `InMemorySecretStore`,
`InMemoryKeyValueStore`, `InMemoryFileStore` and `InMemoryLogSink`, which records log entries, and NamusKitAI's
`ScriptedModel`, which gives scripted replies in place of a language model.

## Getting started

Add the kit to your test target only:

```swift
.testTarget(name: "MyAppTests", dependencies: ["MyApp", .product(name: "NamusKitTesting", package: "NamusKit")])
```

The kit builds the kits it gives doubles and seed keys for: Core, Identity (with Wire, which Identity builds on), API
and, for `PrivateKey(testSeed:)`, NamusKitNostr, which brings NamusKitRealtime and the secp256k1 library with it. They
build with your test target even when its tests don't use them.

### Time a retry by hand

```swift
import NamusKitAPI
import NamusKitTesting
import Testing

@Test func aBusyServerIsAskedAgainAfterItsRetryAfter() async throws {
    let clock = ManualClock()
    let server = StubServer(
        responses: [.status(503, headers: ["Retry-After": "5"]), try .json(Profile(name: "Ada"))],
        clock: clock
    )
    let client = APIClient(baseURL: server.baseURL, route: server.makeRoute(), timeout: nil, clock: clock)

    let profile = Task { try await client.send(.profile) }
    await clock.waitForSleepers(count: 1)        // the client is waiting to retry
    #expect(server.requests.count == 1)
    clock.advance(by: .seconds(5))
    #expect(try await profile.value.name == "Ada")
    #expect(server.requests.count == 2)
}
```

### Fail a store the way a locked device does

```swift
let secrets = FaultInjectingSecretStore()
secrets.fail([.load, .save], with: CoreError.deviceLocked)
let identities = IdentityStore(secrets: secrets)
await #expect(throws: CoreError.deviceLocked) { try await identities.loadOrCreate(named: "main") }
secrets.stopFailing()
```

### Name the people in a test

```swift
let alice = Identity(testSeed: "alice")
let bob = Identity(testSeed: "bob")
let sealed = try alice.seal(Data("hi".utf8), to: bob.publicIdentity)
let (opened, sender) = try bob.open(sealed)
#expect(sender == alice.publicIdentity)
```

## Topics

### Clocks

- ``ManualClock``
- ``ImmediateClock``
- ``TestInstant``

### Stores that fail

- ``FaultInjectingSecretStore``
- ``FaultInjectingFileStore``

### A fake HTTP server

- ``StubServer``
- ``StubResponse``
- ``RecordedRequest``

### Sample data

- ``SeededRandomNumberGenerator``
- ``SampleText``
