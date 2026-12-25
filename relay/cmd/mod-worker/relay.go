package main

import (
	"context"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/relaylink"
)

// storedReaderOf reads, with options o, every event a filter matches that the relay stores, by pages, as a follower
// that backfills only reads them (follow.BackfillOnly), through link's stored source: so a relay that caps a read
// misses none. It reads again after a failure of the source, as a follower does, until ctx ends.
func storedReaderOf(link relaylink.Link, o follow.Options) storedReader {
	o.Mode = follow.BackfillOnly
	return func(ctx context.Context, filter nostr.Filter, take func(nostr.Event) error) error {
		reader, err := link.Follower(filter, o)
		if err != nil {
			return err
		}
		return reader.Run(ctx, take)
	}
}

// giftWrap is the kind of a gift wrap (NIP-59).
const giftWrap nostr.Kind = 1059

// reportsTo is the filter of the gift wraps made for the report key, reportKey: kind 1059, tagged to the key, as
// people's devices wrap the reports they send the operator.
func reportsTo(reportKey string) nostr.Filter {
	return nostr.Filter{Kinds: []nostr.Kind{giftWrap}, Tags: map[string][]string{"p": {reportKey}}}
}
