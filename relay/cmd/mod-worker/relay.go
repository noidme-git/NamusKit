package main

import (
	"context"
	"path/filepath"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// relayConfig is the relay the worker follows and publishes to. It follows the events that arrive over the relay's
// socket, and reads those the relay stores through its scan, or over the socket too where the configuration says the
// relay has none.
type relayConfig struct {
	// URL is the relay's WebSocket URL, such as its own port on loopback.
	URL string `json:"url"`
	// MaxMessage is the relay's max_message_length, in bytes: the longest message a read over its socket takes, and the
	// longest line its scan prints.
	MaxMessage config.Size `json:"maxMessage"`
	// Scan is the command that prints the relay's stored events, newest first, one event's JSON on each line, such as
	// the relay's own scan of its database, as package follow's ScanSource runs it: the binary's absolute path, then
	// the arguments it takes before the filter, which comes last; it runs with an empty environment, in the worker's
	// own folder. A scan gives a second's events whole, however many someone dates into it, where a read over the
	// socket gives them only as far as the relay's cap on a read: a report wrapped past the cap would then go
	// unanswered, and stay on the relay until its wrap is pruned. Required, unless SocketOnly.
	Scan []string `json:"scan"`
	// SocketOnly reads the relay's stored events over its socket too, for a relay that has no scan, with the risk Scan
	// names; never with a Scan. It's for tests and for relays other than one that has a scan.
	SocketOnly bool `json:"socketOnly"`
}

// What a relay's configuration is refused with.
const (
	noRelayURL        strict.Problem = "no url: a relay is read at its WebSocket URL"
	noMaxMessage      strict.Problem = "no maxMessage: the relay's max_message_length bounds what's read from it"
	noScan            strict.Problem = `no scan: a relay is read through its scan, or "socketOnly" says it has none`
	scanAndSocketOnly strict.Problem = `a scan and "socketOnly" together: a relay with a scan is read through it`
	scanNotAbsolute   strict.Problem = "not an absolute path: the scan's binary is never looked for on a PATH"
)

// check refuses, into refusals at path, a relay with no URL or no message limit, or one whose stored events have no
// way to be read: neither a scan, its binary at an absolute path, nor socketOnly; or both.
func (c relayConfig) check(path string, refusals *strict.Collector) {
	if c.URL == "" {
		refusals.Refuse(path+".url", noRelayURL)
	}
	if c.MaxMessage == 0 {
		refusals.Refuse(path+".maxMessage", noMaxMessage)
	}
	switch {
	case len(c.Scan) > 0 && c.SocketOnly:
		refusals.Refuse(path+".socketOnly", scanAndSocketOnly)
	case len(c.Scan) > 0 && !filepath.IsAbs(c.Scan[0]):
		refusals.Refuse(path+".scan[0]", scanNotAbsolute)
	case len(c.Scan) == 0 && !c.SocketOnly:
		refusals.Refuse(path+".scan", noScan)
	}
}

// dialOptions are how the worker dials the relay's socket, on clock: within its message limit.
func (c relayConfig) dialOptions(clock ws.Clock) ws.DialOptions {
	return ws.DialOptions{Options: ws.Options{MaxMessage: int64(c.MaxMessage), Clock: clock}}
}

// link is the relay as the worker reads it, on clock: over its socket, live, for the events that arrive, and through
// its scan, stored, for those it holds; or with no stored source for a relay with no scan, whose socket gives those
// too. It returns package follow's refusal of a value it checks.
func (c relayConfig) link(clock follow.Clock) (relayLink, error) {
	socket, err := follow.NewSocketSource(c.URL, follow.SocketOptions{Dial: c.dialOptions(clock)})
	if err != nil {
		return relayLink{}, err
	}
	if c.SocketOnly {
		return relayLink{live: socket}, nil
	}
	scan, err := follow.NewScanSource(c.Scan, follow.ScanOptions{MaxLine: int(c.MaxMessage)})
	if err != nil {
		return relayLink{}, err
	}
	return relayLink{live: socket, stored: scan}, nil
}

// relayLink is the relay as the worker follows it: the source it follows live, and the source it reads stored events
// from, by default the relay's scan.
type relayLink struct {
	live   follow.Source // the relay's socket
	stored follow.Source // the relay's scan; nil for a relay with none, whose socket gives stored events too
}

// follower makes a follower of the events filter matches on the relay, with options o: it follows them live, and
// reads those the relay stores through the link's stored source, which o's own Stored never replaces, so the scan
// stays the default for every follower the worker makes.
func (l relayLink) follower(filter nostr.Filter, o follow.Options) (*follow.Follower, error) {
	o.Stored = l.stored
	return follow.New(l.live, filter, o)
}

// storedReader reads, with options o, every event a filter matches that the relay stores, by pages, as a follower that
// backfills only reads them (follow.BackfillOnly), through the link's stored source: so a relay that caps a read
// misses none. It reads again after a failure of the source, as a follower does, until ctx ends.
func (l relayLink) storedReader(o follow.Options) storedReader {
	o.Mode = follow.BackfillOnly
	return func(ctx context.Context, filter nostr.Filter, take func(nostr.Event) error) error {
		reader, err := l.follower(filter, o)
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
