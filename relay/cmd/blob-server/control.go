package main

import (
	"context"

	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/control"
)

// remover takes a namespace's blobs out of service on its relay's moderation's orders, as they come on its control
// socket (contract.BlobRemover), and reports the namespace's health there.
type remover struct {
	site *site
}

// listenControl makes the control socket at path, on which s takes its moderation's orders.
func listenControl(path string, s *site) (*control.Server, error) {
	return control.Listen(path, control.Mux{BlobRemover: remover{s}, HealthReporter: remover{s}}, control.Options{})
}

// DeleteBlob takes the blob hash names down: its bytes and its record go at once, whoever owns it, and its copies
// are purged. A blob the namespace doesn't hold is done already.
func (m remover) DeleteBlob(ctx context.Context, hash string) error {
	return m.decide(ctx, hash, "takedowns", func(record bloblife.Record) (bloblife.Record, bloblife.Effects) {
		return record, m.site.life.Takedown(record)
	})
}

// Quarantine stops serving the blob hash names, to anyone, keeping its bytes for a moderator, and purges its copies.
// A blob the namespace doesn't hold is done already.
func (m remover) Quarantine(ctx context.Context, hash string) error {
	return m.decide(ctx, hash, "quarantines", m.site.life.Quarantine)
}

// decide runs the moderation's decision on the blob hash names, with the blob held, counts it under counter, and
// purges what it stopped serving. Its error is the index's, which is the order's to try again; a purge that fails
// stays owed, for the next sweep, and fails no order.
func (m remover) decide(ctx context.Context, hash, counter string,
	decision func(bloblife.Record) (bloblife.Record, bloblife.Effects)) error {
	s := m.site
	_, effects, err := s.index.Update(hash, func(record bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		next, effects := decision(record)
		return next, effects, nil
	})
	if err != nil {
		return err
	}
	s.counts.Add(counter, 1)
	if effects.Purge {
		s.purge(ctx)
	}
	return nil
}

// Health reports the namespace ready: it serves as soon as it's open.
func (m remover) Health(context.Context) (contract.Health, error) {
	return contract.Health{Ready: true, State: "live"}, nil
}
