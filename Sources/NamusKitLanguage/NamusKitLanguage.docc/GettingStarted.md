# Getting started

Register what your kits can do, load the app's definitions at launch, and read content and settings safely.

## Register the vocabulary

Each kit adds what it offers to Core's `Registry` at start-up, beside the service that does the work, and the app adds
its own components and screens the same way. Build the ``Vocabulary`` once from the registry:

```swift
import NamusKitCore
import NamusKitLanguage

var registry = Registry()
registry.add(ComponentSchema("Badge", properties: [.value("count", .integer)]))
registry.add(Capability("message.send",
    parameters: [ParameterDeclaration("conversationID", .id), ParameterDeclaration("text", .string, isSensitive: true)],
    effects: [.communication]) { invocation in
        try await messenger.send(invocation)
        return .null
    })
registry.add(EnumerationType("DeliveryStatus", cases: ["pending", "sent", "delivered", "read", "failed"]))
let vocabulary = Vocabulary(registry: registry, log: log)
```

A registration that breaks the language's rules, or names a capability, component, provider or screen already
registered, is kept out and listed in ``Vocabulary/problems``, and a project checked against such a vocabulary is
refused. A capability that spends money, reaches other people, or uses the camera, the microphone or the location
runs only from a person's own action.

## Load the app

Copy the project folder into the app's bundle, then load it at launch:

```swift
let loader = AppLoader(vocabulary: vocabulary, log: log)
let app = try await loader.load(from: .main)
```

The loader refuses the project unless the lockfile lists every file with its exact digest, then reads every file and
validates the whole app again. A ``LanguageError/invalid(_:)`` carries every ``Diagnostic`` found, errors and
warnings.

## Read content and settings

Content from an endpoint is untrusted: decode it as the type the app declared, with the limits the app was validated
with.

```swift
let decoder = ContentDecoder(app: app, log: log)
let product = try decoder.decode(responseBody, as: .named("Product"))
```

A value your Swift built, such as a kit's records, is no more trusted: rebuild it by the same rules before it's shown
or kept. Rebuilding writes nothing to the log, and says how many list items it dropped.

```swift
let rebuilt = try decoder.rebuild(timeline, as: .list(.named("Message")))
show(rebuilt.value)
```

Remote settings arrive as a signed envelope. Keep the sequence of the last payload you accepted, so an older one can't
roll a setting back:

```swift
let verifier = SettingsVerifier(app: app, log: log)
let settings = try verifier.verify(response, at: .now, lastSequence: store.lastSequence)
store.lastSequence = settings.sequence
```

Build request and link URLs with the app, never by hand, so each value stays one percent-encoded segment:

```swift
let url = try app.url(for: "shop.product", arguments: ["id": .string(productID)])
```

## Check a project in a build tool

```swift
let check = ProjectCheck(vocabulary: vocabulary, log: log)
let report = check.validate(projectAt: folder)
if report.isValid {
    try check.lockfile(forProjectAt: folder).write(to: folder.appending(path: Lockfile.fileName))
}
```

## Logging

Give each type the app's `Log`. The kit writes counts, codes and reasons, never a document's text, content or a
setting's value, under these categories:

| Category | Written by |
|---|---|
| `language.loader` | ``AppLoader`` |
| `language.check` | ``ProjectCheck`` |
| `language.project` | reading a project folder, for the loader and the check |
| `language.reader` | ``DefinitionReader`` |
| `language.validator` | validating a whole project |
| `language.lock` | ``Lockfile`` |
| `language.vocabulary` | ``Vocabulary`` |
| `language.content` | ``ContentDecoder`` |
| `language.settings` | ``SettingsVerifier`` |

Values, formulas and definitions don't log; the code that calls them does.
