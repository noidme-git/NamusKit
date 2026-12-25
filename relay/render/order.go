package render

import (
	"cmp"
	"slices"

	"github.com/noidme-git/NamusKit/relay/instance"
)

// inOrder is in with each of its sets, a list whose order means nothing, in the one order the render writes it in:
// its modules by name, each module's prunes by their kinds and then their age, and each prune's kinds by number. So
// what the render writes depends on what the instance says, never on the order its file lists a set in, and a dry run
// of an instance file only reordered shows no diff. It leaves in as it was.
func inOrder(in instance.Instance) instance.Instance {
	in.Modules = slices.Clone(in.Modules)
	slices.SortFunc(in.Modules, func(a, b instance.Module) int { return cmp.Compare(a.Module, b.Module) })
	for index := range in.Modules {
		prunes := slices.Clone(in.Modules[index].Retention.Events)
		for each := range prunes {
			prunes[each].Kinds = slices.Sorted(slices.Values(prunes[each].Kinds))
		}
		slices.SortFunc(prunes, func(a, b instance.EventRetention) int {
			return cmp.Or(slices.Compare(a.Kinds, b.Kinds), cmp.Compare(a.After, b.After))
		})
		in.Modules[index].Retention.Events = prunes
	}
	return in
}
