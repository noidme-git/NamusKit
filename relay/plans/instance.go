package plans

import "slices"

// Instance is what a plan needs to know of the instance its executor runs on: the modules it runs beside its relay
// and its moderation worker, and how it labels its moderators' decisions in public. The operator's wiring makes it
// from the instance's file and its moderation profile; nothing here gives one.
type Instance struct {
	// Modules are the modules the instance runs beside its relay and its moderation worker. A plan leaves out a
	// step for a module it doesn't run.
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
	// Holds says a held subject is labelled held while it's held, by the held events' IDs alone, which only their
	// author knows, so the label tells no one else what's held. It needs a namespace.
	Holds bool
}

// check refuses an instance a plan can't be made for: a module this package doesn't know, and a namespace that isn't
// one or labels on holds with none.
func (in Instance) check() error {
	for _, module := range in.Modules {
		if !slices.Contains([]Module{ModulePolicy, ModuleSearch, ModuleBlob, ModuleCache, ModulePush}, module) {
			return ErrModule
		}
	}
	if in.Labels.Namespace != "" && !isPlainName(in.Labels.Namespace) || in.Labels.Holds && in.Labels.Namespace == "" {
		return ErrNamespace
	}
	return nil
}

// runs reports whether the instance runs module; every instance runs a step that needs none.
func (in Instance) runs(module Module) bool {
	return module == "" || slices.Contains(in.Modules, module)
}

// only is the steps the instance runs, in their order: a step for a module it doesn't run is left out, so it's
// skipped, not failed.
func (in Instance) only(steps []Step) []Step {
	return slices.DeleteFunc(steps, func(s Step) bool { return !in.runs(s.module()) })
}

// labels reports whether the instance labels in public.
func (in Instance) labels() bool {
	return in.Labels.Namespace != ""
}
