# ``NamusKitRealtime``

WebSocket connections that stay up: they reconnect with backoff, check their socket with pings, authenticate every
new socket, and move to a new network without losing a message they haven't written.

## Overview

A ``WebSocketConnection`` is one long-lived connection to a server, running over a series of sockets. It opens a
socket with its ``WebSocketConnector``, runs the app's ``SocketAuthenticator`` on it, and carries messages on it until
it fails. Then it waits, under a ``NamusKitAPI/RetryPolicy``, and opens another. While the device has no network, it
waits for one instead of spending attempts.

When the ``NetworkMonitor`` reports that the device moved to another network, such as from Wi-Fi to cellular, the
connection makes the new socket before it breaks the old one: it opens and authenticates a socket on the new network
while the old one still carries traffic, moves the traffic over, and only then closes the old socket. Messages sent
meanwhile wait their turn, and a message whose write fails is written again, so none that wasn't written is dropped.
A written message has only been handed to the system, so when every message must arrive, have the server
acknowledge them and send again what it doesn't.

When the connector's network route changes, as when a private switch is turned on, the connection breaks before it
makes: it closes every socket on the old route at once, then opens one on the new route, so nothing more goes out the
old way.

Its state, ``WebSocketConnection/State``, is a value to read at once and a stream to follow: closed, connecting, open,
waiting to retry at a given time, or waiting for a network.

Everything the connection depends on comes through its initialiser: the connector, the authenticator, the network
monitor, the clock and the log. ``ScriptedServer`` and ``ScriptedNetworkMonitor`` stand in for the network in
tests, which drive the connection with a clock of their own, without a network or a real wait.

## Topics

### Essentials

- <doc:GettingStarted>
- ``WebSocketConnection``
- ``SocketMessage``
- ``RealtimeError``

### Sockets

- ``WebSocket``
- ``WebSocketConnector``
- ``URLSessionWebSocketConnector``

### Authentication

- ``SocketAuthenticator``
- ``PendingSocket``

### Networks

- ``NetworkMonitor``
- ``NetworkPath``
- ``SystemNetworkMonitor``

### Testing

- ``ScriptedServer``
- ``ScriptedSocket``
- ``ScriptedNetworkMonitor``
