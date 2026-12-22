# ``NamusKitAI``

On-device generative AI through Apple's Foundation Models: availability, sessions, structured output, tools, safe
prompt templates, and a scripted model for tests.

## Overview

Features depend on the ``GenerativeModel`` protocol. The app passes in ``OnDeviceModel``, the model built into the
operating system, which runs on the device so prompts and responses never leave it, except what the app's own tools
send. Tests pass in
``ScriptedModel``, which gives scripted replies and records what it was asked, so they never need the real model.

Every failure is an ``AIError`` whose cases say what went wrong, such as a guardrail violation, a session past the
model's context size or a language the model doesn't support. None of them carries prompt or response text.
``AIError/isRetryable`` says whether asking again might help, and ``AIError/retryAfter`` how long to wait when the
system said.

To see what the model does, give ``OnDeviceModel`` the app's NamusKitCore `Log`. Under the "ai" category it writes
each session opened and each response asked for, then how the response ended: given, cancelled, turned away for
options out of range, or failed, naming the error by its type and case, or its domain and code. It never writes
instructions, a prompt, a response, or a tool's name or arguments.

## Getting started

### Check that the model can respond

Import Foundation Models beside the kit. The kit works with Foundation Models' own `@Generable`, `@Guide`, `Tool` and
`GeneratedContent`, and doesn't import them for you.

```swift
import FoundationModels
import NamusKitAI

let model: any GenerativeModel = OnDeviceModel()

switch await model.availability {
case .available:
    showWritingHelp()
case .unavailable(.notReady):
    showGettingReady()        // downloading: ask again later
case .unavailable:
    break                     // not on this device, or turned off: offer nothing
}
```

### Ask for text

Put what the model should do in the session's instructions, which you write, and people's words in the prompt.

```swift
let session = model.makeSession(instructions: "Suggest a short, friendly title for the note you're given.")
let title = try await session.respond(to: note)
```

Use a new session for each independent task: a session remembers every prompt and response, and they all count
against the model's context size.

### Show the response as it's written

```swift
for try await text in session.streamResponse(to: note) {
    preview = text            // the whole response so far
}
```

### Ask for structured content

Declare a type with the Foundation Models `@Generable` macro and the model fills it in.

```swift
@Generable
struct Trip {
    @Guide(description: "A short name for the trip")
    var name: String
    @Guide(description: "Places to visit, in order", .count(3))
    var stops: [String]
}

let trip = try await session.respond(to: request, generating: Trip.self)
```

### Give the model tools

A tool is a Foundation Models `Tool`. The model calls it while it responds, and uses what it returns.

```swift
struct WeatherTool: Tool {
    let name = "weather"
    let description = "Gets today's weather for a city."

    @Generable
    struct Arguments {
        @Guide(description: "The city")
        var city: String
    }

    func call(arguments: Arguments) async throws -> String {
        try await forecasts.today(in: arguments.city)
    }
}

let session = model.makeSession(instructions: "Answer questions about the weather.", tools: [WeatherTool()])
```

To let the model work around a problem, such as a city it can't find, return a description of it from the tool;
a tool that throws fails the whole response with ``AIError/toolFailed(name:)``.

Which tool the model calls, and with what arguments, is the model's output, shaped by everything the session reads:
a message from someone else in the prompt can ask for a call and choose what it passes. In a session that reads other
people's words, give the model only tools that read, have the person confirm anything a tool would change or send for
them, and keep in mind that what a tool sends, such as the city above, leaves the device.

### Fill prompts safely

``PromptTemplate`` checks that every placeholder gets a value and every value has a placeholder, and puts values in
without reading them as template text. It removes from values the characters known to hide text or change its order:
control characters other than tabs, bidirectional embeddings, overrides and isolates, tag characters outside the flags
written with them, and variation selectors that vary nothing, such as a run of them after an emoji. One character
keeps at most 31 scalars, so a run of combining marks can't hide length in it, and a value can be cut to a number of
characters, which reads no further.

```swift
let summary = try PromptTemplate("Summarise this message in one sentence:\n\n{{message}}", maximumValueLength: 2_000)
let reply = try await session.respond(to: summary.filled(with: ["message": message]))
```

### Test without the model

```swift
let model = ScriptedModel(replies: [.text("Weekend in Pune")])
let title = try await TitleSuggester(model: model).title(for: note)

#expect(title == "Weekend in Pune")
#expect(await model.requests.map(\.prompt) == [note])
```

Script failures with ``ScriptedModel/Reply/failure(_:)``, tool calls with
``ScriptedModel/Reply/callTool(named:arguments:then:)``, and a reply that never comes with
``ScriptedModel/Reply/pendingUntilCancelled``.

## Topics

### Models

- ``GenerativeModel``
- ``OnDeviceModel``
- ``ScriptedModel``
- ``ModelAvailability``

### Sessions

- ``ModelSession``
- ``ResponseOptions``
- ``TextStream``

### Prompts

- ``PromptTemplate``

### Errors

- ``AIError``
