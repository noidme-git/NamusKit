package main

import (
	"fmt"
	"net/netip"
	"os"
	"path/filepath"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/httpserver"
	"github.com/noidme-git/NamusKit/relay/relaylink"
	"github.com/noidme-git/NamusKit/relay/strict"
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
	// Limits bound what one client may hold of the server (package httpserver): each left out keeps its default
	// (defaultLimits), and one of zero is refused.
	Limits httpserver.Limits `json:"limits"`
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
	// Relay is the relay whose events name its blobs, for retention, and whose authors are the keys relayKnown
	// uploaders are, read as package relaylink says; none where no event names them. Read over its socket, a crowded
	// second's stored events would stop at the relay's cap on a read: a blob that only an event past the cap names would
	// be deleted while in use, and a key known only by such an event refused, so a relay with a scan is read through it.
	Relay *relaylink.Config `json:"relay"`
}

// What a configuration is refused with, beside its values' own refusals.
const (
	unknownVersion strict.Problem = "a version this server doesn't read"
	noListen       strict.Problem = "no address to listen on"
	noFile         strict.Problem = "no path: the configuration names each file the namespace shares"
	noProxyHeader  strict.Problem = "no header: a proxy gives its client's address in one"
)

// readConfig reads the configuration file at path, and refuses one that breaks its rules, saying where, alike on every
// reading: a namespace's files it doesn't name in the order of its keys. A limit it leaves out keeps its default. Each
// namespace's profile path comes back as a path the server opens: beside the configuration when it's relative.
func readConfig(path string) (serverConfig, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return serverConfig{}, err
	}
	c := serverConfig{Limits: defaultLimits()}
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
	c.Limits.Check("$.limits", &refusals)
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
			space.Relay.Check(at+".relay", &refusals)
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
