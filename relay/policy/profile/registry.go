package profile

import "github.com/noidme-git/NamusKit/relay/policy"

// Constructor makes one rule from its options, as a profile gives them. It reads them with o.Decode, checks the words
// they give its reasons with o.Words, resolves their references with o.Reference, checks that the instance names the
// secrets they name with o.Secret, and records anything else wrong with them with o.Refuse, each at its path under
// the options'. When it can't make the rule, it returns nil; a rule made from options it refused is never run.
type Constructor func(o *Options) policy.Rule

// Registry maps a rule's name, as a profile gives it, to the constructor that makes the rule. Each rule package adds
// its rules with a function of its own, such as Register(r *profile.Registry), which may take what its rules need
// from the program, and a program calls each of those as it makes a Registry: once, as it starts, or for each build,
// when what it gives them changes as it runs, such as its catalogue in force. Its zero value is empty and ready.
type Registry struct {
	constructors map[string]Constructor
}

// Add makes c the constructor of the rules a profile names name. It panics when name is empty or already taken, or c
// is nil, as a program that wires its rules wrong should fail at once.
func (r *Registry) Add(name string, c Constructor) {
	if name == "" || c == nil {
		panic("profile: a rule's constructor needs a name and a function")
	}
	if _, isTaken := r.constructors[name]; isTaken {
		panic("profile: two constructors for the rule " + name)
	}
	if r.constructors == nil {
		r.constructors = map[string]Constructor{}
	}
	r.constructors[name] = c
}

// constructor is the constructor registered for name; false for none, and for every name in a nil Registry.
func (r *Registry) constructor(name string) (Constructor, bool) {
	if r == nil {
		return nil, false
	}
	c, isRegistered := r.constructors[name]
	return c, isRegistered
}
