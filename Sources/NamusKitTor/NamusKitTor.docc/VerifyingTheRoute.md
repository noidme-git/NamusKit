# Verifying the route

What the kit sets up, what has been checked, and the packet capture that checks the rest before an app tells people
their address is hidden.

## What the kit sets up

Every session a ``TorRoute`` hands out is made by ``SOCKSProxy/makeSessionConfiguration(from:isolationKey:)``: the
client's SOCKS5 proxy is its only proxy, for every domain, with failover to a direct connection turned off, and the
session keeps no cookies, cache or credentials. The kit's tests check that configuration. While the client isn't
ready, the route hands out no session at all.

## What hasn't been checked yet

These depend on how the system's networking treats a SOCKS5 proxy, which no test without a network can show:

- **Name lookups.** Whether host names reach the proxy unresolved, as SOCKS5 domain addresses, so Tor looks them up
  at its exit and nothing is looked up on the device's own network.
- **HTTP/3.** QUIC runs over UDP, which a SOCKS5 proxy for Tor can't carry. Whether a session through the proxy
  never tries HTTP/3, or tries it and fails, or sends it around the proxy, is untested.
- **WebSockets.** Sockets are most of a realtime app's traffic. Whether a WebSocket task follows its session's SOCKS5
  proxy, from the handshake to the last frame, as a data task does, is untested.

Until all three are checked on a device, don't promise any of them to people.

## The check

Run it on a device or a Mac on a network you control, with the app's private switch on and Tor ready:

1. Capture the device's traffic: on a Mac, `tcpdump -i <interface> -w capture.pcap`; for an iPhone, start a remote
   virtual interface with `rvictl -s <device id>` and capture on `rvi0`.
2. In the app, send requests to several host names it hasn't reached before, over HTTPS, including one that offers
   HTTP/3 (its answers carry an `Alt-Svc: h3` header). Send each twice, so a second request could use HTTP/3.
3. Open a `wss` socket through the route, with a `URLSessionWebSocketConnector` given the ``TorRoute``, to a host
   name the app hasn't reached before. Wait until it's open, send a message and receive one back, then close it.
4. Stop the capture and look for traffic that isn't Tor's: any DNS (`udp port 53` or `tcp port 53`), any UDP at all
   (`udp`, which includes QUIC on port 443), and any TCP connection to an address other than the Tor relays the
   engine connects to.

The route passes when the capture holds none of these. If it fails on names, the route must resolve them itself
through the proxy before an app relies on it; if it fails on HTTP/3, the route must turn HTTP/3 off for its sessions;
if the socket's traffic leaves outside Tor, sockets must not be opened on the route until it carries them itself.
