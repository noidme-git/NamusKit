package policy

import (
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Input is one event as the relay received it: what every rule of a chain reads.
type Input struct {
	// Event is the event, as nostr.ParseEvent read it.
	Event nostr.Event
	// Raw is the event's JSON exactly as it came: the signed bytes a hold keeps.
	Raw []byte
	// Source is how it came, and from which network.
	Source Source
	// Received is when the relay received it.
	Received time.Time
	// Now is the time the chain decides at, on its caller's clock. Rules read the time from here, never from the
	// system.
	Now time.Time
}

// Source is how an event came to the relay. It names no address: only a keyed hash of the network, so no IP is ever
// kept.
type Source struct {
	// Type is how the event came.
	Type SourceType
	// Network is a keyed hash of the network it came from: the /64 of an IPv6 address, or an IPv4 address. It's
	// empty for an event that came by no client's network: an import, a stream or a sync.
	Network string
}

// SourceType is how an event came to the relay, as the relay's plugin protocol names it.
type SourceType string

// The ways an event comes.
const (
	// SourceIPv4 is a client connected over IPv4.
	SourceIPv4 SourceType = "IP4"
	// SourceIPv6 is a client connected over IPv6.
	SourceIPv6 SourceType = "IP6"
	// SourceImport is an import by the relay's operator.
	SourceImport SourceType = "Import"
	// SourceStream is a stream from another relay.
	SourceStream SourceType = "Stream"
	// SourceSync is a sync with another relay.
	SourceSync SourceType = "Sync"
)
