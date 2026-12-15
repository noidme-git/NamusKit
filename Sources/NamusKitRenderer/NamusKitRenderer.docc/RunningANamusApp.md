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

Either way, a `keptStateKey` in the configuration chooses the key instead. Writes are saved together at most once
per the limits' `keptStateDelay`, counted from the first write after a save, so someone typing without a pause still
has their writes kept that often; what's left is saved when the app stops or its run ends. A save past
`keptStateBytes` is refused and logged, and the store keeps the last one that fit. Text is measured in Unicode
scalars, as the language counts it.

A wipe ends every run of the app and starts it over: its kept values go back to their initial ones, its screens and
their state go, and its actions and sources end, so nothing written before the wipe is kept again. Erase kept state
only through the step: removing its key from the store yourself leaves the running app's values in place, and its
next save keeps them again.

### Data

Each screen's sources are asked for through the ``DataSourceLoader`` you give, with arguments computed in the
screen's scope. A loader reports a stream of ``DataSourceState``s: loading, loaded, empty or failed. `DataPhase` nodes
draw the slot for the phase, and `data.reload` and `data.loadMore` call the loader again, which reports the new state
through the stream it keeps open while the screen shows. ``InMemoryDataSources`` reports fixed states, again on each
reload, for previews and tests.

A source's arguments follow the state they read: once they've held still on new values for the limits'
`sourceArgumentsDelay`, the source is asked again with a new ``DataSourceRequest``, the old stream ends, and only the
new one reports. A loader ends its work in the stream's `onTermination`.

Every value a loader reports is checked at the door before a screen sees it: NamusKitLanguage's `ContentDecoder`
rebuilds it from the source's declared type by the rules content from the network is held to, so a field nothing
declares is dropped, and its text, numbers, moments, lengths of time, lists and nesting must stay within what content
may hold. An item of a list that doesn't fit is dropped, noted in the log, and the rest show; a value that doesn't fit
as a whole fails the source, which keeps what it showed. A capability's result passes the same door before its `then`
reads it, and one that doesn't fit as a whole fails the call. A reload and a load of more rows each end at the
endpoint's `timeout`, or else the limits' `loadTimeout`.

The host starts the app when it appears and when the scene comes back to the foreground, and stops it when it
disappears or the scene goes to the background: sources stop listening while it's hidden and start again when it
shows, and every screen keeps its state. Given a `NetworkMonitor`, the run follows the device's network, which formulas
read as `env.isOnline` and which makes work that fails while offline fail as `offline`; without one, the device is
assumed online, and `env.isOnline` is true. Action lists belong to the screen that started them, and end when it
leaves every stack, unless the list's own navigation took it away. Every list ends when the host lets the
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
none, the screen says the action isn't available or didn't work, unless it was cancelled or the person declined the
permission prompt it showed, which shows nothing. A node's event runs one list at a time, so a second tap while the
first list still runs is dropped.

A capability that declares a system permission asks for it next, through your ``PermissionRequester``, which answers
with NamusKitUI's `PermissionStatus`: `authorized` and `limited` grant it. A permission the person declined before, or
that something else such as Screen Time doesn't allow, refuses the call as `permissionDenied` without asking; no
prompt shows, so with no `catch` the screen says the action isn't available, and the tap never ends in silence. One
never asked for is asked for only from the person's own action on a screen that still shows: from any other event it
refuses the call as `notUserAction`, since the person declined nothing, and in a list running as its screen leaves
the call is cancelled. A person who declines the prompt refuses the call as `permissionDenied` too, by their own
choice, so with no `catch` nothing is shown. A system that couldn't ask fails it.

Every wait an action makes has a bound. Work outside the app has a timeout on the app's clock: a capability the one
its registration states, or the limits' `capabilityTimeout` when it states none, which also bounds reading the status
of a permission and your ``InAppLinkOpener`` opening a link; a reload, a load of more rows and a fetch of the remote
settings the limits' `loadTimeout`; and any of them that reads an endpoint declaring a `timeout`, that one. Once it
passes, the call fails, its `catch` runs, and its node is free again. A capability that runs one call at a time keeps
its slot until the call really ends, so a second call is refused as busy meanwhile, and a result that comes after the
timeout is dropped and noted. So is one that comes after its list was cancelled, as when the person left the screen,
though no timeout passed. A wait on the person has no timeout, so they're never hurried: a permission's prompt, the
share sheet, a link's question and the system opening the link, and a capability that waits on the person, such as a
purchase whose system sheet they're reading, which states it has no timeout. Each ends when the person answers, or at
once when its screen leaves, even when your seam goes on showing its question.

