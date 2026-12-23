# ``NamusKitCore``

The base every kit builds on: logging, secrets, settings, files, a registry kits add themselves to, a data wipe,
diagnostics, a stopwatch on an injected clock, and the identifier kits know a person by.

## Overview

NamusKitCore keeps no global state. Each part is a value or an object the app creates once and passes to the code
that needs it, and each store sits behind a protocol with an in-memory twin, so tests run without the keychain, the
app's defaults or the disk.

- **Logging.** ``Log`` writes entries under a category to a ``LogSink``: the system log, an in-memory buffer, or
  several at once. A ``LogMessage`` writes numbers, Booleans, durations and levels as they are, and errors without
  their descriptions (a ``LoggableError`` adds safe details of its own). Identifiers interpolated with `redacted:`,
  numeric ones too, become short salted hashes, and any other text must be marked `public:`, so nothing reaches a log
  by accident. ``SystemLogSink`` keeps messages private in the system log unless the app makes it public.
- **Secrets, settings and files.** ``KeychainSecretStore``, ``UserDefaultsKeyValueStore`` and ``DiskFileStore``, with
  ``InMemorySecretStore``, ``InMemoryKeyValueStore`` and ``InMemoryFileStore`` for tests.
- **The registry.** Kits add entries, such as wipe steps, to a ``Registry`` at start-up, and the app reads each kind
  back where it needs it, so a kit never needs to know the kits above it.
- **Settings a kit declares.** A kit at any layer declares the settings a person can change as ``Setting`` values in a
  ``SettingsSection`` it adds to the registry: switches, choices, numbers, text, links, actions and values to read,
  each with a ``SettingKey``, a default and the rules its values follow. NamusKitSettingsUI's model shows and stores
  them, and the kit follows the person's values through the ``SettingsReader`` the app passes it.
- **The data wipe.** ``DataWipe`` erases everything the kits registered, phase by phase, gives up on a step that runs
  past its time limit, and at the next launch runs again only the steps that hadn't finished. It first withdraws what
  the app put on servers, and by default erases nothing while a withdrawal fails (``DataWipe/WithdrawRule``).
- **Diagnostics.** ``InMemoryLogSink`` keeps the most recent entries, which export as JSON Lines.
- **Time.** ``Stopwatch`` reads an injected clock as the time since it started, so code can keep, compare and wait
  for moments as plain durations, whatever the clock's `Instant` type, and tests can move the clock by hand. Every
  kit keeps the clock it's given as a stopwatch, even one it only waits on. ``Deadline`` holds work to a time limit
  on that clock: the caller stops waiting when the limit passes or its task is cancelled, and tells the two apart,
  without waiting for work that ignores its cancellation. ``Backoff`` says how long to wait before trying something
  again: waits that grow up to a longest one, each made partly random from a number the caller passes.
- **People.** ``PersonID`` names a person by the app's own identifier for them, which kits compare and hand back to
  the app for a name or a photo. A kit never shows one, and a log writes it only with `redacted:`.

## Getting started

Create the stores and the log once, where the app starts:

```swift
import NamusKitCore

let settings = UserDefaultsKeyValueStore()
let secrets = KeychainSecretStore(service: "com.example.app")
let files = DiskFileStore(
    directory: .applicationSupportDirectory.appending(path: "Data"),
    protection: .completeUntilFirstUserAuthentication
)

let diagnostics = InMemoryLogSink(capacity: 5_000)
let log = Log(
    category: "app",
    sink: FanOutLogSink([SystemLogSink(subsystem: "com.example.app"), diagnostics]),
    redactor: Redactor(keepingSaltIn: secrets, key: "log.salt")
)
log.info("Started on \(redacted: deviceID)")
```

Give code that logs, a kit's types included, a ``Log`` through its initialiser, with ``Log/disabled`` as the default.
It writes under a category of its own on a copy, and never takes a ``LogSink``, so every entry passes through the
log's redactor, error summaries, minimum level and clock:

```swift
public struct Uploader {
    private let log: Log

    public init(log: Log = .disabled) {
        var log = log
        log.category = "uploads"
        self.log = log
    }
}

let uploader = Uploader(log: log)
```

The kit's own services take a log the same way. ``DataWipe``, ``DiskFileStore``, ``KeychainSecretStore`` and
``UserDefaultsKeyValueStore`` write what they read, write, run and remove, and what fails, under "core.data-wipe",
"core.disk-files", "core.keychain" and "core.user-defaults", with step IDs, paths and keys redacted. A redactor that
keeps its salt says under "core.redactor" whether it found, made or couldn't keep one, so whoever reads a log knows
when its tokens can't be matched with an earlier launch's. Give it a log without a redactor, as the app's log doesn't
exist yet:

```swift
let startup = Log(category: "app", sink: sink)
let redactor = Redactor(keepingSaltIn: secrets, key: "log.salt", log: startup)
let log = Log(category: "app", sink: sink, redactor: redactor)
let files = DiskFileStore(directory: directory, log: log)
```

Collect what each part of the app adds. Before anything else starts, finish a wipe the app was closed during, or
that had a step fail: ``DataWipe/resume()`` runs only the steps that hadn't finished. Until it completes, don't start
the app's usual work, which could save data a step then erases:

```swift
var registry = Registry()
registry.add(DataWipe.Step("files") { try files.removeAll() })
registry.add(DataWipe.Step("secrets", phase: .finish) { try secrets.removeAll() })

let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: settings)
if wipe.isPending {
    let report = await wipe.resume()
    log.notice("Resumed a wipe; complete: \(report.isComplete)")
    guard report.isComplete else {
        // Say that erasing hasn't finished and offer to try again, instead of starting up.
        return
    }
}
```

When the person asks to erase everything, ``DataWipe/run(withdrawing:)`` runs every step.

Share what the log kept, for example from a support screen:

```swift
let export = diagnostics.entries.jsonLines()
```

In tests, use the in-memory stores and an ``InMemoryLogSink``, and give the ``Log`` a fixed clock:

```swift
let sink = InMemoryLogSink()
let start = Date(timeIntervalSince1970: 0)
let log = Log(category: "test", sink: sink, minimumLevel: .debug, now: { start })
```

## Topics

### Logging

- ``Log``
- ``LogMessage``
- ``LogLevel``
- ``LogEntry``
- ``LogSink``
- ``LoggableError``
- ``SystemLogSink``
- ``InMemoryLogSink``
- ``FanOutLogSink``
- ``Redactor``

### Secrets

- ``SecretStore``
- ``KeychainSecretStore``
- ``InMemorySecretStore``

### Settings

- ``KeyValueStore``
- ``UserDefaultsKeyValueStore``
- ``InMemoryKeyValueStore``

### Files

- ``FileStore``
- ``DiskFileStore``
- ``InMemoryFileStore``

### Time

- ``Stopwatch``
- ``Deadline``
- ``Backoff``

### Composing an app

- ``Registry``
- ``DataWipe``
- ``DataWipe/WithdrawRule``

### Settings a kit declares

- ``Setting``
- ``SettingKey``
- ``SettingValue``
- ``SettingOption``
- ``SettingCondition``
- ``SettingActionRole``
- ``SettingsSection``
- ``SettingsReader``

### People

- ``PersonID``

### Errors

- ``CoreError``
