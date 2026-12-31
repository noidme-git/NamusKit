package instance

import (
	"net/netip"
	"slices"
	"strings"

	"github.com/noidme-git/NamusKit/relay/config"
)

// The largest TCP port, and the length of the ID git gives a commit (SHA-1, in hex).
const (
	largestPort  = 65535
	commitLength = 40
)

// ModuleKind names one of the modules an instance runs. "Kind" alone, in this package, is always an event's kind.
type ModuleKind string

// The modules an instance can run.
const (
	// Relay is the event store and its socket.
	Relay ModuleKind = "relay"
	// Gate is the gate in front of the relay: logins, read budgets and bans.
	Gate ModuleKind = "gate"
	// Policy is the relay's write policy, the rules every event is checked against.
	Policy ModuleKind = "policy"
	// Search is the search relay.
	Search ModuleKind = "search"
	// Blob is the blob server, shared by apps, one namespace each.
	Blob ModuleKind = "blob"
	// Push is the push relay, shared by apps, one profile each.
	Push ModuleKind = "push"
	// Moderation is the moderation worker, with its case and evidence stores.
	Moderation ModuleKind = "moderation"
)

// moduleKinds lists every module, in the order the format names them.
func moduleKinds() []ModuleKind {
	return []ModuleKind{Relay, Gate, Policy, Search, Blob, Push, Moderation}
}

// UnmarshalText reads a ModuleKind, and refuses a module the format doesn't know with UnknownModule.
func (k *ModuleKind) UnmarshalText(text []byte) error {
	for _, known := range moduleKinds() {
		if string(text) == string(known) {
			*k = known
			return nil
		}
	}
	return UnknownModule
}

// shape is what a module takes in an instance file.
type shape struct {
	listens    bool // it takes a port, and may take a route
	profiled   bool // it takes one profile, for the one app the instance serves
	shared     bool // it serves apps by namespace, and lists them, each with its profile
	publishes  bool // it is a relay, which may give its NIP-11 document
	prunes     bool // it stores events, and may delete kinds of them after a while
	pins       bool // it runs software built elsewhere, which the instance may pin to one release
	logs       bool // it may keep a connection log
	keepsCases bool // it keeps case material and evidence, which are personal data
	counts     bool // it counts what each client does by the address its front gives (clientAddressHeader)
	catalogued bool // it may name the catalogue in force its rules read: the write policy
	needsFront bool // it runs only with that header named: it budgets each client by its address
}

// shape is what the module takes. One relay per app is the recommended deployment, so a module serves the
// instance's one app; only the blob server and the push relay keep no app's content and are shared by namespace.
func (k ModuleKind) shape() shape {
	switch k {
	case Relay:
		return shape{listens: true, publishes: true, prunes: true, pins: true, counts: true}
	case Gate:
		return shape{listens: true, profiled: true, logs: true}
	case Search:
		return shape{listens: true, profiled: true, publishes: true, counts: true, needsFront: true}
	case Policy:
		return shape{profiled: true, catalogued: true}
	case Moderation:
		return shape{profiled: true, keepsCases: true}
	case Blob:
		return shape{listens: true, shared: true, logs: true}
	case Push:
		return shape{listens: true, shared: true}
	}
	return shape{}
}

// Loopback is where a module that listens takes its port on the host: the host's IPv6 loopback, which nothing but the
// host reaches. The modules reach each other there, and the instance's tunnel reaches those it routes to there.
func Loopback(port int) netip.AddrPort {
	return netip.AddrPortFrom(netip.IPv6Loopback(), uint16(port))
}

