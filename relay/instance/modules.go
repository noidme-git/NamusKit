package instance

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
	// Blob is the blob server.
	Blob Kind = "blob"
	// Push is the push relay.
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

// Module is one module an instance runs.
type Module struct {
	// Module names which module it is.
	Module Kind `json:"module"`
	// Profile is the path of the module's profile, relative to the instance file's folder, with slashes.
	Profile string `json:"profile"`
}

// check checks the module, which stands at path in the instance file.
func (m Module) check(c *checker, path string) {
	if m.Module == "" {
		c.refuse(path+".module", Missing)
	}
	if m.Profile != "" && !isRelativePath(m.Profile) {
		c.refuse(path+".profile", BadProfilePath)
	}
}
