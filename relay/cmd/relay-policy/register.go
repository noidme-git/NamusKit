package main

import (
	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy/access"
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

// registry is every rule package's rules, by the names a profile gives them: the shape of events, who may write them
// and how fast, listings, which the catalogue and price rules check against inForce, the catalogue in force (nil for
// none), and quotas and holds, which read the category of a listing's slot in it. The plugin makes one for each build,
// so each chain reads one edition.
func registry(inForce *catalogue.Catalogue) *profile.Registry {
	var rules profile.Registry
	shape.Register(&rules)
	access.Register(&rules)
	listing.Register(&rules, inForce)
	quota.Register(&rules, listingVersions(inForce))
	return &rules
}

// listingVersions reads what a quota counts of a version of an item as a listing gives it (nip99.Read): the date its
// published_at says it was first published, and the category whose slot it takes, the leaf its topics name in
// inForce (catalogue.Catalogue.Leaf), unless its status says it's sold or closed. With no catalogue, or topics that
// name no leaf in it, a version takes no slot; a profile runs its catalogue rule before its quota, so a listing whose
// topics name no leaf is refused first. A field the listing gives malformed reads as left out.
func listingVersions(inForce *catalogue.Catalogue) func(nostr.Event) quota.Version {
	return func(event nostr.Event) quota.Version {
		l, _ := nip99.Read(event) // a field with a fault is its zero value
		v := quota.Version{Published: l.Published}
		if inForce == nil || l.Status == statusSold || l.Status == statusClosed {
			return v
		}
		if leaf, isLeaf := inForce.Leaf(l.Topics); isLeaf {
			v.Category = leaf.ID
		}
		return v
	}
}
