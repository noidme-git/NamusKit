# Getting started

Run Tor in the app, and send requests and sockets through it while the person asks to hide their address.

## Plug in an engine

NamusKitTor holds no Tor code. A ``TorEngine`` wraps a compiled Tor library, such as the optional Arti product, in a
few lines (see ``TorEngine`` for the five C entry points). Give it to an ``EmbeddedTorClient`` with a directory of its
own, so the next bootstrap reuses what this one downloads:

```swift
let directory = URL.applicationSupportDirectory.appending(path: "tor", directoryHint: .isDirectory)
let client = EmbeddedTorClient(engine: engine, dataDirectory: directory, log: log)
```

## Wire it to the setting

``PrivateNetwork`` starts Tor while the policy needs it and stops it otherwise:

```swift
let network = PrivateNetwork(client: client, isAddressHidden: settings.hidesAddress, log: log)
await network.start()

// When the person changes the setting:
await network.setAddressHidden(isOn)
```

## Send traffic

Ask for a session before each request or socket. While the address is hidden, the session goes through Tor; until
Tor is ready, the call waits, and when Tor fails, it throws rather than send anything directly:

```swift
let routed = try await network.session()
let (data, _) = try await routed.session.data(from: url)
let socket = routed.webSocketTask(with: socketURL)
```

To use the route with a networking layer that takes a `URLSession` per attempt, ask ``TorSessions`` for one in that
layer's route type, and turn a ``TorError`` into its "route unavailable" error.

## Show the state

```swift
for await state in network.client.stateUpdates() {
    switch state {
    case .off: status = "Off"
    case .starting(let progress): status = "Connecting \(Int(progress * 100))%"
    case .ready: status = "Connected"
    case .failed(let error): status = "Couldn't connect (\(error))"
    }
}
```

## Test without Tor

``InMemoryTorClient`` moves to the states you give it, and an ``EmbeddedTorClient`` takes a clock you move by hand,
so a test can drive a bootstrap past its timeout without waiting.
