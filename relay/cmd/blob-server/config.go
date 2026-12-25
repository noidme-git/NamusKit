package main

import (
	"fmt"
	"net/netip"
	"os"
	"path/filepath"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// configVersion is the version of the configuration format this server reads.
const configVersion = 1

// serverConfig is the server's configuration file, which -config names: where it listens, the proxy it trusts, and
// its namespaces. Paths are the deployment's; every app's own choices are in its namespace's profile. It names no
// cache purger yet, so each namespace purges with purge.NoCache: no shared cache, such as a CDN, may stand in front of
// the server until one is configured, or a blob taken down or quarantined stays served from the cache's copy for up to
// a year.
type serverConfig struct {
	// V is the configuration format's version.
	V int `json:"v"`
	// Listen is the address the server listens on, such as ":8080".
	Listen string `json:"listen"`
	// Proxy is the proxy in front of the server that says who its clients are; none for a server no proxy fronts.
	Proxy *proxyConfig `json:"proxy"`
	// Limits bound what one client may hold of the server; those it leaves out are the defaults.
	Limits limitsConfig `json:"limits"`
	// Namespaces are the apps the server serves, one each, by host.
	Namespaces []namespaceConfig `json:"namespaces"`
}

// proxyConfig names a proxy the server trusts to give its clients' addresses.
type proxyConfig struct {
	// From are the networks the proxy's connections come from.
	From []netip.Prefix `json:"from"`
	// Header is the header the proxy gives its client's address in.
	Header string `json:"header"`
}

// namespaceConfig is one namespace: its name, hosts and store root, as package blob checks them, its profile, and
// the files and sockets it shares with the relay.
type namespaceConfig struct {
	// Name names the namespace in the counts' lines.
	Name string `json:"name"`
	// Hosts are the hosts it answers on, the first the one its descriptors name.
	Hosts []string `json:"hosts"`
	// Store is the folder its blobs and their index are kept in, its own alone.
	Store string `json:"store"`
	// Profile is its profile's file: beside the configuration's when the path is relative.
	Profile string `json:"profile"`
	// Bans is the relay's ban list file.
	Bans string `json:"bans"`
	// Drafts is the spool folder the moderation worker reads ticket drafts from.
	Drafts string `json:"drafts"`
	// Control is the path of the socket the relay's moderation orders takedowns and quarantines on.
	Control string `json:"control"`
	// Relay is the relay whose events name its blobs, for retention; none where no event names them.
	Relay *relayConfig `json:"relay"`
}

// relayConfig is a relay a namespace reads events from: those that name its blobs, for its sweeps, and their authors,
// for relayKnown uploaders. It reads those that arrive over the relay's socket, and those the relay stores through its
// scan, or over the socket too where it says the relay has none.
type relayConfig struct {
	// URL is the relay's WebSocket URL, such as its own port on loopback.
	URL string `json:"url"`
	// MaxMessage is the relay's max_message_length, in bytes: the longest message a read over its socket takes, and the
	// longest line its scan prints.
	MaxMessage config.Size `json:"maxMessage"`
	// Scan is the command that prints the relay's stored events, newest first, one event's JSON on each line, such as
	// the relay's own scan of its database, as package follow's ScanSource runs it: the binary's absolute path, then
	// the arguments it takes before the filter, which comes last; it runs with an empty environment, in the server's
	// own folder. A scan gives a second's events whole, however many an author dates into it, where a read over the
	// socket gives them only as far as the relay's cap on a read: a blob that only an event past the cap names would
	// then be deleted while in use, and a key known only by such an event refused. Required, unless SocketOnly.
	Scan []string `json:"scan"`
	// SocketOnly reads the relay's stored events over its socket too, for a relay that has no scan, with the risk Scan
	// names; never with a Scan.
	SocketOnly bool `json:"socketOnly"`
}

// What a configuration is refused with, beside its values' own refusals.
const (
	unknownVersion strict.Problem = "a version this server doesn't read"
	noListen       strict.Problem = "no address to listen on"
	noFile         strict.Problem = "no path: the configuration names each file the namespace shares"
	noProxyHeader  strict.Problem = "no header: a proxy gives its client's address in one"
)

// What a namespace's relay is refused with.
const (
	noRelayURL        strict.Problem = "no url: a relay is read at its WebSocket URL"
	noMaxMessage      strict.Problem = "no maxMessage: the relay's max_message_length bounds what's read from it"
	noScan            strict.Problem = `no scan: a relay is read through its scan, or "socketOnly" says it has none`
	scanAndSocketOnly strict.Problem = `a scan and "socketOnly" together: a relay with a scan is read through it`
	scanNotAbsolute   strict.Problem = "not an absolute path: the scan's binary is never looked for on a PATH"
)

// readConfig reads the configuration file at path, and refuses one that breaks its rules, saying where, alike on every
// reading: a namespace's files it doesn't name in the order of its keys. Each namespace's profile path comes back as a
// path the server opens: beside the configuration when it's relative.
func readConfig(path string) (serverConfig, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return serverConfig{}, err
	}
	var c serverConfig
	if err := strict.DecodeFile(data, &c, config.RefuseInlineKeys()); err != nil {
		return serverConfig{}, err
	}
	var refusals strict.Collector
	if c.V != configVersion {
		refusals.Refuse("$.v", unknownVersion)
	}
	if c.Listen == "" {
		refusals.Refuse("$.listen", noListen)
	}
	if c.Proxy != nil && c.Proxy.Header == "" {
		refusals.Refuse("$.proxy.header", noProxyHeader)
	}
	for index, space := range c.Namespaces {
		at := fmt.Sprintf("$.namespaces[%d]", index)
		for _, file := range []struct{ key, path string }{{"profile", space.Profile}, {"bans", space.Bans},
			{"drafts", space.Drafts}, {"control", space.Control}} {
			if file.path == "" {
				refusals.Refuse(at+"."+file.key, noFile)
			}
		}
		if space.Profile != "" && !filepath.IsAbs(space.Profile) {
			c.Namespaces[index].Profile = filepath.Join(filepath.Dir(path), space.Profile)
		}
		if space.Relay != nil {
			space.Relay.check(at+".relay", &refusals)
		}
	}
	if err := refusals.Err(); err != nil {
		return serverConfig{}, err
	}
	if _, err := blob.NewNamespaces(c.namespaces()); err != nil {
		return serverConfig{}, fmt.Errorf("namespaces: %w", err)
	}
	return c, nil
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

// sources are the relay as a namespace reads it, on clock: over its socket, live, for the events that arrive, and
// through its scan, stored, for those it holds; or no stored source for a relay with no scan, whose socket gives those
// too. It returns package follow's refusal of a value it checks.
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

// namespaces are the configuration's namespaces as package blob checks them, each with its configuration.
func (c serverConfig) namespaces() []blob.Namespace[namespaceConfig] {
	list := make([]blob.Namespace[namespaceConfig], 0, len(c.Namespaces))
	for _, space := range c.Namespaces {
		list = append(list, blob.Namespace[namespaceConfig]{Name: space.Name, Hosts: space.Hosts,
			Store: space.Store, Profile: space})
	}
	return list
}

// proxy is the proxy the configuration trusts, or none.
func (c serverConfig) proxy() proxy {
	if c.Proxy == nil {
		return proxy{}
	}
	return proxy{from: c.Proxy.From, header: c.Proxy.Header}
}

// readProfile reads the profile file at path, and refuses one that breaks its rules, saying where.
func readProfile(path string) (profile, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return profile{}, err
	}
	var p profile
	if err := strict.DecodeFile(data, &p, config.RefuseInlineKeys()); err != nil {
		return profile{}, err
	}
	if p.V != profileVersion {
		return profile{}, strict.Errors{{Path: "$.v", Problem: unknownVersion}}
	}
	if err := p.Rules.Validate(); err != nil {
		return profile{}, fmt.Errorf("rules: %w", err)
	}
	if err := p.checkUploaders(); err != nil {
		return profile{}, err
	}
	if err := p.checkReportPace(); err != nil {
		return profile{}, err
	}
	return p, nil
}
