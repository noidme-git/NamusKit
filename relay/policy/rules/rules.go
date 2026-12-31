// Package rules is every rule package's rules, by the names a write policy's profile gives them (package profile):
// the one registry relay-policy builds its profiles with, and the render checks a profile with, so a profile the
// render takes is one the plugin builds.
//
//	built, err := profile.Build(loaded, profile.Deps{Rules: rules.Registry(inForce, drafts)})
//
// Level: molecule.
package rules

import (
	"time"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy/access"
	"github.com/noidme-git/NamusKit/relay/policy/content"
	"github.com/noidme-git/NamusKit/relay/policy/listing"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/policy/quota"
	"github.com/noidme-git/NamusKit/relay/policy/shape"
)

// The statuses of a listing (NIP-99) that say it's no longer offered, so it takes no slot in its category: sold, as
// NIP-99 names it, and closed, withdrawn by its seller.
const (
	statusSold   = "sold"
	statusClosed = "closed"
)

// Registry is every rule package's rules, by the names a profile gives them: the shape of events, who may write them
// and how fast, listings, which the catalogue and price rules check against inForce, the catalogue in force (nil for
// none), quotas and holds, which read the category of a listing's slot in it, and what events say, read with the text
// screen (package detect) a content rule's options name, whose flags' ticket drafts go to drafts (nil when the plugin
// takes none, so a profile that flags doesn't build). The plugin makes one for each build, so each chain reads one
// edition.
func Registry(inForce *catalogue.Catalogue, drafts func(contract.TicketDraft)) *profile.Registry {
	var rules profile.Registry
	shape.Register(&rules)
	access.Register(&rules)
	listing.Register(&rules, inForce)
	quota.Register(&rules, listingReader(inForce))
	content.Register(&rules, drafts)
	return &rules
}

// listingReader reads what a quota counts of a version of an item as a listing gives it (nip99.Read): the date its
// published_at says it was first published, and the category whose slot it takes, the leaf its topics name in
// inForce (catalogue.Catalogue.Leaf), unless its status says it's sold or closed. A version whose topics name no leaf
// takes no slot; a profile runs its catalogue rule before its quota, so a listing whose topics name no leaf is refused
// first. With no catalogue in force, it names no categories, so a quota's caps that bind only versions that take a
// slot don't build. A field the listing gives malformed reads as left out.
func listingReader(inForce *catalogue.Catalogue) quota.Reader {
	read := quota.Reader{Published: func(event nostr.Event) time.Time {
		l, _ := nip99.Read(event) // a field with a fault is its zero value
		return l.Published
	}}
	if inForce == nil {
		return read
	}
	read.Category = func(event nostr.Event) string {
		l, _ := nip99.Read(event) // a field with a fault is its zero value
		if l.Status == statusSold || l.Status == statusClosed {
			return ""
		}
		leaf, _ := inForce.Leaf(l.Topics) // the zero Category, with no ID, when they name no leaf
		return leaf.ID
	}
	return read
}
