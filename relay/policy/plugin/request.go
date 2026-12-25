// Package plugin is the line protocol a relay speaks with its write-policy plugin. For each event the relay receives,
// it writes one request to the plugin's input, a JSON object on one line, and reads one reply from its output, a JSON
// object on one line, before it stores the event or refuses it. A request gives the event, when the relay received
// it, how it came and from where, and the key its client proved it holds, if any:
//
//	{"type":"new","event":{…},"receivedAt":1700000000,"sourceType":"IP4","sourceInfo":"192.0.2.9","authed":""}
//
// A reply gives the event's ID, what to do with it, and, for a refusal, the reason its sender reads:
//
//	{"id":"…","action":"reject","msg":"blocked: kind 7 is not accepted"}
//
// ParseRequest reads a request strictly, as package strict reads every relay file, so the plugin decides only on a
// request of the shape it knows, and it tells a request of another type from a line it can't read. Reply writes the
// answer to one from a policy.Verdict. EventID finds the event a line ParseRequest refused names, so the plugin
// answers for that event even then.
//
// It reads and writes values only: the plugin's command reads the lines, limits how long one may be, and writes the
// replies.
//
// Level: atom.
package plugin

import (
	"bytes"
	"encoding/json"
	"net/netip"
	"slices"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// What ParseRequest refuses a request with, beside strict's own problems and nostr's: NoValue for a key it must give
// that it leaves out or gives as null, OutOfRange for a receivedAt outside the dates an event may give, and
// NotLowercaseHex for an authed that isn't a key. None repeats a value.
const (
	// UnknownType is a request of a type other than "new", the one the protocol has: the plugin knows no answer to
	// it. ParseRequest gives it alone, at $.type, whatever else the request holds, since its other keys and values
	// are its own type's, so a plugin tells a request of another type from a line it can't read, and answers each as
	// it chooses.
	UnknownType strict.Problem = `a request type other than "new"`
	// UnknownSource is a sourceType other than the five the protocol names, exactly as it writes them: those of
	// policy.SourceType.
	UnknownSource strict.Problem = "a source type the protocol doesn't name"
	// NotClientAddress is a client's sourceInfo that isn't its address: an IPv4 address for a client over IPv4, and
	// an IPv6 address with no zone for a client over IPv6.
	NotClientAddress strict.Problem = "not the client's address for its source type"
)

// newRequest is the type of the one request the protocol has: a new event, to decide on.
const newRequest = "new"

// latestDate is 2^53 − 1 seconds after 1970 began, the latest date an event may give (nostr.OutOfRange), and so the
// latest a relay receives one at.
const latestDate = 1<<53 - 1

// Request is one request a relay makes of its write-policy plugin: an event it received, to accept or refuse.
type Request struct {
	// Event is the event, as nostr.ParseEvent reads it. The relay checked its ID and signature before it asked.
	Event nostr.Event
	// Raw is the event's JSON exactly as the line gave it: the signed bytes a hold keeps (policy.Input's Raw).
	Raw []byte
	// Received is when the relay received the event, to the second, in UTC.
	Received time.Time
	// Source is how the event came.
	Source policy.SourceType
	// Address is the address of the client the event came from, over IPv4 or IPv6: an IPv4 address, or an IPv6
	// address with no zone, which may be an IPv4 address mapped into IPv6. It's the zero Addr for an import, a
	// stream or a sync. It's personal data: a plugin keeps only a keyed hash of its network (policy.Source's
	// Network), and never logs it.
	Address netip.Addr
	// Authed is the public key the client proved it holds (NIP-42), as 64 lowercase hex digits; empty for none.
	Authed string
}

// wireRequest is a request as strict reads it: a key the line leaves out, or gives as null, stays nil. authed is the
// one a request may leave out, or give as null, for none.
type wireRequest struct {
	Type       *string            `json:"type"`
	Event      *signedEvent       `json:"event"`
	ReceivedAt *int64             `json:"receivedAt"`
	SourceType *policy.SourceType `json:"sourceType"`
	SourceInfo *string            `json:"sourceInfo"`
	Authed     *string            `json:"authed"`
}

// signedEvent is a request's event: as nostr.ParseEvent reads it, and its JSON exactly as the line gave it.
type signedEvent struct {
	event nostr.Event
	raw   []byte
}

// UnmarshalJSON reads raw as nostr.ParseEvent does, and keeps a copy of it.
func (s *signedEvent) UnmarshalJSON(raw []byte) error {
	event, err := nostr.ParseEvent(raw)
	if err != nil {
		return err
	}
	*s = signedEvent{event: event, raw: bytes.Clone(raw)}
	return nil
}

// ParseRequest reads line, one JSON object with or without the newline that ends it, as a request, strictly: the
// keys the protocol names, each exactly as it's written and none twice at any depth, with authed the only one it may
// leave out or give as null, for none; type "new"; the event as nostr.ParseEvent reads it; receivedAt in whole
// seconds from 0 to 2^53 − 1; sourceType one of the five the protocol names; for a client's source, sourceInfo its
// address, IPv4 or IPv6 as its sourceType says; and authed empty or a public key, as 64 lowercase hex digits. A
// refusal is a strict.Errors: strict's own, for a line it refuses, the event's included at their paths under
// $.event, or else the values this package refuses, at once, in the protocol's order. A request of another type, an
// object that strict reads with any keys and whose type is text other than "new", is refused with UnknownType alone.
//
// It doesn't verify the event's ID or signature: the relay did before it asked.
func ParseRequest(line []byte) (Request, error) {
	var wire wireRequest
	if err := strict.Decode(line, &wire); err != nil {
		if isOtherType(line) {
			return Request{}, otherType()
		}
		return Request{}, err
	}
	if wire.Type != nil && *wire.Type != newRequest {
		return Request{}, otherType()
	}
	var refusals strict.Collector
	present := func(path string, isPresent bool) bool {
		if !isPresent {
			refusals.Refuse(path, nostr.NoValue)
		}
		return isPresent
	}
	present("$.type", wire.Type != nil)
	present("$.event", wire.Event != nil)
	if present("$.receivedAt", wire.ReceivedAt != nil) && (*wire.ReceivedAt < 0 || *wire.ReceivedAt > latestDate) {
		refusals.Refuse("$.receivedAt", nostr.OutOfRange)
	}
	isKnown := present("$.sourceType", wire.SourceType != nil) && isSourceType(*wire.SourceType)
	if wire.SourceType != nil && !isKnown {
		refusals.Refuse("$.sourceType", UnknownSource)
	}
	var address netip.Addr
	if present("$.sourceInfo", wire.SourceInfo != nil) && isKnown {
		var isAddress bool
		if address, isAddress = clientAddress(*wire.SourceType, *wire.SourceInfo); !isAddress {
			refusals.Refuse("$.sourceInfo", NotClientAddress)
		}
	}
	var authed string
	if wire.Authed != nil {
		authed = *wire.Authed
	}
	if authed != "" && !isLowercaseHex(authed) {
		refusals.Refuse("$.authed", nostr.NotLowercaseHex)
	}
	if err := refusals.Err(); err != nil {
		return Request{}, err
	}
	return Request{
		Event:    wire.Event.event,
		Raw:      wire.Event.raw,
		Received: time.Unix(*wire.ReceivedAt, 0).UTC(),
		Source:   *wire.SourceType,
		Address:  address,
		Authed:   authed,
	}, nil
}

// otherType is ParseRequest's refusal of a request of another type: UnknownType, alone, at $.type.
func otherType() error {
	return strict.Errors{{Path: "$.type", Problem: UnknownType}}
}

// isOtherType reports whether line is a request of another type: an object that strict reads with any keys, none
// twice at any depth, whose type is text other than "new". It checks none of its other keys and values, which are its
// own type's.
func isOtherType(line []byte) bool {
	var keys map[string]json.RawMessage
	if strict.Decode(line, &keys) != nil {
		return false
	}
	raw, given := keys["type"]
	var requestType string
	return given && strict.Decode(raw, &requestType) == nil && requestType != newRequest
}

// isSourceType reports whether source is one of the five the protocol names, exactly as it writes them.
func isSourceType(source policy.SourceType) bool {
	return slices.Contains([]policy.SourceType{policy.SourceIPv4, policy.SourceIPv6, policy.SourceImport,
		policy.SourceStream, policy.SourceSync}, source)
}

// clientAddress reads info, a sourceInfo, as source gives it: for a client over IPv4 or IPv6, its address, which it
// reports whether info is; for any other source, no address, and info may be any text.
func clientAddress(source policy.SourceType, info string) (netip.Addr, bool) {
	if source != policy.SourceIPv4 && source != policy.SourceIPv6 {
		return netip.Addr{}, true
	}
	address, err := netip.ParseAddr(info)
	isAddress := err == nil && address.Zone() == "" && address.Is4() == (source == policy.SourceIPv4)
	return address, isAddress
}

// EventID is the ID of the event line names, as 64 lowercase hex digits, read as far as the line can be read: the id
// a plugin answers a line ParseRequest refuses with, since a relay matches a reply to the event it asked about by
// that ID, and takes no reply that names another. It's empty when the line isn't JSON or names no such ID.
//
// It reads the line leniently, as encoding/json does, for it only names the event: whatever it finds, the plugin's
// reply to a line it refused refuses the event.
func EventID(line []byte) string {
	var named struct {
		Event struct {
			ID string `json:"id"`
		} `json:"event"`
	}
	_ = json.Unmarshal(line, &named) // a line it can't read, or a value of another type, names no ID
	if !isLowercaseHex(named.Event.ID) {
		return ""
	}
	return named.Event.ID
}

// isLowercaseHex reports whether text is 64 lowercase hex digits: a public key, or an event's ID.
func isLowercaseHex(text string) bool {
	return len(text) == 64 && strings.Trim(text, "0123456789abcdef") == ""
}
