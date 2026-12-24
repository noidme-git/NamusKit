package follow

import (
	"context"
	"slices"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Reconcile reports which of ids the relay no longer holds, in the order given, each once, as one deleted on the
// relay's own machine, or one that expired, which no message tells a follower of.
//
// It reads the stored events of the IDs, from Options.Stored or else the source, Options.IDsPerRead IDs in each
// read, with a limit of as many, and returns the error of the first read that fails, with no IDs. ids are event IDs,
// 64 lowercase hex digits; a source may refuse a read of another. It may run beside Run, on another goroutine.
func (f *Follower) Reconcile(ctx context.Context, ids []string) ([]string, error) {
	var asked []string
	isAsked := map[string]bool{}
	for _, id := range ids {
		if !isAsked[id] {
			isAsked[id] = true
			asked = append(asked, id)
		}
	}
	held := map[string]bool{}
	for chunk := range slices.Chunk(asked, f.idsPerRead) {
		limit := int64(len(chunk))
		read := nostr.Filter{IDs: chunk, Limit: &limit}
		events, err := f.stored.Events(ctx, read, false)
		if err != nil {
			return nil, err
		}
		for e, err := range events {
			if err != nil {
				return nil, err
			}
			if read.Matches(e) {
				held[e.ID] = true
			}
		}
	}
	var gone []string
	for _, id := range asked {
		if !held[id] {
			gone = append(gone, id)
		}
	}
	return gone, nil
}