// Module is one module an instance runs.
type Module struct {
	// Module names which module it is. An instance runs each module at most once.
	Module ModuleKind `json:"module"`
	// Data is the folder on the host the module keeps its state in: an absolute path (config.IsAbsolutePath), apart
	// from every other module's, neither one of them nor holding one nor inside one (config.Overlaps), so no
	// module's store reaches another's. Every module keeps state, so every module gives one.
	Data string `json:"data"`
	// Profile is the path of the module's profile, relative to the instance file's folder, as config.IsRelativePath
	// takes one. Every module but the relay, the blob server and the push relay takes one.
	Profile string `json:"profile"`
	// Catalogue is the path of the catalogue in force (package catalogue), relative to the instance file's folder, as
	// config.IsRelativePath takes one: the one the write policy's catalogue and price rules check listings against,
	// and its quotas read a listing's category in (relay-policy --catalogue). Only the write policy takes one. With
	// none, a profile with such a rule doesn't build, and the render refuses it.
	Catalogue string `json:"catalogue"`
	// Apps lists the apps a shared module, the blob server or the push relay, serves: one or more, each with its
	// namespace's profile.
	Apps []App `json:"apps"`
	// Port is the port a module that listens takes on the host's loopback (Loopback): the relay, the gate, the search
	// relay, the blob server and the push relay.
	Port int `json:"port"`
	// Route is where the instance's tunnel sends requests to a module that listens, or nil when nothing outside
	// the host reaches it.
	Route *Route `json:"route"`
	// NIP11 is a relay's NIP-11 document, or nil to leave the relay's own unchanged. The relay and the search relay
	// take one.
	NIP11 *NIP11 `json:"nip11"`
	// Software pins the relay's software to one release, or is nil to leave the release to the build. Only the relay
	// takes it: every other module is a command of these packages, built with them.
	Software *Software `json:"software"`
	// ConnectionLog turns on the connection log of the gate or the blob server, which then gives its retention.
	ConnectionLog bool `json:"connectionLog"`
	// Retention is how long the module's stores keep what they hold.
	Retention Retention `json:"retention"`
	// Resources are the most of its host the module's service may take, or nil to leave it unbounded.
	Resources *Resources `json:"resources"`
	// ClientAddressHeader names the header in which the module's front, the gate or the tunnel that brings each client
	// to it on the host, gives the client's address. It's an HTTP field's name in lower case, with no "^" or "_",
	// which the relay can't match. The relay and the search relay take it. The relay may leave it empty, when its
	// front gives none, and then sees every client at the host's own address; the search relay, which budgets each
	// client's reads by its address, needs it, so it never serves every client as one. Name only a header the front
	// sets on every request, in place of any a client sent: one it passes on as a client wrote it lets each client
	// choose the address it's counted by.
	ClientAddressHeader string `json:"clientAddressHeader"`
}

// App is one app a shared module serves.
type App struct {
	// Name is the app's name, as config.IsAppName takes one, different from the module's other apps: the name the
	// shared module knows the app by.
	Name string `json:"name"`
	// Profile is the path of the app's profile, relative to the instance file's folder, as config.IsRelativePath
	// takes one.
	Profile string `json:"profile"`
}

// Route is where requests reach a module: one of the instance's hostnames, and a path on it.
type Route struct {
	// Hostname is one of the instance's hostnames.
	Hostname string `json:"hostname"`
	// Path is the path the module's requests start with: "/" and clean path elements, with no query.
	Path string `json:"path"`
}

// NIP11 is what a relay's NIP-11 document says about it.
type NIP11 struct {
	// Name is the relay's name.
	Name string `json:"name"`
	// Description says what the relay is for.
	Description string `json:"description"`
	// Contact is how to reach its operator.
	Contact string `json:"contact"`
}

// Software is one release of software built elsewhere: its version, and the commit it is built from.
type Software struct {
	// Version names the release, as a plain name (config.IsName).
	Version string `json:"version"`
	// Commit is the full ID git gives the commit the release is built from: 40 lower-case hexadecimal digits.
	Commit string `json:"commit"`
}

// checkModules checks each module, and that no two take one module, one port, one route or one data folder, nor
// keep their data one inside the other.
func (i Instance) checkModules(c *checker) {
	if len(i.Modules) == 0 {
		c.refuse("$.modules", Missing)
	}
	for index, module := range i.Modules {
		at := "$.modules" + item(index)
		module.check(c, at, i.Hostnames)
		earlier := i.Modules[:index]
		if module.Module != "" && slices.ContainsFunc(earlier, func(m Module) bool { return m.Module == module.Module }) {
			c.refuse(at+".module", Repeated)
		}
		if module.Port != 0 && slices.ContainsFunc(earlier, func(m Module) bool { return m.Port == module.Port }) {
			c.refuse(at+".port", Repeated)
		}
		if module.Route != nil && slices.ContainsFunc(earlier, func(m Module) bool {
			return m.Route != nil && *m.Route == *module.Route
		}) {
			c.refuse(at+".route", Repeated)
		}
		if config.IsAbsolutePath(module.Data) && slices.ContainsFunc(earlier, func(m Module) bool {
			return config.IsAbsolutePath(m.Data) && config.Overlaps(m.Data, module.Data)
		}) {
			c.refuse(at+".data", SharedDataFolder)
		}
	}
}

