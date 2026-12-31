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
	"github.com/noidme-git/NamusKit/relay/httpserver"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/relaylink"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/watchstore"
)

// configVersion is the version of the configuration format the matcher reads, its "v".
const configVersion = 1

// listingKind is the kind of listing the matcher reads when its configuration names none: NIP-99's classified
// listing.
const listingKind nostr.Kind = 30402

// defaultLimits are the bounds the API keeps on a client where its configuration gives none: ten seconds to send a
// request's header, thirty to send the whole request and to take its answer, two minutes for an idle connection, 16
// KiB of header and 64 KiB of body; credentials a minute old, as NIP-98 suggests, and 10,000 of them remembered.
func defaultLimits() serverLimits {
	return serverLimits{Limits: httpserver.Limits{ReadHeader: config.Duration(10 * time.Second),
		Read: config.Duration(30 * time.Second), Write: config.Duration(30 * time.Second),
		Idle: config.Duration(2 * time.Minute), HeaderBytes: 16 << 10}, BodyBytes: 64 << 10,
		CredentialAge: config.Duration(time.Minute), MaxRemembered: 10_000}
}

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
	// Relay is the relay the matcher reads the listings from (package relaylink): those that arrive over its socket,
	// and those it stores through its scan, which gives a second's listings whole, however many their authors date
	// into it, where a read over the socket gives them only as far as the relay's cap on a read, so a listing past
	// the cap would alert no watch.
	Relay relaylink.Config `json:"relay"`
	// Store bounds the watches the matcher keeps; each bound left out keeps watchstore's default.
	Store storeConfig `json:"store"`
	// Limits bound what one client may hold of the API; each left out keeps its default.
	Limits serverLimits `json:"limits"`
}

// storeConfig is how many watches the matcher keeps, which the store takes as it opens.
type storeConfig struct {
	// MaxPerOwner is the most watches one owner keeps.
	MaxPerOwner int `json:"maxPerOwner"`
	// MaxWatches is the most watches the matcher keeps, of every owner.
	MaxWatches int `json:"maxWatches"`
}

// serverLimits bound what one client may hold of the API (package httpserver): the time to send its request's header,
// and the whole request with its body, the time to take its answer, the time an idle connection stays open, its
// header's and its body's bytes; and how old a credential may be, and how many the API remembers, so none is taken
// twice.
type serverLimits struct {
	httpserver.Limits
	// BodyBytes is the most bytes a request's body holds: more than a watch the profile's limits take needs.
	BodyBytes config.Size `json:"bodyBytes"`
	// CredentialAge is how long before the API's time a request's credential may be dated, and so how long the API
	// remembers each it takes. It's the configuration's, not the profile's, so it can't change while the API runs: an
	// age made longer would let every credential forgotten since pass again.
	CredentialAge config.Duration `json:"credentialAge"`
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
		Kinds:  []nostr.Kind{listingKind},
		Store:  storeConfig{MaxPerOwner: defaults.MaxPerOwner, MaxWatches: defaults.MaxWatches},
		Limits: defaultLimits(),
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
	c.Relay.Check("$.relay", refusals)
	if c.Store.MaxPerOwner < 1 {
		refusals.Refuse("$.store.maxPerOwner", badStoreLimits)
	}
	if c.Store.MaxWatches < 1 {
		refusals.Refuse("$.store.maxWatches", badStoreLimits)
	}
	c.Limits.check("$.limits", refusals)
}

// check refuses, into refusals at path, a bound of zero: the server's own (httpserver.Limits), a body of no bytes,
// credentials of no age, or none remembered.
func (l serverLimits) check(path string, refusals *strict.Collector) {
	l.Limits.Check(path, refusals)
	if l.BodyBytes <= 0 {
		refusals.Refuse(path+".bodyBytes", notAboveZero)
	}
	if l.CredentialAge <= 0 {
		refusals.Refuse(path+".credentialAge", notAboveZero)
	}
	if l.MaxRemembered <= 0 {
		refusals.Refuse(path+".maxRemembered", notAboveZero)
	}
}

// isOrigin reports whether text is an origin devices reach the API at: https and a host, with no user, path, query or
// fragment.
func isOrigin(text string) bool {
	parsed, err := url.Parse(text)
	return err == nil && parsed.Scheme == "https" && parsed.Host != "" && parsed.User == nil && parsed.Opaque == "" &&
		parsed.Path == "" && !strings.ContainsAny(text, "?#")
}
