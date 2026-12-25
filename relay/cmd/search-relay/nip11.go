package main

import (
	"encoding/json"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/nip11"
	"github.com/noidme-git/NamusKit/relay/search/query"
	"github.com/noidme-git/NamusKit/relay/search/rank"
)

// supportedNIPs are the NIPs the relay answers by: NIP-01's messages, NIP-11's document, NIP-45's COUNT and NIP-50's
// search.
func supportedNIPs() []int {
	return []int{1, 11, 45, 50}
}

// The names of the document's own fields, beside NIP-11's.
const (
	// rankingField is how the relay ranks what it finds: every parameter a score uses (rank.Explanation), which an
	// operator publishes as the duty to explain ranking asks.
	rankingField = "ranking"
	// searchLimitsField is what one search may hold: its words, its extensions and its area's cells (query.Limits).
	searchLimitsField = "search_limits"
)

// informationDocument is the relay's information document (NIP-11): what about, the instance's account of the relay,
// says of it, or nothing when it says nothing; the NIPs it supports; the limits it keeps, each as package nip11
// writes it: the longest message a client may send, maxMessage, and those of the read budget a client reads, as
// limits publish them (budget.Limits.Limitation), with every write restricted, as the relay takes none; how ranker
// ranks; and what parser lets one search hold.
func informationDocument(about *instance.NIP11, ranker rank.Ranker, parser query.Parser, limits budget.Limits,
	maxMessage int64) ([]byte, error) {
	ranking, err := json.Marshal(ranker.Explain())
	if err != nil {
		return nil, err
	}
	searchLimits, err := json.Marshal(parser.Limits())
	if err != nil {
		return nil, err
	}
	limitation := limits.Limitation()
	limitation.MaxMessageLength, limitation.RestrictedWrites = int(maxMessage), true
	document := nip11.Document{
		SupportedNIPs: supportedNIPs(),
		Limitation:    limitation,
		Extensions:    map[string]json.RawMessage{rankingField: ranking, searchLimitsField: searchLimits},
	}
	if about != nil {
		document.Name, document.Description, document.Contact = about.Name, about.Description, about.Contact
	}
	return document.MarshalJSON()
}
