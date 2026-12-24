# ``NamusKitTesting``

Test doubles for apps built on the kits: clocks you move by hand, stores that fail on demand, a fake HTTP server, a
fake signer, keys from a seed, and sample data.

## Overview

> Important: This kit is for test targets only. Link it to your test targets, never to an app, extension or framework
> that ships: its keys come from public seeds, and its server answers requests meant for the network.

The kits take their time, storage and network through seams: a `some Clock<Duration>` and a `now` closure, Core's
`SecretStore`, `KeyValueStore` and `FileStore`, and API's `NetworkRoute`. This kit fills those seams for tests, so an
app's own tests run fast, the same way every time, and without the network, the keychain or the disk.

- **Everything in NamusKitCoreTesting.** The doubles for Core's seams live there, so tests that need only those build
  with Core alone, and this kit gives them too: `ManualClock` and `ImmediateClock`, `FaultInjectingSecretStore` and
  `FaultInjectingFileStore`, `SeededRandomNumberGenerator` and `SampleText`.
- **A fake server.** ``StubServer`` answers requests inside the process with ``StubResponse``s, records each
  ``RecordedRequest``, and delays answers on the test's clock. ``StubServer/makeRoute()`` gives a route for an
  `APIClient`.
- **A fake signer.** ``FakeSigner`` stands in for a NamusKitNostr signer that keeps its key elsewhere: it answers as
  its key after a delay on the test's clock, or refuses, times out, or answers with a wrong signature or key, as the
  test says, and records each request. Its signatures are the same on every run, so files that hold them don't change.
- **Keys from a seed.** `Identity(testSeed:)`, `SigningKey(testSeed:)`, `PrivateAgreementKey(testSeed:)`,
  `SecretKey(testSeed:)` and NamusKitNostr's `PrivateKey(testSeed:)` give the same keys every run, so tests can name
  their people.
- **A fake App Attest service.** ``FakeAppAttest`` stands in for the device's App Attest service behind
  NamusKitIdentity's `InstallAttestation`: it gives scripted key IDs and proofs, fails the calls a test scripts to
  fail, says whether the device can attest as the test sets it, and records each call with its client-data hash.

The other kits ship doubles of their own, which this kit doesn't repeat: NamusKitCore's `InMemorySecretStore`,
`InMemoryKeyValueStore`, `InMemoryFileStore` and `InMemoryLogSink`, which records log entries, and NamusKitAI's
`ScriptedModel`, which gives scripted replies in place of a language model.

## Getting started

Add the kit to your test target only:

```swift
.testTarget(name: "MyAppTests", dependencies: ["MyApp", .product(name: "NamusKitTesting", package: "NamusKit")])
```

The kit builds the kits it gives doubles and seed keys for: Core, Identity (with Wire, which Identity builds on), API
and, for `PrivateKey(testSeed:)` and ``FakeSigner``, NamusKitNostr, which brings NamusKitRealtime and the secp256k1
library with it. They build with your test target even when its tests don't use them; a test target that needs only
the clocks and the stores links NamusKitCoreTesting instead.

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
let identities = KeyRing<Identity>(secrets: secrets, namespace: "identities")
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

### A fake HTTP server

- ``StubServer``
- ``StubResponse``
- ``RecordedRequest``

### A fake signer

- ``FakeSigner``

### A fake App Attest service

- ``FakeAppAttest``