// check checks one module, which stands at path in the instance file, against what its module kind takes.
func (m Module) check(c *checker, at string, hostnames []string) {
	if m.Module == "" {
		c.refuse(at+".module", Missing)
		return
	}
	if c.required(at+".data", m.Data) && !config.IsAbsolutePath(m.Data) {
		c.refuse(at+".data", BadDataFolder)
	}
	takes := m.Module.shape()
	switch {
	case !takes.profiled && m.Profile != "":
		c.refuse(at+".profile", NotTaken)
	case takes.profiled:
		c.profile(at+".profile", m.Profile)
	}
	switch {
	case m.Catalogue == "":
	case !takes.catalogued:
		c.refuse(at+".catalogue", NotTaken)
	case !config.IsRelativePath(m.Catalogue):
		c.refuse(at+".catalogue", BadCataloguePath)
	}
	switch {
	case !takes.shared && m.Apps != nil:
		c.refuse(at+".apps", NotTaken)
	case takes.shared && len(m.Apps) == 0:
		c.refuse(at+".apps", Missing)
	}
	for index, app := range m.Apps {
		app.check(c, at+".apps"+item(index), m.Apps[:index])
	}
	switch {
	case !takes.listens && m.Port != 0:
		c.refuse(at+".port", NotTaken)
	case !takes.listens:
	case m.Port == 0:
		c.refuse(at+".port", Missing)
	case m.Port < 0 || m.Port > largestPort:
		c.refuse(at+".port", BadPort)
	}
	switch {
	case m.Route != nil && !takes.listens:
		c.refuse(at+".route", NotTaken)
	case m.Route != nil:
		m.Route.check(c, at+".route", hostnames)
	}
	if m.NIP11 != nil && !takes.publishes {
		c.refuse(at+".nip11", NotTaken)
	}
	switch {
	case m.Software != nil && !takes.pins:
		c.refuse(at+".software", NotTaken)
	case m.Software != nil:
		m.Software.check(c, at+".software")
	}
	m.checkRetention(c, at)
	m.checkResources(c, at)
	m.checkClientAddressHeader(c, at)
}

// check checks a pinned release gives its version, as a plain name, and its commit's full ID.
func (s Software) check(c *checker, at string) {
	if c.required(at+".version", s.Version) && !config.IsName(s.Version) {
		c.refuse(at+".version", BadVersion)
	}
	if c.required(at+".commit", s.Commit) && !isCommit(s.Commit) {
		c.refuse(at+".commit", BadCommit)
	}
}

// check checks one app of a shared module, given the module's apps before it.
func (a App) check(c *checker, at string, earlier []App) {
	switch {
	case !c.required(at+".name", a.Name):
	case !config.IsAppName(a.Name):
		c.refuse(at+".name", config.BadAppName)
	case slices.ContainsFunc(earlier, func(e App) bool { return e.Name == a.Name }):
		c.refuse(at+".name", Repeated)
	}
	c.profile(at+".profile", a.Profile)
}

// check checks a route's hostname is one of the instance's, and its path.
func (r Route) check(c *checker, at string, hostnames []string) {
	if c.required(at+".hostname", r.Hostname) && !slices.Contains(hostnames, r.Hostname) {
		c.refuse(at+".hostname", UnknownHostname)
	}
	if c.required(at+".path", r.Path) && !isRoutePath(r.Path) {
		c.refuse(at+".path", BadRoutePath)
	}
}

// profile refuses a missing profile's path, or one that isn't a relative path inside the instance's folder.
func (c *checker) profile(at, file string) {
	if c.required(at, file) && !config.IsRelativePath(file) {
		c.refuse(at, BadProfilePath)
	}
}

// isRoutePath reports whether text is a route's path: "/" alone, or an absolute path as config.IsAbsolutePath takes
// one, with no query, fragment, space, percent sign or backslash.
func isRoutePath(text string) bool {
	return text == "/" || (config.IsAbsolutePath(text) && !strings.ContainsAny(text, "?# %\\"))
}

// isCommit reports whether text is the full ID git gives a commit: 40 lower-case hexadecimal digits. A SHA-256
// repository's 64 digits read as a key, which a file refuses wherever it stands.
func isCommit(text string) bool {
	return len(text) == commitLength && strings.Trim(text, "0123456789abcdef") == ""
}
