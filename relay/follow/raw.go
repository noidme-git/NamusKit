package follow

import (
	"context"
	"iter"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Raw is an event a source gave, with its JSON as the source gave it: byte for byte as its relay sent it, its spaces,
// its keys' order and its escapes as they were, which may differ from what the event's MarshalJSON writes. A service
// that keeps the events it's handed and serves them again as they are, such as a search index, takes them so, with
// RunRaw.
type Raw struct {
	nostr.Event
	// JSON is the event's JSON, a copy that no source writes into again; nil from a source that isn't a RawSource.
	JSON []byte
}

// RawSource is a Source that gives each event's JSON beside it, as SocketSource and ScanSource do. A type that embeds
// one and changes its Events, such as a fake that caps its reads, changes its RawEvents too, or a follower reads past
// the change.
type RawSource interface {
	Source
	// RawEvents reads the events f matches as Events does, and gives each with its JSON.
	RawEvents(ctx context.Context, f nostr.Filter, live bool) (iter.Seq2[Raw, error], error)
}

// readRaw reads the events f matches on source, as Source says, each with its JSON when source is a RawSource.
func readRaw(ctx context.Context, source Source, f nostr.Filter, live bool) (iter.Seq2[Raw, error], error) {
	if raw, isRaw := source.(RawSource); isRaw {
		return raw.RawEvents(ctx, f, live)
	}
	events, err := source.Events(ctx, f, live)
	if err != nil {
		return nil, err
	}
	return func(yield func(Raw, error) bool) {
		for e, err := range events {
			if !yield(Raw{Event: e}, err) {
				return
			}
		}
	}, nil
}

// eventsOf gives the events of a read that gives them raw, without their JSON: a RawSource's Events.
func eventsOf(raws iter.Seq2[Raw, error], err error) (iter.Seq2[nostr.Event, error], error) {
	if err != nil {
		return nil, err
	}
	return func(yield func(nostr.Event, error) bool) {
		for raw, err := range raws {
			if !yield(raw.Event, err) {
				return
			}
		}
	}, nil
}
