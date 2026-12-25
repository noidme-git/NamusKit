package render

import (
	"cmp"
	"io/fs"
	"slices"

	"github.com/noidme-git/NamusKit/relay/instance"
)

// File is one file a render gives: where it goes, its permissions and what it holds.
type File struct {
	// Path is where the file goes, with slashes, under the folder a render is written to: host/ and the path it
	// takes on the instance's host, such as host/opt/relay/<name>/strfry.conf for /opt/relay/<name>/strfry.conf; or
	// tunnel/routes.json, the routes the instance's tunnel takes, which the host doesn't hold.
	Path string
	// Mode is the file's permissions: 0755 for a file the host runs, 0644 for any other.
	Mode fs.FileMode
	// Data is what the file holds.
	Data []byte
}

// The permissions a rendered file takes.
const (
	readable   fs.FileMode = 0o644
	executable fs.FileMode = 0o755
)

// Error is a refusal of this package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// ErrPolicyWithoutRelay is an instance that runs a write policy and no relay to run it: strfry runs the policy as its
// plugin.
const ErrPolicyWithoutRelay Error = "render: the instance runs a write policy and no relay to run it"

// ErrDataFolderNotPlain is an instance whose module keeps its data in a folder the host's files can't name as it's
// written: systemd's units and tmpfiles.d split a path at a space and read "%" as a specifier's start, so the render
// takes a data folder of ASCII letters, digits, "/", ".", "_" and "-" alone.
const ErrDataFolderNotPlain Error = `render: a module's data folder holds more than ASCII letters, digits, "/", ".", ` +
	`"_" and "-", which the host's units and tmpfiles.d can't name as it's written`

// Render renders the files that run in on its host, reading the profiles it names from folder, the folder of in's
// file, by their paths in in. It gives them sorted by path, and gives the same files, byte for byte, each time it
// renders an instance from the same profiles, whatever order the instance lists its sets in. It refuses an instance
// that runs a write policy and no relay; one whose name can't name its services' users (ErrNameNotAUser); one whose
// module keeps its data in a folder the host's files can't name as it's written (ErrDataFolderNotPlain); and a
// profile it can't read: one folder doesn't hold, or one its package refuses, with that package's error, naming the
// profile's path in the instance.
func Render(in instance.Instance, folder fs.FS) ([]File, error) {
	in = inOrder(in)
	running := modulesOf(in)
	if running.has(instance.Policy) && !running.has(instance.Relay) {
		return nil, ErrPolicyWithoutRelay
	}
	if err := checkUserNames(in.Name); err != nil {
		return nil, err
	}
	where, err := layoutOf(in)
	if err != nil {
		return nil, err
	}
	read, err := readProfiles(in, running, folder)
	if err != nil {
		return nil, err
	}
	files := units(where, in, running)
	files = append(files, users(where, in), dataFolders(where, in))
	if relay, runs := running[instance.Relay]; runs {
		caps, events := readCapsOf(read.budget), eventLimitsOf(read.policy)
		files = append(files, strfryConf(where, relay, running, caps, events))
		files = append(files, prunes(where, relay)...)
		if relay.NIP11 != nil {
			limits := limitationOf(relay, read.budget, caps, events, read.policy)
			document, err := nip11Document(where, *relay.NIP11, limits)
			if err != nil {
				return nil, err
			}
			files = append(files, document)
		}
	}
	if policy, runs := running[instance.Policy]; runs {
		files = append(files, policyPlugin(where, policy))
	}
	if routes, isReached := tunnelRoutes(in); isReached {
		files = append(files, routes)
	}
	slices.SortFunc(files, func(a, b File) int { return cmp.Compare(a.Path, b.Path) })
	return files, nil
}

// modules are the modules an instance runs, by module; it runs each once.
type modules map[instance.ModuleKind]instance.Module

// modulesOf gives the modules in runs.
func modulesOf(in instance.Instance) modules {
	running := modules{}
	for _, module := range in.Modules {
		running[module.Module] = module
	}
	return running
}

// has reports whether the instance runs module.
func (m modules) has(module instance.ModuleKind) bool {
	_, runs := m[module]
	return runs
}
