# ``NamusKitTor``

Send an app's HTTP and WebSocket traffic through Tor: start a Tor client, follow its bootstrap, and make URL sessions
on its route, with a policy that decides when Tor is used and never falls back to a direct connection silently.

## Overview

A ``TorClient`` starts, stops and reports its ``TorState``: off, starting with its progress, ready with a
``TorRoute``, or failed with a ``TorError``. Once it's ready, the route's SOCKS5 proxy carries the app's connections.
``TorRoute/makeSessionConfiguration(from:isolationKey:)`` makes a `URLSessionConfiguration` whose every connection
goes through the proxy, never fails over to a direct one, and leaves name resolution to Tor.

``EmbeddedTorClient`` runs a ``TorEngine``, the seam a compiled Tor library plugs into, shipped as a separate, optional
product. ``InMemoryTorClient`` stands in for it in tests and previews.

``TorSessions`` hands out the session for each request or socket under a ``RoutingPolicy``: through Tor always, or
only while the person has asked to hide their address, and, when Tor can't carry the traffic, either refused or sent
directly with a ``RoutedSession/Path`` that says so. ``PrivateNetwork`` wires a client and its sessions to the app's
"hide my address" setting.

Everything comes through initialisers: the engine, the clock, the policies and the log. The kit logs under "tor",
"tor.sessions" and "tor.network", never an address, a host name, a port or anything about circuits.

## Topics

### Essentials

- <doc:GettingStarted>
- ``TorClient``
- ``TorState``
- ``TorRoute``
- ``TorError``

### Running Tor

- ``EmbeddedTorClient``
- ``TorEngine``
- ``TorEngineStatus``
- ``BootstrapPolicy``
- ``InMemoryTorClient``

### Routing traffic

- ``SOCKSProxy``
- ``RoutingPolicy``
- ``TorSessions``
- ``RoutedSession``
- ``PrivateNetwork``
