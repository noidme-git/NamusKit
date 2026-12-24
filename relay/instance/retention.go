package instance

import "github.com/noidme-git/NamusKit/relay/config"

// Retention is how long a module's stores keep what they hold. A module that keeps personal data gives a retention
// for each store that holds it: the moderation worker's case and evidence stores, and the connection log of the
// gate or the blob server when it's on.
type Retention struct {
	// Events lists the relay's prunes: the kinds of event it deletes, and after how long.
	Events []EventRetention `json:"events"`
	// Cases is how long the moderation worker keeps a case's material, sealed, or nil for a module without it.
	Cases *config.Duration `json:"cases"`
	// Evidence is how long the moderation worker keeps evidence under the offline key, or nil for a module
	// without it.
	Evidence *config.Duration `json:"evidence"`
	// Connections is how long the connection log keeps a day's file, or nil when the module keeps none.
	Connections *config.Duration `json:"connections"`
}

// EventRetention is one of the relay's prunes.
type EventRetention struct {
	// Kinds lists the kinds of event it deletes: at least one, each in no other prune, so each kind has one age.
	Kinds []int `json:"kinds"`
	// After is how long an event of those kinds is kept.
	After config.Duration `json:"after"`
}

// store is one of a module's stores whose retention an instance gives.
type store struct {
	name     string
	duration *config.Duration
}

// stores lists the stores a retention may give, in the format's order.
func (r Retention) stores() []store {
	return []store{{"cases", r.Cases}, {"evidence", r.Evidence}, {"connections", r.Connections}}
}

// keeps reports whether a module keeps personal data in the named store, so that it must give the store's retention.
func (m Module) keeps(name string) bool {
	takes := m.Module.shape()
	if name == "connections" {
		return takes.logs && m.ConnectionLog
	}
	return takes.keepsCases && (name == "cases" || name == "evidence")
}

// checkRetention checks that a module gives a retention for each store that keeps personal data, and none for a store
// it doesn't keep, and checks the relay's prunes: each kind in one prune, once, so it has one age whatever order a
// reader takes them in.
func (m Module) checkRetention(c *checker, at string) {
	takes := m.Module.shape()
	if m.ConnectionLog && !takes.logs {
		c.refuse(at+".connectionLog", NotTaken)
	}
	for _, kept := range m.Retention.stores() {
		where := at + ".retention." + kept.name
		switch {
		case m.keeps(kept.name) && kept.duration == nil:
			c.refuse(where, MissingRetention)
		case !m.keeps(kept.name) && kept.duration != nil:
			c.refuse(where, NotTaken)
		}
	}
	if m.Retention.Events != nil && !takes.prunes {
		c.refuse(at+".retention.events", NotTaken)
		return
	}
	pruned := make(map[int]bool)
	for index, prune := range m.Retention.Events {
		where := at + ".retention.events" + item(index)
		if len(prune.Kinds) == 0 {
			c.refuse(where+".kinds", Missing)
		}
		for number, kind := range prune.Kinds {
			if path := where + ".kinds" + item(number); c.kind(path, kind) && pruned[kind] {
				c.refuse(path, Repeated)
			}
			pruned[kind] = true
		}
		if prune.After <= 0 {
			c.refuse(where+".after", Missing)
		}
	}
}
