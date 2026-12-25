package main

import (
	"fmt"
	"net/url"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/watchstore"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// configVersion is the version of the configuration format the matcher reads, its "v".
const configVersion = 1

// listingKind is the kind of listing the matcher reads when its configuration names none: NIP-99's classified
// listing.
const listingKind nostr.Kind = 30402

// The bounds the API keeps when its configuration gives none.
const (
	defaultReadHeader    = 10 * time.Second
	defaultRead          = 30 * time.Second
	defaultWrite         = 30 * time.Second
	defaultIdle          = 2 * time.Minute
	defaultHeaderBytes   = 16 << 10
	defaultBodyBytes     = 64 << 10
	defaultMaxRemembered = 10_000
)

// What a configuration or a profile is refused with, beside its values' own refusals.
const (
	unknownVersion     strict.Problem = "a version this matcher doesn't read"
	noListen           strict.Problem = "no address to listen on"
	badOrigin          strict.Problem = "not an origin: https and a host, with no user, path, query or fragment"
	noProfile          strict.Problem = "no profile: its file, beside the configuration or by an absolute path"
	stateNotAbsolute   strict.Problem = "not an absolute path: the folder the matcher keeps its state in"
	controlNotAbsolute strict.Problem = "not an absolute path: the control socket the relay's moderation evicts " +
		"through"
	noKinds        strict.Problem = "no kinds"
	notListingKind strict.Problem = "not an addressable kind: a listing's, from 30000 to 39999"
	kindTwice      strict.Problem = "a kind given twice"
	notAboveZero   strict.Problem = "not above zero"
	badStoreLimits strict.Problem = "not 1 or more"
)

// What the relay the matcher reads is refused with.
const (
	noRelayURL        strict.Problem = "no url: a relay is read at its WebSocket URL"
	noMaxMessage      strict.Problem = "no maxMessage: the relay's max_message_length bounds what's read from it"
	noScan            strict.Problem = `no scan: a relay is read through its scan, or "socketOnly" says it has none`
	scanAndSocketOnly strict.Problem = `a scan and "socketOnly" together: a relay with a scan is read through it`
	scanNotAbsolute   strict.Problem = "not an absolute path: the scan's binary is never looked for on a PATH"
)

// matcherConfig is the matcher's configuration, read once as it starts: where the API listens and is reached, the
// profile's file, the folder of its state, its control socket, the listings it reads and the relay it reads them
// from, and its bounds.
// What may change while it runs is in the profile.
type matcherConfig struct {
	// V is the format's version: configVersion.
	V int `json:"v"`
	// Listen is the address the API listens on, such as a port on loopback that the relay's proxy forwards to.
	Listen string `json:"listen"`
	// Origin is the API's origin as devices reach it, such as "https://relay.example.org": a request's credential
	// names this origin, then the path and query the request was sent to, and never the origin a request's own
	// header gives.
	Origin string `json:"origin"`
	// Profile is the profile's file: a path beside the configuration, or an absolute one. readConfig gives it as a
	// path the matcher opens.
	Profile string `json:"profile"`
	// State is the folder the matcher keeps its watches and its resume point in, by an absolute path; it must be
	// there.
	State string `json:"state"`
	// Control is the control socket the relay's moderation evicts listings through (package control), by an absolute
	// path: what an eviction names never alerts again. Its folder is made, its owner's alone, when it's not there.
	Control string `json:"control"`
	// Kinds are the kinds of listing the matcher reads, each addressable; left out, NIP-99's 30402 alone.
	Kinds []nostr.Kind `json:"kinds"`
	// Relay is the relay the matcher reads the listings from.
	Relay relayConfig `json:"relay"`
	// Store bounds the watches the matcher keeps; each bound left out keeps watchstore's default.
	Store storeConfig `json:"store"`
	// Limits bound what one client may hold of the API; each left out keeps its default.
	Limits serverLimits `json:"limits"`
}

// relayConfig is the relay the matcher reads listings from: those that arrive over the relay's socket, and those it
// stores through its scan, or over the socket too where it says the relay has none.
type relayConfig struct {
	// URL is the relay's WebSocket URL, such as its own port on loopback, read without the gate in front of it.
	URL string `json:"url"`
	// MaxMessage is the relay's max_message_length, in bytes: the longest message a read over its socket takes, and
	// the longest line its scan prints.
	MaxMessage config.Size `json:"maxMessage"`
	// Scan is the command that prints the relay's stored events, newest first, one event's JSON on each line, such as
	// the relay's own scan of its database, as package follow's ScanSource runs it: the binary's absolute path, then
	// the arguments it takes before the filter, which comes last; it runs with an empty environment, in the matcher's
	// own folder. A scan gives a second's listings whole, however many their authors date into it, where a read over
	// the socket gives them only as far as the relay's cap on a read: a listing past the cap would alert no watch.
	// Required, unless SocketOnly.
	Scan []string `json:"scan"`
	// SocketOnly reads the relay's stored events over its socket too, for a relay that has no scan, with the risk
	// Scan names; never with a Scan.
	SocketOnly bool `json:"socketOnly"`
}

// storeConfig is how many watches the matcher keeps, which the store takes as it opens.
type storeConfig struct {
	// MaxPerOwner is the most watches one owner keeps.
	MaxPerOwner int `json:"maxPerOwner"`
	// MaxWatches is the most watches the matcher keeps, of every owner.
	MaxWatches int `json:"maxWatches"`
}

// serverLimits bound what one client may hold of the API: the time to send its request's header, and the whole
// request with its body, the time to take its answer, the time an idle connection stays open, its header's and its
// body's bytes; and how many credentials the API remembers, so none is taken twice.
type serverLimits struct {
	// ReadHeader is the time to send a request's header.
	ReadHeader config.Duration `json:"readHeader"`
	// Read is the time to send a whole request, its body with it.
	Read config.Duration `json:"read"`
	// Write is the time to take an answer, from the end of the request's header.
	Write config.Duration `json:"write"`
	// Idle is the time a connection stays open between requests.
	Idle config.Duration `json:"idle"`
	// HeaderBytes is the most bytes a request's header holds.
	HeaderBytes config.Size `json:"headerBytes"`
	// BodyBytes is the most bytes a request's body holds: more than a watch the profile's limits take needs.
	BodyBytes config.Size `json:"bodyBytes"`
	// MaxRemembered is the most credentials the API remembers at once, each until its date leaves the window. When
	// it holds that many, it forgets the one whose date leaves the window soonest, which could then be taken again
	// until it does: so give it room for every request the API takes within the window.
	MaxRemembered int `json:"maxRemembered"`
}

// readConfig reads the configuration file at path, and refuses one that breaks its rules, saying where, as package
// strict does, never with what it holds; a value shaped like a key it refuses wherever it stands. What it leaves out
// keeps its default, and the profile's path comes back as one the matcher opens: beside the configuration when it's
// relative.
func readConfig(path string) (matcherConfig, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return matcherConfig{}, err
	}
	defaults := watchstore.DefaultLimits()
	c := matcherConfig{
		Kinds: []nostr.Kind{listingKind},
		Store: storeConfig{MaxPerOwner: defaults.MaxPerOwner, MaxWatches: defaults.MaxWatches},
		Limits: serverLimits{ReadHeader: config.Duration(defaultReadHeader), Read: config.Duration(defaultRead),
			Write: config.Duration(defaultWrite), Idle: config.Duration(defaultIdle), HeaderBytes: defaultHeaderBytes,
			BodyBytes: defaultBodyBytes, MaxRemembered: defaultMaxRemembered},
	}
	if err := strict.DecodeFile(data, &c, config.RefuseInlineKeys()); err != nil {
		return matcherConfig{}, err
	}
	var refusals strict.Collector
	c.check(&refusals)
	if err := refusals.Err(); err != nil {
		return matcherConfig{}, err
	}
	if !filepath.IsAbs(c.Profile) {
		c.Profile = filepath.Join(filepath.Dir(path), c.Profile)
	}
	return c, nil
}

