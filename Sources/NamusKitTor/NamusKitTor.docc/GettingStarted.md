# Getting started

Run Tor in the app, and send requests and sockets through it while the app's private switch is on.

## Plug in an engine

NamusKitTor holds no Tor code. A ``TorEngine`` wraps a Tor library built separately, for example over Arti, in a few
lines. Give it to an ``EmbeddedTorClient`` with a directory of its own, so the next bootstrap reuses what this one
downloads:

```swift
let directory = URL.applicationSupportDirectory.appending(path: "tor", directoryHint: .isDirectory)
let client = EmbeddedTorClient(engine: engine, dataDirectory: directory, log: log)
```

## Wire it to the switch

``PrivateNetwork`` reads the switch from the app's own store, starts Tor while it's on and stops it while it's off,
and offers the route requests take:

```swift
let network = PrivateNetwork(client: client, isPrivate: { await settings.isPrivate }, log: log)
await network.apply()

// After the person changes the setting:
await network.apply()
```

## Send traffic

Give the route to the clients that send requests and open sockets. While the switch is on, they go through Tor; until
Tor is ready, each waits, and while Tor can't carry them, they fail with `APIError.routeUnavailable` (a socket with
`RealtimeError.routeUnavailable`) rather than go directly. A socket already open when the switch changes closes as
``PrivateNetwork/apply()`` runs, before Tor starts or stops, and its connection opens it again on the new route:

```swift
let api = APIClient(baseURL: baseURL, route: network.route, log: log)
let sockets = URLSessionWebSocketConnector(route: network.route, log: log)
```

To compose the routes yourself, put a ``TorRoute`` on the private side of a `SwitchableRoute`, and after every change
of the switch call the route's `apply()`, then start or stop the client yourself:

```swift
let route = SwitchableRoute(
    direct: DirectRoute(),
    private: TorRoute(client: client, log: log),
    isPrivate: { await settings.isPrivate }
)
```

A Tor route never falls back to a direct connection. An app that wants requests to go directly when Tor fails
decides so in its own `isPrivate` closure, where the choice is visible.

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
