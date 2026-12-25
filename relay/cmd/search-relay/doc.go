// Command search-relay is a read-only relay that searches what its relay stores (NIP-50): it holds a document of
// each listing in an index in memory (package index), and answers a client's searches in the order its profile
// ranks them.
//
// It answers a REQ with the events each filter's search finds, in the order the search asks for, each filter served
// at most the profile's maxLimit events and each event once, then an EOSE, and nothing after it: a search has no live
// updates, so no subscription outlives its EOSE, and a CLOSE has no answer. Every event goes out in the bytes the
// relay stored it as, never written again. It answers a COUNT (NIP-45) with how many listings its filters find
// together, each once; and an EVENT with an OK that refuses it, "blocked: this relay is read-only", as it takes none.
// A request it refuses, for a filter it can't read, a search past its profile's query limits or one that would scan
// more postings than its index's cost cap, gets a CLOSED, and no event; a message it can't read or doesn't take, a
// NOTICE. Each refusal is a reason as package nostr writes one, in the profile's words or its own, naming its rule,
// such as search.cost, and never repeats what the client sent.
//
// Its profile, a JSON file beside its instance file, says what it searches and how: the catalogue whose namespace a
// listing's labels are read in, the kinds it searches and the statuses it hides until a search asks for them, how it
// ranks, the most its index holds and the most one search may scan, what one search may hold, the most events each
// filter is served, the longest message a client may send, and the words of its refusals. It's read strictly, as
// every file the relay reads is, and refused, with every fault at its JSON path, when it breaks a rule. When it's
// loaded again, the relay rebuilds its index by it from the events it holds, so the change reaches every listing at
// once; a profile whose index can't hold them all is refused, and the last one goes on serving. The kit's
// relay/templates/search/listings.json is one for a marketplace's listings.
//
// Level: organism.
package main
