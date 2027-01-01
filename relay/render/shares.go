package render

import (
	"maps"
	"slices"
	"strings"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/instance"
)

// use is what a module does with a folder it opens.
type use int

// The uses, each as a module's command makes it.
const (
	reads   use = iota + 1 // reads what the folder holds
	keeps                  // keeps its state there, or changes what another keeps
	scans                  // reads the relay's events through strfry's scan of its database, which writes there too
	appends                // adds to the ban list, under the lock it makes beside it (package banfile)
	puts                   // puts the drafts of tickets in the spool (package spool)
	takes                  // reads the spool's drafts, and removes each it has taken
	serves                 // makes a socket there, and answers on it (package control)
	calls                  // connects to a socket another module serves there, which takes no write to its folder
)

// writes reports whether a module that uses a folder so writes there.
func (u use) writes() bool {
	switch u {
	case keeps, scans, appends, puts, takes, serves:
		return true
	}
	return false
}

// uses is what each module that opens a folder does there.
type uses map[instance.ModuleKind]use

// folder is a folder the instance keeps on its host: where it is, whose it is and with which permissions, as tmpfiles.d
// takes them, and what each module that opens it does there.
type folder struct {
	path, user, mode string
	uses             uses
	// byProcessID says the processes that write there are told apart by their IDs, so each has to count processes as
	// the host does.
	byProcessID bool
}

// usedBy reports whether any of modules opens the folder, and whether any writes there.
func (f folder) usedBy(modules []instance.ModuleKind) (opens, writes bool) {
	for _, module := range modules {
		opens, writes = opens || f.uses[module] != 0, writes || f.uses[module].writes()
	}
	return opens, writes
}

// shared is the table of the folders the relay's modules share, with what each module's command does there: which
// user a module's service runs as (user), and what its unit lets it write and hides from it (sandboxOf), come from
// it. A row's path is empty when the instance has no such folder. A module whose command comes to open one takes its
// place in the row.
func (l layout) shared() []folder {
	return []folder{
		// strfry keeps it, and opens it to write whichever of its commands it runs. The moderation worker runs strfry
		// too, by its configuration's store, to delete events and put them back; and it, the search relay and the blob
		// server read the relay's stored events through strfry's scan. LMDB, which strfry keeps it in, has each process
		// that reads it lock the byte of its lock file its ID gives.
		{path: l.database(), uses: uses{instance.Relay: keeps, instance.Search: scans, instance.Blob: scans,
			instance.Moderation: keeps}, byProcessID: true},
		{path: l.banFolder(), uses: uses{instance.Policy: reads, instance.Search: reads, instance.Blob: reads,
			instance.Moderation: appends}},
		// A spool names each draft's temporary file for the process that writes it.
		{path: l.drafts(), uses: uses{instance.Policy: puts, instance.Blob: puts, instance.Moderation: takes},
			byProcessID: true},
		// The moderation worker calls the first two: they take its orders, though its configuration can't name the
		// blob server's yet.
		{path: l.runtimeFolder(instance.Search), uses: uses{instance.Search: serves, instance.Moderation: calls}},
		{path: l.runtimeFolder(instance.Blob), uses: uses{instance.Blob: serves, instance.Moderation: calls}},
		// The operator's staff call it, through the worker's bridge, which no unit runs.
		{path: l.runtimeFolder(instance.Moderation), uses: uses{instance.Moderation: serves}},
	}
}

// folders are the folders the instance keeps on its host, each before those in it: each module's data folder, which
// that module alone opens, or, of the relay's, only the folders in it that its modules share; those they share; and the
// secrets'. Each is its user's alone but the last, which a service passes through to a secret of its own user's.
func (l layout) folders() []folder {
	const ownersAlone, passedThrough = "0700", "0711"
	var all []folder
	for _, module := range slices.Sorted(maps.Keys(l.running)) {
		data := folder{path: l.running[module].Data, user: l.user(module), mode: ownersAlone}
		if module != instance.Relay {
			data.uses = uses{module: keeps}
		}
		all = append(all, data)
	}
	for _, each := range l.shared() {
		if each.path != "" {
			each.user, each.mode = l.servicesUser(), ownersAlone
			all = append(all, each)
		}
	}
	return append(all, folder{path: secretsFolder, user: "root", mode: passedThrough,
		uses: uses{instance.Moderation: reads, instance.Push: reads}})
}

// sandbox is what a unit gives its service of the instance's: the user it runs as and, of the folders the instance
// keeps on its host, those it may write and those it can't see.
type sandbox struct {
	User   string
	Writes string   // the folders it writes in, as ReadWritePaths= takes them
	Hidden []string // the folders it opens nothing in, each as InaccessiblePaths= takes it
	// OwnProcessIDs says it counts processes apart from the host's, so it can't name another service's, to signal it.
	OwnProcessIDs bool
}

// sandboxOf is the sandbox of the service that runs modules, by the table: it sees the folders they open, and those
// that hold one, as nothing in a hidden folder can be seen; it writes in those they write in; and it counts processes
// as the host does where one of those tells its writers apart by their IDs.
func (l layout) sandboxOf(modules ...instance.ModuleKind) sandbox {
	given := sandbox{User: l.user(modules[0]), OwnProcessIDs: true}
	var opened, written []string
	folders := l.folders()
	for _, each := range folders {
		opens, writes := each.usedBy(modules)
		if opens {
			opened = append(opened, each.path)
		}
		if writes {
			written = append(written, each.path)
			given.OwnProcessIDs = given.OwnProcessIDs && !each.byProcessID
		}
	}
	for _, each := range folders {
		overlaps := func(path string) bool { return config.Overlaps(path, each.path) }
		if !slices.ContainsFunc(opened, overlaps) && !slices.ContainsFunc(given.Hidden, overlaps) {
			given.Hidden = append(given.Hidden, each.path)
		}
	}
	given.Writes = strings.Join(written, " ")
	return given
}
