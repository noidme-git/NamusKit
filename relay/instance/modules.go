package instance

import (
	"path"
	"slices"
	"strings"
)

// The largest TCP port.
const largestPort = 65535

// Kind names one of the modules an instance runs.
type Kind string

// The modules an instance can run.
const (
	// Relay is the event store and its socket.
	Relay Kind = "relay"
	// Gate is the gate in front of the relay: logins, read budgets and bans.
	Gate Kind = "gate"
	// Policy is the relay's write policy, the rules every event is checked against.
	Policy Kind = "policy"
	// Search is the search relay.
	Search Kind = "search"
	// Blob is the blob server, shared by apps, one namespace each.
	Blob Kind = "blob"
	// Push is the push relay, shared by apps, one profile each.
	Push Kind = "push"
	// Moderation is the moderation worker, with its case and evidence stores.
	Moderation Kind = "moderation"
)

// kinds lists every module, in the order the format names them.
func kinds() []Kind {
	return []Kind{Relay, Gate, Policy, Search, Blob, Push, Moderation}
}

// UnmarshalText reads a Kind, and refuses a module the format doesn't know with UnknownModule.
func (k *Kind) UnmarshalText(text []byte) error {
	for _, known := range kinds() {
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
	logs       bool // it may keep a connection log
	keepsCases bool // it keeps case material and evidence, which are personal data
}

// shape is what the module takes. One relay per app is the recommended deployment, so a module serves the
// instance's one app; only the blob server and the push relay keep no app's content and are shared by namespace.
func (k Kind) shape() shape {
	switch k {
	case Relay:
		return shape{listens: true, publishes: true, prunes: true}
	case Gate:
		return shape{listens: true, profiled: true, logs: true}
	case Search:
		return shape{listens: true, profiled: true, publishes: true}
	case Policy:
		return shape{profiled: true}
	case Moderation:
		return shape{profiled: true, keepsCases: true}
	case Blob:
		return shape{listens: true, shared: true, logs: true}
	case Push:
		return shape{listens: true, shared: true}
	}
	return shape{}
}

// Module is one module an instance runs.
type Module struct {
	// Module names which module it is. An instance runs each module at most once.
	Module Kind `json:"module"`
	// Profile is the path of the module's profile, relative to the instance file's folder, with slashes. Every
	// module but the relay, the blob server and the push relay takes one.
	Profile string `json:"profile"`
	// Apps lists the apps a shared module, the blob server or the push relay, serves: one or more, each with its
	// namespace's profile.
	Apps []App `json:"apps"`
	// Port is the port on the host's loopback a module that listens takes: the relay, the gate, the search relay,
	// the blob server and the push relay.
	Port int `json:"port"`
	// Route is where the instance's tunnel sends requests to a module that listens, or nil when nothing outside
	// the host reaches it.
	Route *Route `json:"route"`
	// NIP11 is a relay's NIP-11 document, or nil to leave the relay's own unchanged. The relay and the search relay
	// take one.
	NIP11 *NIP11 `json:"nip11"`
	// ConnectionLog turns on the connection log of the gate or the blob server, which then gives its retention.
	ConnectionLog bool `json:"connectionLog"`
	// Retention is how long the module's stores keep what they hold.
	Retention Retention `json:"retention"`
	// Resources are the most of its host the module's service may take, or nil to leave it unbounded.
	Resources *Resources `json:"resources"`
	// ClientAddressHeader names the header in which the relay's front, the gate or the tunnel that brings each client
	// to it on the host, gives the client's address; or is empty when its front gives none, and the relay then sees
	// every client at the host's own address. It's an HTTP field's name in lower case, and only the relay takes it.
	// Name only a header the front sets on every request, in place of any a client sent: one it passes on as a client
	// wrote it lets each client choose the address the relay counts its writes by.
	ClientAddressHeader string `json:"clientAddressHeader"`
}

// App is one app a shared module serves.
type App struct {
	// Name names the app's namespace, as a plain name, different from the module's other apps.
	Name string `json:"name"`
	// Profile is the path of the app's profile, relative to the instance file's folder, with slashes.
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

// checkModules checks each module, and that no two take one module, one port or one route.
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
	}
}

// check checks one module, which stands at path in the instance file, against what its kind takes.
func (m Module) check(c *checker, at string, hostnames []string) {
	if m.Module == "" {
		c.refuse(at+".module", Missing)
		return
	}
	takes := m.Module.shape()
	switch {
	case !takes.profiled && m.Profile != "":
		c.refuse(at+".profile", NotTaken)
	case takes.profiled:
		c.profile(at+".profile", m.Profile)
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
	m.checkRetention(c, at)
	m.checkResources(c, at)
	m.checkClientAddressHeader(c, at)
}

// check checks one app of a shared module, given the module's apps before it.
func (a App) check(c *checker, at string, earlier []App) {
	switch {
	case !c.required(at+".name", a.Name):
	case !isName(a.Name):
		c.refuse(at+".name", BadName)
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

// profile refuses a missing profile's path, or one that isn't relative and inside the instance's folder.
func (c *checker) profile(at, file string) {
	if c.required(at, file) && !isRelativePath(file) {
		c.refuse(at, BadProfilePath)
	}
}

// isRoutePath reports whether text is a route's path: "/" alone, or "/" and clean path elements, with no query,
// fragment, space or control character.
func isRoutePath(text string) bool {
	return strings.HasPrefix(text, "/") && path.Clean(text) == text && !strings.ContainsAny(text, "?# %\\") &&
		!hasControl(text)
}
