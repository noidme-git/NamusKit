// Command search-relay is a read-only relay that searches what its relay stores (NIP-50): it holds a document of
// each listing in an index in memory (package index), and answers a client's searches in the order its profile
// ranks them. It runs the search module of an instance file (package instance), beside the instance's relay:
//
//	search-relay -instance <file> -control <socket> -bans <file> -relay-max-message <bytes>
//		(-scan <command> | -socket-only) -client-address-header <name>
//
// It follows its relay (package follow), at the relay module's port on the host's loopback, before it serves: the
// kinds its profile searches, and every request to delete events (NIP-09). It reads the events the relay stores
// first, through the relay's scan, -scan, a JSON list of its binary's absolute path and the arguments it takes before
// the filter, such as ["/usr/local/bin/relay","--config=/etc/relay.conf","scan"], which prints them newest first, one
// JSON line each, and gives a second's events whole, however many an author dates into it; or, for a relay that
// -socket-only says has none, over its socket, where a read gives no more than the relay's cap on one. Then it takes
// those that arrive, over the socket. -relay-max-message is the relay's max_message_length, the longest message and
// line it reads. It listens only once it has read every listing its relay holds, and refuses to start when its index
// can't hold them all, so it never serves part of them. Each listing goes into its index in the bytes its relay sent
// it in, unless the ban list, -bans, which it reads again when it changes, bans the listing, its address or its
// author's key, or holds it for review; and a request to delete takes its author's own listings out. A read of its
// relay that fails it reads again, whole, as at start, after a wait that grows.
//
// It takes its relay's moderation's orders on its control socket, -control (package control): evict, which drops at
// once, for good, what a takedown names, events by ID, every version at an address and every event by a key; and
// reconcile, which checks every listing it holds against its relay's store, by ID, and drops those the relay no longer
// holds, as deleted on its own machine or pruned, which no event tells it of; it reconciles every three hours too.
// health says it's ready while it follows its relay live, once it has read every listing, and names its follower's
// state: stopped, before it starts, backfilling, live or reconnecting.
//
// It listens on the module's port on the host's loopback, where an instance's modules listen (instance.Loopback), which
// nothing but the host reaches, and answers at the module's route's path, or at / when the module has no route; any
// other path is answered 404. A GET that asks for application/nostr+json gets its NIP-11 document, with the CORS
// headers NIP-11 asks for: NIPs 1, 11, 45 and 50, the limits it keeps, how it ranks, and the name, description and
// contact the module's nip11 gives. Any other request there is a WebSocket handshake (package ws). A connection reads
// messages up to the profile's maxMessage, and is answered a message at a time, in the order they come; the relay pings
// it every 30 seconds, and drops it when a pong doesn't come within 20.
//
// Each connection spends the read budget its profile gives (package budget): the connections each network and site
// may hold at once, the filters and values one read may ask for, and how often each network and site may read, a REQ
// or a COUNT each. A network is an IPv6 /64 or an IPv4 address, and a site an IPv6 /48. A client's address is the one
// the relay's front, the gate or the tunnel that brings each client to it on the host, gives in the header
// -client-address-header names, which must be one the front sets on every request, in place of any a client sent, as
// every connection the relay takes comes from the host's own address. A request whose header gives no address, or
// more than one, counts in one network and site with every other such request, the strict reading, so a front that
// gives none has its clients share one budget. A connection over its network's or site's budget gets a NOTICE that
// says why, and is closed as a policy violation; a read over the budget, a CLOSED, before it's searched: restricted
// when it asks too much at once, and rate-limited, with the wait as its retry, when its network or site has spent its
// reads. What a profile loaded again changes in the budget reaches the connections opened from then on; what each
// network has spent outlives a profile that changes nothing in it.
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
// Its profile, the module's profile file, beside the instance file, says what it searches and how: the catalogue whose
// namespace a listing's labels are read in, the kinds it searches and the statuses it hides until a search asks for
// them, how it ranks, the most its index holds and the most one search may scan, what one search may hold, the most
// filters one request may hold and the most events each filter is served, each required, and the rest of its read
// budget, the longest message a client may send, and the words of its refusals, its own and its budget's. It's read
// strictly, as every file the relay reads is, and refused, with every fault at its JSON path, when it breaks a rule.
// The relay loads it again when the file changes, as package reload looks for a change, and on SIGHUP, which loads
// the catalogue again with it; then it rebuilds its index by it from the events it holds, keeping out what its
// evictions named, so the change reaches every listing at once. A profile refused, whose index can't hold every event
// held, or that searches other kinds than the relay follows, which only a restart changes, leaves the last one
// serving. The kit's relay/templates/search/listings.json is one for a marketplace's listings.
//
// SIGINT or SIGTERM stops it: it closes each connection as going away, and exits once they've all ended. It exits 0
// once stopped, 1 for an instance, a profile, a ban list or a control socket it refuses, an index that can't hold
// every listing its relay holds, or a server or a control socket that fails, and 2 for a command it can't run as
// given. It writes to standard error that it's serving and that it stopped, each load of its profile or its ban list
// that fails, with what refused it (a load that works writes no line, as package reload says), each rebuild, with
// its counts, a read of its relay or a reconcile that failed, and every hour its counts (package counts): the
// connections it took, the REQs and COUNTs it answered, each refusal by its rule, such as refused.search.cost or
// refused.budget.reads, the replies it couldn't write and the HTTP server's errors, which it counts and never
// writes, as they name clients' addresses; what it did with the events its relay gave it; and the evictions and
// reconciles it ran. Never a client's address, a key, a query, a place or what an event holds.
//
// Level: organism.
package main
