// Command search-relay is a read-only relay that searches what its relay stores (NIP-50): it holds a document of
// each listing in an index in memory (package index), and answers a client's searches in the order its profile
// ranks them. It runs the search module of an instance file (package instance):
//
//	search-relay -instance <file>
//
// It listens on the module's port on the host's IPv4 loopback address, which nothing but the host reaches, and
// answers at the module's route's path, or at / when the module has no route; any other path is answered 404. A GET that asks for application/nostr+json gets its NIP-11
// document, with the CORS headers NIP-11 asks for: NIPs 1, 11, 45 and 50, the limits it keeps, how it ranks, and
// the name, description and contact the module's nip11 gives. Any other request there is a WebSocket handshake
// (package ws). A connection reads messages up to the profile's maxMessage, and is answered a message at a time, in
// the order they come; the relay pings it every 30 seconds, and drops it when a pong doesn't come within 20.
//
// It answers a REQ with the events each filter's search finds, in the order the search asks for, each filter served
// at most the profile's maxLimit events and each event once, then an EOSE, and nothing after it: a search has no live
// updates, so no subscription outlives its EOSE, and a CLOSE has no answer. Every event goes out in the bytes the
// relay stored it as, never written again. It answers a COUNT (NIP-45) with how many listings its filters find
// together, each once; and an EVENT with an OK that refuses it, "blocked: this relay is read-only", as it takes none.
// A request it refuses, for a filter it can't read, a search past its profile's query limits or one that would scan
// more postings than its index's cost cap, gets a CLOSED, and no event; a message it can't read or doesn't take, a
// binary one among them, a NOTICE. Each refusal is a reason as package nostr writes one, in the profile's words or
// its own, naming its rule, such as search.cost, and never repeats what the client sent.
//
// Its profile, the module's profile file, beside the instance file, says what it searches and how: the catalogue
// whose namespace a listing's labels are read in, the kinds it searches and the statuses it hides until a search asks
// for them, how it ranks, the most its index holds and the most one search may scan, what one search may hold, the
// most events each filter is served, the longest message a client may send, and the words of its refusals. It's read
// strictly, as every file the relay reads is, and refused, with every fault at its JSON path, when it breaks a rule.
// The relay loads it again when the file changes, as package reload looks for a change, and on SIGHUP, which loads
// the catalogue again with it; then it rebuilds its index by it from the events it holds, so the change reaches every
// listing at once. A profile refused, or whose index can't hold every event held, leaves the last one serving. The
// kit's relay/templates/search/listings.json is one for a marketplace's listings.
//
// Its index starts empty: the command doesn't follow its relay yet.
//
// SIGINT or SIGTERM stops it: it closes each connection as going away, and exits once they've all ended. It exits 0
// once stopped, 1 for an instance or a profile it refuses or a server that fails, and 2 for a command it can't run as
// given. It writes to standard error that it's serving and that it stopped, each load of its profile, with what
// refused one, and each rebuild, with its counts: never a client's address, a key or what an event holds.
//
// Level: organism.
package main
