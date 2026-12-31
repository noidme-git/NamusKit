package render

import (
	"maps"
	"slices"

	"github.com/noidme-git/NamusKit/relay/instance"
)

// use is what a module does with a folder it opens.
type use int

// The uses, each as a module's command makes it.
const (
	reads   use = iota + 1 // reads what the folder holds
	keeps                  // keeps its state there, or changes what another keeps
	appends                // adds to the ban list, under the lock it makes beside it (package banfile)
	puts                   // puts the drafts of tickets in the spool (package spool)
	takes                  // reads the spool's drafts, and removes each it has taken
	serves                 // makes a socket there, and answers on it (package control)
	calls                  // connects to a socket another module serves there, which takes no write to its folder
)

// writes reports whether a module that uses a folder so writes there.
func (u use) writes() bool {
	switch u {
	case keeps, appends, puts, takes, serves:
		return true
	}
	return false
}

// uses is what each module that opens a folder does there.
type uses map[instance.ModuleKind]use

// folder is a folder the instance keeps on its host: where it is, the user it's kept for alone, and what each module
// that opens it does there.
type folder struct {
	path, user string
	uses       uses
}

// shared is the table of the folders the relay's modules share, with what each module's command does there: which
// user a module's service runs as (user), and what its unit lets it write (writtenBy), come from it. A row's path is
// empty when the instance has no such folder. A module whose command comes to open one takes its place in the row.
func (l layout) shared() []folder {
	return []folder{
		// strfry keeps it. The moderation worker runs strfry too, by its configuration's store, to delete from it.
		{path: l.database(), uses: uses{instance.Relay: keeps, instance.Moderation: keeps}},
		{path: l.banFolder(), uses: uses{instance.Policy: reads, instance.Search: reads, instance.Blob: reads,
			instance.Moderation: appends}},
		{path: l.drafts(), uses: uses{instance.Policy: puts, instance.Blob: puts, instance.Moderation: takes}},
		// The moderation worker calls the first two: they take its orders, though its configuration can't name them yet.
		{path: l.runtimeFolder(instance.Search), uses: uses{instance.Search: serves, instance.Moderation: calls}},
		{path: l.runtimeFolder(instance.Blob), uses: uses{instance.Blob: serves, instance.Moderation: calls}},
		// The operator's staff call it, through the worker's bridge, which no unit runs.
		{path: l.runtimeFolder(instance.Moderation), uses: uses{instance.Moderation: serves}},
	}
}

// folders are the folders the instance keeps on its host, each before those in it: each module's data folder, which
// that module alone opens, or, of the relay's, only the folders in it that its modules share; and those they share.
func (l layout) folders() []folder {
	var all []folder
	for _, module := range slices.Sorted(maps.Keys(l.running)) {
		data := folder{path: l.running[module].Data, user: l.user(module)}
		if module != instance.Relay {
			data.uses = uses{module: keeps}
		}
		all = append(all, data)
	}
	for _, each := range l.shared() {
		if each.path != "" {
			each.user = l.servicesUser()
			all = append(all, each)
		}
	}
	return all
}

// writtenBy lists the folders a service that runs modules writes in.
func (l layout) writtenBy(modules ...instance.ModuleKind) []string {
	var written []string
	for _, each := range l.folders() {
		if slices.ContainsFunc(modules, func(module instance.ModuleKind) bool { return each.uses[module].writes() }) {
			written = append(written, each.path)
		}
	}
	return written
}