// check refuses, into refusals, a configuration of another version, and each value it must give or can't give.
func (c matcherConfig) check(refusals *strict.Collector) {
	if c.V != configVersion {
		refusals.Refuse("$.v", unknownVersion)
	}
	if c.Listen == "" {
		refusals.Refuse("$.listen", noListen)
	}
	if !isOrigin(c.Origin) {
		refusals.Refuse("$.origin", badOrigin)
	}
	if c.Profile == "" {
		refusals.Refuse("$.profile", noProfile)
	}
	if !config.IsAbsolutePath(c.State) {
		refusals.Refuse("$.state", stateNotAbsolute)
	}
	if !config.IsAbsolutePath(c.Control) {
		refusals.Refuse("$.control", controlNotAbsolute)
	}
	if len(c.Kinds) == 0 {
		refusals.Refuse("$.kinds", noKinds)
	}
	for index, kind := range c.Kinds {
		switch {
		case kind.Class() != nostr.Addressable:
			refusals.Refuse(fmt.Sprintf("$.kinds[%d]", index), notListingKind)
		case slices.Contains(c.Kinds[:index], kind):
			refusals.Refuse(fmt.Sprintf("$.kinds[%d]", index), kindTwice)
		}
	}
	c.Relay.check("$.relay", refusals)
	if c.Store.MaxPerOwner < 1 {
		refusals.Refuse("$.store.maxPerOwner", badStoreLimits)
	}
	if c.Store.MaxWatches < 1 {
		refusals.Refuse("$.store.maxWatches", badStoreLimits)
	}
	c.Limits.check("$.limits", refusals)
}

