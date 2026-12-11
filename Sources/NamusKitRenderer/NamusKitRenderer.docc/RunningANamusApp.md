# Running a Namus app

Load a project from the app's bundle, register what the renderer draws, and show it in a host view.

## Overview

A Namus project lives in a folder of the app's bundle, `Namus` unless the app names another. The renderer adds what
it draws to the registry NamusKitLanguage builds its vocabulary from, so a definition validates only when this
renderer can draw every node in it.

### Register, load and host

With NamusKitApp, add an ``AppHostModule``. It registers the renderer's components and the adapters you give it, then
loads and validates the project when the app starts, against everything every module registered:

```swift
var adapters = ComponentAdapters()
try adapters.add(ComponentAdapter(videoTileSchema) { node in
    VideoTile(title: node.properties.text("title") ?? "") { node.perform("tap") }
})

let renderer = AppHostModule(configuration: RendererConfiguration(
    adapters: adapters,
    capabilities: CapabilityPolicy(allowing: ["message.send"]),
    data: messageSources,
    keptState: preferences
))
let model = AppModel(modules: [messagesModule, renderer])
renderer.app.inAppLinks = RouteLinkOpener(model)
```

Then draw it with `AppHost(renderer.app)`. While the project loads the host shows progress; when it can't be loaded it
says the app couldn't start and offers Try Again.

Without NamusKitApp, register into a `Registry` yourself, load with `AppLoader`, and give the result to a
``HostedApp``, which owns its runs and the state they keep. Add its data wipe step to the same registry, and draw it
with ``AppHost``:

```swift
var registry = Registry()
adapters.register(into: &registry)
let vocabulary = Vocabulary(registry: registry)
let app = try await AppLoader(vocabulary: vocabulary).load(from: .main)
let hosted = HostedApp(app: app, configuration: configuration)
hosted.register(into: &registry)
let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: settings)
// In the scene:
AppHost(hosted)
```

### State

Each piece of state lives in its own observed cell, so a view that reads `screen.quantity` draws again when the
quantity changes and at no other time. Every write, from an action or a control's binding, is held to its declaration:
its type, its range and its length. A write that doesn't fit is refused and logged, and the state keeps its value.
App state declared `persist` is kept in the `KeyValueStore` you pass as `keptState`, under one key per app, and
the ``HostedApp`` running it owns that key and its data wipe step on both paths:

- An ``AppHostModule`` keys the state by its own identifier and folder, and adds its hosted app's step when the app
  model collects the modules' registrations, so a wipe erases the state whether or not the project has loaded.
- A ``HostedApp`` you make from an app you loaded keys it by the app's identifier, and you add its step with
  ``HostedApp/register(into:)``.

Either way, a `keptStateKey` in the configuration chooses the key instead. While the app runs, the wipe also puts
its kept values back to their initial ones, so a later write keeps only what was written after the wipe. Erase kept
state only through the step: removing its key from the store yourself leaves the running app's values in place, and
its next write keeps them again.

### Data

Each screen's sources are asked for through the ``DataSourceLoader`` you give, with arguments computed in the
screen's scope. A loader reports a stream of ``DataSourceState``s: loading, loaded, empty or failed. `DataPhase` nodes
draw the slot for the phase, and `data.reload` and `data.loadMore` call the loader again, which reports the new state
through the stream it keeps open while the screen shows. ``InMemoryDataSources`` reports fixed states, again on each
reload, for previews and tests.

The host starts the app when it appears and stops it when it disappears: sources stop listening while it's hidden and
start again when it shows, and every screen keeps its state. Action lists belong to the screen that started them, and
end when it leaves every stack, unless the list's own navigation took it away. Every list ends when the host lets the
app's run go, a list still running as its screen leaves too.

A list that runs as its screen leaves may write state and call capabilities, but never navigates, shows an alert or
asks about a link. A screen's `disappear` list runs that way, whether the screen left or is only covered, and so does
the rest of a list whose own `navigate.back` or `navigate.dismiss` took its screen away: in
`[navigate.back, state.set app.lastViewed]` the write still happens, and so does a `finally` after a `then` that
dismissed the screen.

### Actions and capabilities

Actions run in order. `state.set`, `state.reset`, navigation, alerts, theme choice and `run` stay inside the app.
Anything that reaches outside it is a capability, and each is checked before it runs, in this order:

1. The manifest declares it.
2. A kit registered it, or it's one the renderer provides.
3. The ``CapabilityPolicy`` in the configuration allows it.
4. A person's own action started it, unless its kit allows any event and it has no effect a person must start.
5. Its arguments fit its parameters. (That a sensitive value goes only to a parameter that takes one is proved
   earlier: a project that breaks it never loads.)
6. It isn't already running, when it runs one call at a time.

The first check that fails refuses it, with a ``Refusal``. An action's `catch` runs with `error.kind`; when it has
none, the screen says the action isn't available or didn't work. A node's event runs one list at a time, so a second
tap while the first list still runs is dropped.

`link.open` opens a link of the manifest: in the app through your ``InAppLinkOpener`` (``RouteLinkOpener`` goes
through NamusKitApp's `AppModel`), or, once the person confirms, outside it through SwiftUI's `openURL`. The question names the host the link
really reaches, as NamusKitUI's `LinkDestination` reads it: in its ASCII form, so an internationalised look-alike can't
pass for a trusted name, and an IPv4 address written in shorthand as its dotted quad.

### Words and themes

Words come from the String Catalog table the manifest names, through the ``StringTable`` you give;
``BundleStringTable`` reads the app's bundle. Formats are held to a safe set of specifiers, and each argument is
formatted for the person's locale. Themes are NamusKitUI's families in the brand's colours; a brand whose colours
don't read falls back to its family's own.

### Fallbacks

A node the renderer can't draw, because no adapter draws its type or a required property has no value, shows the
node's `fallback`, or a neutral placeholder that keeps the layout and tells VoiceOver something is missing. The
remote gate's verdicts are honoured as the validator left them: a node a remote setting gates holds no action that
reaches outside the app, so the renderer only evaluates its condition.

### What it writes to the log

The renderer writes through the `Log` in its configuration, under "renderer" and its parts:

- "renderer.screens": each screen shown and hidden, at notice;
- "renderer.navigation": each move between screens, at notice, and moves refused, at warning;
- "renderer.actions": each list run, at info; each capability refused, at warning; each failure, at error;
- "renderer.nodes": each fallback drawn and each row dropped, by node path, at warning;
- "renderer.state": each write, at debug, and each write refused, at warning;
- "renderer.data": each source's phase, at debug, and each failure;
- "renderer.host": loading the app.

It never writes a value, a word or an argument: identifiers, counts, kinds and paths only.
