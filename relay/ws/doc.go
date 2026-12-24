// Package ws is WebSocket connections as RFC 6455 gives them, on the standard library alone: Accept takes an HTTP
// upgrade over as a server, Dial opens a connection as a client, and a Conn reads, writes, pings and closes.
//
// A connection reads data messages whole, its frames joined, and never past the Options' MaxMessage, the
// max_message_length a relay publishes: a message over it is refused on its frame's header with MessageTooBig, before
// any of its payload is read, and a message takes room as its bytes arrive, not as its frames' headers claim. A frame
// RFC 6455 doesn't allow fails the connection with the code that says why. The pings, pongs and closes RFC 6455 asks
// for happen as a connection reads. Ping and Close wait on the Options' clock until a deadline their caller passes,
// and a close the connection starts itself waits at most its close wait; a peer that lets one pass is dropped.
// Reading and writing wait on the network with no deadline, so a peer that stops reading is dropped only by a Ping or
// a Close.
//
// Dial sends cleartext only to the machine itself: ws:// goes only to a loopback address, written as one; wss://
// goes anywhere, through crypto/tls.
//
// It offers no extension (so no compression) and no subprotocol, and refuses a peer that names one. Nothing it
// returns or logs repeats a peer's close reason, a URL or a message, and Accept's and a connection's errors name no
// network address: a server that logs them keeps its clients' addresses out of its log.
//
// Level: organism.
package ws
