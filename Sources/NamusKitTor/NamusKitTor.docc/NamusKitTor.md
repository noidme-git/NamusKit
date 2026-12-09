# ``NamusKitTor``

A private network route through Tor, for NamusKitAPI's clients and NamusKitRealtime's sockets: start a Tor client,
follow its bootstrap, and send requests through its proxy, never any other way while the app asks for privacy.

## Overview

A ``TorClient`` starts, stops and reports its ``TorState``: off, starting with its progress, ready with its
``SOCKSProxy``, or failed with a ``TorError``. ``EmbeddedTorClient`` runs a ``TorEngine``, the seam a Tor library
built separately plugs into; ``InMemoryTorClient`` stands in for it in tests and previews.

``TorRoute`` is NamusKitAPI's `PrivateRoute` over a client: it waits for the client while it starts, hands out a
session on its proxy, and throws `APIError.routeUnavailable` while Tor can't carry traffic. Compose it with
`DirectRoute` in a `SwitchableRoute`, or let ``PrivateNetwork`` do it and start and stop Tor as the app's switch
changes. Its route goes to an `APIClient` and a `URLSessionWebSocketConnector` alike.

Everything comes through initialisers: the engine, the clock, the policy and the log. The kit logs under "tor",
"tor.route" and "tor.network", never an address, a host name, a port or anything about circuits.

What the kit has and hasn't checked about leaks outside the proxy is in <doc:VerifyingTheRoute>.

## Topics

### Essentials

- <doc:GettingStarted>
- <doc:VerifyingTheRoute>
- ``TorClient``
- ``TorState``
- ``SOCKSProxy``
- ``TorError``

### Running Tor

- ``EmbeddedTorClient``
- ``TorEngine``
- ``TorEngineStatus``
- ``BootstrapPolicy``
- ``InMemoryTorClient``

### Routing traffic

- ``TorRoute``
- ``PrivateNetwork``
