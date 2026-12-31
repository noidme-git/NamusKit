# ``NamusKitCoreTesting``

Test doubles for NamusKitCore's seams, built with Core alone: clocks you move by hand, stores that fail on demand,
sample data, and a wait for what the code under test does on its own time.

## Overview

> Important: This kit is for test targets only. Link it to your test targets, never to an app, extension or framework
> that ships.

The kits take their time and storage through Core's seams: a `some Clock<Duration>` and a `now` closure, and Core's
`SecretStore` and `FileStore`. This kit fills those seams for tests, so tests run fast, the same way every time, and
without the keychain or the disk. It depends on NamusKitCore and nothing else, so a test target links it without
building the kits above.

- **Clocks.** ``ManualClock`` moves only when the test moves it, and tells the test when code has started waiting, how
  many sleeps have started and how long each has left. ``ImmediateClock`` ends every sleep at once and records how long
  it asked for. Both stand for a ``ManualClock/date`` too, for the `now` closures that date entries and records.
- **Stores that fail.** ``FaultInjectingSecretStore`` and ``FaultInjectingFileStore`` keep data in another store and
  fail the operations a test picks, with the error it picks, as a keychain or disk does while the device is locked or
  full. They count every call once it returns, so a test that waits for a count finds what those calls saved.
- **Sample data.** ``SeededRandomNumberGenerator`` repeats its numbers and bytes for a seed, and ``SampleText`` holds
  text that breaks code assuming one byte per character, left to right.
- **Waiting.** ``eventually(isolation:_:)`` waits until a condition holds, letting other tasks run, with no bound but
  the suite's time limit, so a busy machine can't end it early and a condition that never holds fails the test.
  ``settle(isolation:)`` lets other tasks run for the settle window, the one wait a check that something didn't
  happen makes, where the work leaves no sign that it has finished.
- **Relay vectors.** ``RelayVectors`` checks the cases a kit's suite makes, for one area of what a relay must do as the
  kits do, against the package's committed `relay-vectors/<area>.json`, which a relay's own tests read; a run writes the
  file only when it sets `NAMUSKIT_WRITE_RELAY_VECTORS=1`.

NamusKitTesting gives every double here too, with the ones that need the kits above: a stub HTTP server, and keys and
identities from a seed. NamusKitCore ships in-memory stores of its own, which this kit doesn't repeat:
`InMemorySecretStore`, `InMemoryKeyValueStore`, `InMemoryFileStore` and `InMemoryLogSink`.

## Getting started

Add the kit to your test target only:

```swift
.testTarget(name: "MyKitTests", dependencies: ["MyKit", .product(name: "NamusKitCoreTesting", package: "NamusKit")])
```

### Time a limit by hand

```swift
import NamusKitCore
import NamusKitCoreTesting
import Testing

@Test func aStepThatDoesntAnswerIsLeftBehindAtItsLimit() async {
    let clock = ManualClock()
    let wipe = DataWipe(steps: [DataWipe.Step("calls", timeLimit: .seconds(2)) { await calls.endAll() }],
                        journal: InMemoryKeyValueStore(), clock: clock)
    let running = Task { await wipe.run() }
    await clock.waitForSleepers(count: 1)        // the step's limit is running
    #expect(clock.nextDeadline == TestInstant(offset: .seconds(2)))
    clock.advance(by: .seconds(2))
    #expect(await running.value.isComplete == false)
}
```

### Fail a store the way a full disk does

```swift
let files = FaultInjectingFileStore()
files.fail([.save], with: CoreError.outOfSpace)
await #expect(throws: CoreError.outOfSpace) { try await drafts.save(draft) }
files.stopFailing()
```

## Topics

### Clocks

- ``ManualClock``
- ``ImmediateClock``
- ``TestInstant``

### Stores that fail

- ``FaultInjectingSecretStore``
- ``FaultInjectingFileStore``

### Sample data

- ``SeededRandomNumberGenerator``
- ``SampleText``

### Waiting

- ``eventually(isolation:_:)``
- ``settle(isolation:)``

### Relay vectors

- ``RelayVectors``