// check refuses, into refusals at path, a bound of zero: a server without it would wait or hold without end.
func (l serverLimits) check(path string, refusals *strict.Collector) {
	for _, bound := range []struct {
		name  string
		value int64
	}{{"readHeader", int64(l.ReadHeader)}, {"read", int64(l.Read)}, {"write", int64(l.Write)},
		{"idle", int64(l.Idle)}, {"headerBytes", int64(l.HeaderBytes)}, {"bodyBytes", int64(l.BodyBytes)},
		{"maxRemembered", int64(l.MaxRemembered)}} {
		if bound.value <= 0 {
			refusals.Refuse(path+"."+bound.name, notAboveZero)
		}
	}
}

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

// sources are the relay as the matcher reads it, on clock: over its socket, live, for the listings that arrive, and
// through its scan, stored, for those it holds, which a follower takes as its Options.Stored; or no stored source for
// a relay with no scan, whose socket gives those too. It returns package follow's refusal of a value it checks.
func (c relayConfig) sources(clock follow.Clock) (live, stored follow.Source, err error) {
	socket, err := follow.NewSocketSource(c.URL, follow.SocketOptions{Dial: ws.DialOptions{
		Options: ws.Options{MaxMessage: int64(c.MaxMessage), Clock: clock}}})
	if err != nil {
		return nil, nil, err
	}
	if c.SocketOnly {
		return socket, nil, nil
	}
	scan, err := follow.NewScanSource(c.Scan, follow.ScanOptions{MaxLine: int(c.MaxMessage)})
	if err != nil {
		return nil, nil, err
	}
	return socket, scan, nil
}

// isOrigin reports whether text is an origin devices reach the API at: https and a host, with no user, path, query or
// fragment.
func isOrigin(text string) bool {
	parsed, err := url.Parse(text)
	return err == nil && parsed.Scheme == "https" && parsed.Host != "" && parsed.User == nil && parsed.Opaque == "" &&
		parsed.Path == "" && !strings.ContainsAny(text, "?#")
}
