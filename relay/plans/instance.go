package plans

import (
	"net/url"
	"slices"
	"strings"
)

// Instance is what a plan needs to know of the instance its executor runs on: the links its relay answers at, the
// modules it runs beside its relay and its moderation worker, and how it labels its moderators' decisions in public.
// The operator's wiring makes it from the instance's file and its moderation profile; nothing here gives one.
type Instance struct {
	// Relays are the links the instance's relay answers at, ws or wss URLs, as a request to vanish (NIP-62) names
	// the relays it's meant for.
	Relays []string
	// Modules are the modules the instance runs beside its relay and its moderation worker. A plan leaves out a
	// step for a module it doesn't run, and a seal's blobs when it runs no blob server.
	Modules []Module
	// Labels is how it labels its moderators' decisions in public.
	Labels Labels
}

// Labels is how an instance labels its moderators' decisions in public (NIP-32): in its operator's namespace, and
// only with a Label's coarse words, never a reason. The zero Labels publishes none, so decisions travel only in
// private notices.
type Labels struct {
	// Namespace is the operator's label namespace, NIP-32's L, from its configuration: 1 to 128 ASCII letters,
	// digits, and - _ . or :. Empty for an instance that publishes no labels; given, a takedown labels what it removes
	// removed.
	Namespace string
	// Holds says a held subject is labelled held while it's held, by the held events' IDs alone: the label names no
	// address or key, so it tells that an event is held only to whoever knows its ID already, as its author, its
	// reporter and anyone who saw it before the hold do. It needs a namespace.
	Holds bool
}

// check refuses an instance a plan can't be made for: a module this package doesn't know, a namespace that isn't one
// or labels on holds with none, and a relay's link that isn't a ws or wss URL with a host and no user.
func (in Instance) check() error {
	for _, module := range in.Modules {
		if !slices.Contains([]Module{ModulePolicy, ModuleSearch, ModuleBlob, ModuleCache, ModulePush}, module) {
			return ErrModule
		}
	}
	if in.Labels.Namespace != "" && !isPlainName(in.Labels.Namespace) || in.Labels.Holds && in.Labels.Namespace == "" {
		return ErrNamespace
	}
	for _, relay := range in.Relays {
		if _, isRelay := relayOf(relay); !isRelay {
			return ErrRelay
		}
	}
	return nil
}

// runs reports whether the instance runs module; every instance runs a step that needs none.
func (in Instance) runs(module Module) bool {
	return module == "" || slices.Contains(in.Modules, module)
}

// only is the steps the instance runs, in their order, each as it runs it: a step for a module it doesn't run is
// left out, so it's skipped, not failed; and so are a seal's blobs on an instance with no blob server, which alone
// keeps a blob's bytes, with a seal that names nothing else.
func (in Instance) only(steps []Step) []Step {
	var kept []Step
	for _, step := range steps {
		if step.Kind == KindSeal && !in.runs(ModuleBlob) {
			step.Blobs = nil
			if len(step.Events)+len(step.Addresses)+len(step.Keys) == 0 {
				continue
			}
		}
		if in.runs(step.module()) {
			kept = append(kept, step)
		}
	}
	return kept
}

// labels reports whether the instance labels in public.
func (in Instance) labels() bool {
	return in.Labels.Namespace != ""
}

// answersAt reports whether one of the instance's relays is relay, each as relayOf compares them.
func (in Instance) answersAt(relay string) bool {
	asked, isRelay := relayOf(relay)
	return isRelay && slices.ContainsFunc(in.Relays, func(own string) bool {
		compared, _ := relayOf(own)
		return compared == asked
	})
}

// relayOf is a relay's link as two links to one relay compare: its scheme and host in lower case, without the
// scheme's own port, and without a path of "/" alone. It returns false for text that isn't a ws or wss URL with a
// host and no user.
func relayOf(text string) (string, bool) {
	link, err := url.Parse(text)
	if err != nil || link.Scheme != "ws" && link.Scheme != "wss" || link.Hostname() == "" || link.User != nil ||
		link.Opaque != "" {
		return "", false
	}
	host := strings.TrimSuffix(link.Host, ":")
	if port := link.Port(); link.Scheme == "ws" && port == "80" || link.Scheme == "wss" && port == "443" {
		host = strings.TrimSuffix(host, ":"+port)
	}
	path := link.EscapedPath()
	if path == "/" {
		path = ""
	}
	return link.Scheme + "://" + strings.ToLower(host) + path, true
}
