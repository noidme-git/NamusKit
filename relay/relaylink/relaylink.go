package relaylink

import (
	"path/filepath"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// Config is a relay a program reads events from, as its configuration gives it.
type Config struct {
	// URL is the relay's WebSocket URL, such as its own port on loopback.
	URL string `json:"url"`
	// MaxMessage is the relay's max_message_length, in bytes: the longest message a read over its socket takes, and the
	// longest line its scan prints.
	MaxMessage config.Size `json:"maxMessage"`
	// Scan is the command that prints the relay's stored events, newest first, one event's JSON on each line, such as
	// the relay's own scan of its database, as package follow's ScanSource runs it: the binary's absolute path, then
	// the arguments it takes before the filter, which comes last; it runs with an empty environment, in the program's
	// own folder. Required, unless SocketOnly.
	Scan []string `json:"scan"`
	// SocketOnly reads the relay's stored events over its socket too, for a relay that has no scan, at the risk the
	// package's documentation names: an event past the relay's cap on a read goes unread. Never with a Scan. It's for
	// tests, and for a relay that has no scan.
	SocketOnly bool `json:"socketOnly"`
}

// What a relay's configuration is refused with.
const (
	// NoURL is a relay with no URL.
	NoURL strict.Problem = "no url: a relay is read at its WebSocket URL"
	// NoMaxMessage is a relay with no message limit.
	NoMaxMessage strict.Problem = "no maxMessage: the relay's max_message_length bounds what's read from it"
	// NoScan is a relay whose stored events have no way to be read: neither a scan nor socketOnly.
	NoScan strict.Problem = `no scan: a relay is read through its scan, or "socketOnly" says it has none`
	// ScanAndSocketOnly is a relay with a scan and socketOnly both.
	ScanAndSocketOnly strict.Problem = `a scan and "socketOnly" together: a relay with a scan is read through it`
	// ScanNotAbsolute is a scan whose binary isn't at an absolute path.
	ScanNotAbsolute strict.Problem = "not an absolute path: the scan's binary is never looked for on a PATH"
)

// Check refuses, into refusals at path, a relay with no URL or no message limit, or one whose stored events have no
// way to be read: neither a scan, its binary at an absolute path, nor socketOnly; or both.
func (c Config) Check(path string, refusals *strict.Collector) {
	if c.URL == "" {
		refusals.Refuse(path+".url", NoURL)
	}
	if c.MaxMessage == 0 {
		refusals.Refuse(path+".maxMessage", NoMaxMessage)
	}
	switch {
	case len(c.Scan) > 0 && c.SocketOnly:
		refusals.Refuse(path+".socketOnly", ScanAndSocketOnly)
	case len(c.Scan) > 0 && !filepath.IsAbs(c.Scan[0]):
		refusals.Refuse(path+".scan[0]", ScanNotAbsolute)
	case len(c.Scan) == 0 && !c.SocketOnly:
		refusals.Refuse(path+".scan", NoScan)
	}
}

// DialOptions are how a program dials the relay's socket, on clock: within its message limit.
func (c Config) DialOptions(clock ws.Clock) ws.DialOptions {
	return ws.DialOptions{Options: ws.Options{MaxMessage: int64(c.MaxMessage), Clock: clock}}
}

// Open makes the Link a program reads the relay through, on clock: its socket, live, for the events that arrive, and
// its scan, stored, for those it holds; or no stored source for a relay with no scan, whose socket gives those too.
// It returns package follow's refusal of a value it checks.
func (c Config) Open(clock follow.Clock) (Link, error) {
	socket, err := follow.NewSocketSource(c.URL, follow.SocketOptions{Dial: c.DialOptions(clock)})
	if err != nil {
		return Link{}, err
	}
	if c.SocketOnly {
		return Link{Live: socket}, nil
	}
	scan, err := follow.NewScanSource(c.Scan, follow.ScanOptions{MaxLine: int(c.MaxMessage)})
	if err != nil {
		return Link{}, err
	}
	return Link{Live: socket, Stored: scan}, nil
}

// Link is the relay as a program reads it: the source it follows live, and the source it reads stored events from.
type Link struct {
	// Live is the relay's socket.
	Live follow.Source
	// Stored is the relay's scan; nil for a relay with none, whose socket gives stored events too.
	Stored follow.Source
}

// StoredEvents is the source the relay's stored events are read from: its scan, or its socket for a relay with none;
// nil for the zero Link, which reads no relay.
func (l Link) StoredEvents() follow.Source {
	if l.Stored != nil {
		return l.Stored
	}
	return l.Live
}

// Follower makes a follower of the events filter matches on the relay, with options o: it follows them live, and
// reads those the relay stores through the link's stored source, which o's own Stored never replaces, so the scan
// stays the source of every follower a program makes.
func (l Link) Follower(filter nostr.Filter, o follow.Options) (*follow.Follower, error) {
	o.Stored = l.Stored
	return follow.New(l.Live, filter, o)
}