A run is bounded however its lists fan out: one event's list, with every list it runs, takes at most the limits'
`actionsPerRun` actions and their `timePerRun` on the app's clock, less the time it waits on the person, and yields to
the screen as it goes. The renderer's own Try Again is a run too. Each wait for work outside the app ends by the time
its run has left at the latest, as cancelled, so a time limit longer than `timePerRun` is never reached in a run: the
renderer notes each such limit once, at warning, as it starts the app. A run its budget ends stops where it is, as a
cancelled one does: no `then`, `catch` or `finally` runs after, so a definition mustn't count on its `finally` to
undo state in a run that long. The log says so once, at warning, naming the bound the run reached, `actionsPerRun` or
`timePerRun`, and the screen says the action didn't work, unless the run's list runs as its screen leaves.

A control's `change` list runs only from a person's edit that changed the state it's bound to, never from a
`state.set`, so two fields can't feed each other, and never for an edit that set the value already held, as a
picker's when the person picks the option already chosen.

The renderer provides these capabilities itself, each through a seam in the configuration, and refuses each as
unavailable when the seam is missing:

- `api.send` sends the request an endpoint declares through your ``BackendClient``, and reads its response as the
  endpoint's type for `then`; ``APIBackendClient`` sends it through NamusKitAPI's `APIClient`, one for each backend.
  A response longer than the endpoint's `maxResponseBytes`, or else the app's limit, is refused. ``APIBackendClient``
  has `APIClient` stop reading at that size, so a body that large never fills memory; a client of your own should
  too, where its transport can;
- `share.show` offers words or a link of the manifest, as a ``ShareItem``, through your ``SharePresenter``;
- `permission.request` asks for a permission through your ``PermissionRequester``.

`link.open` opens a link of the manifest: in the app through your ``InAppLinkOpener`` (``RouteLinkOpener`` goes
through NamusKitApp's `AppModel`), refused as unavailable when you gave none, or, once the person confirms, outside it
through SwiftUI's `openURL`. The question names the host the link really reaches, as NamusKitUI's `LinkDestination`
reads it: in its ASCII form, so an internationalised look-alike can't pass for a trusted name, and an IPv4 address
written in shorthand as its dotted quad.

NamusKitLanguage's specification states these run-time rules (the budget, the timeouts, when `change` runs and when
a source is asked again) for every renderer, in
[section 19, Running an app](https://github.com/noidme-git/NamusKit/blob/main/docs/namus/SPEC.md#19-running-an-app).

### Remote settings

When the app's settings let values change remotely and the configuration has a ``BackendClient``, the run fetches the
signed payload from the endpoint the settings name as the app shows, and again each time their `refresh` has passed
since the last fetch ended, but never sooner than the limits' `minimumSettingsRefresh`. A fetch that fails is tried
again after 30 seconds, and after a wait that doubles with each failure in a row, up to that refresh, through
NamusKitCore's `Backoff`: up to half of each wait is taken away at random, so the devices of an app whose fetches
failed together don't all fetch again together. One cut short as the app stops showing is tried again when it shows.
A payload longer than its endpoint's `maxResponseBytes` is refused, or fails the fetch when the client stops reading
it, as ``APIBackendClient`` does; NamusKitLanguage's verifier checks every other. An accepted one replaces the bundled
defaults until it expires, and is kept, under a key of its own that a data wipe leaves, so the next run applies it at
once and refuses an older one.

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
- "renderer.actions": each list run, at info; each capability refused, each run its budget ends and each capability
  that ends after its timeout, at warning; each capability that ends after its call was cancelled, at debug; each
  permission asked for, at info; each failure, a timeout passed among them, at error;
- "renderer.nodes": each fallback drawn and each row dropped, by node path, at warning;
- "renderer.state": each write and each save, by count and bytes, at debug; each write refused, at warning; each save
  refused, at error;
- "renderer.data": each source's phase and each time it's asked again, at debug; each source that fails, a value
  refused at the door among them, and each list's items dropped there, at warning; each reload or load of more rows
  that fails, a timeout passed among them, at error;
- "renderer.settings": each fetch, and a kept payload that expired, at debug; the settings applied and their expiry,
  at notice; each payload refused and each fetch that failed, with when it's tried again, at warning;
- "renderer.backends": each request ``APIBackendClient`` sends, by endpoint and backend, at debug; a request to a
  backend it has no client for, at error;
- "renderer": the run starting, stopping and ending for good, at debug; the device going online or offline, at
  notice; each time limit longer than `timePerRun`, once as the app starts, at warning;
- "renderer.host": loading the app.

It never writes a value, a word or an argument: identifiers, counts, kinds and paths only.
