// Command search-relay is a read-only relay that searches what its relay stores (NIP-50): it holds a document of
// each listing in an index in memory (package index), and answers a client's searches in the order its profile
// ranks them.
//
// Its profile, a JSON file beside its instance file, says what it searches and how: the catalogue whose namespace a
// listing's labels are read in, the kinds it searches and the statuses it hides until a search asks for them, how it
// ranks, the most its index holds and the most one search may scan, what one search may hold, the most events each
// filter is served, the longest message a client may send, and the words of its refusals. It's read strictly, as
// every file the relay reads is, and refused, with every fault at its JSON path, when it breaks a rule. The kit's
// relay/templates/search/listings.json is one for a marketplace's listings.
//
// Level: organism.
package main
