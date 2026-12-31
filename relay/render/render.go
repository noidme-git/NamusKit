package render

import (
	"cmp"
	"fmt"
	"io/fs"
	"slices"
	"strings"

	"github.com/noidme-git/NamusKit/relay/config"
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

// ErrSearchWithoutRelay is an instance that runs a search relay and no relay for it to follow: the search relay
// serves what its relay holds, and reads the relay's ban list.
const ErrSearchWithoutRelay Error = "render: the instance runs a search relay and no relay for it to follow"

// ErrModerationWithoutRelay is an instance that runs a moderation worker and no relay for it to moderate: the worker
// follows the relay on its own host, changes its database through strfry, and appends to its ban list.
const ErrModerationWithoutRelay Error = "render: the instance runs a moderation worker and no relay for it to moderate"

// ErrDataFolderNotPlain is a module's data folder that isn't plain names joined by slashes under the root, each as
// config.IsName takes one. The render writes a data folder in systemd's units and tmpfiles.d's lines, which read a
// space as a path's end and "%" as a specifier of their own, so a folder holding either would name another folder.
const ErrDataFolderNotPlain Error = "render: a data folder that isn't plain names joined by slashes, as systemd's " +
	"units and tmpfiles.d's lines take one"

// ErrSecretsFolder is an instance that keeps a secret outside the secrets' folder, or anything else in it. The units
// hide that folder from every service that reads no secret, the relay's above all, whose user the moderation worker's
// keys belong to, so a secret kept elsewhere would be hidden from none; and a module whose data folder is there, or an
// instance whose own folder it is, would have the folder both hidden and opened.
const ErrSecretsFolder Error = "render: the units hide " + secretsFolder + " from each service that reads no secret, " +
	"so it's to hold every secret of the instance's, and nothing else"

// Render renders the files that run in on its host, reading the profiles and the catalogue in force it names from
// folder, the folder of in's file, by their paths in in. It gives them sorted by path, and gives the same files,
// byte for byte, each time it renders an instance from the same profiles, whatever order the instance lists its sets
// in. Each module keeps its state in the data folder the instance names for it. It refuses an instance that runs a
// write policy, a search relay or a moderation worker and no relay (ErrPolicyWithoutRelay, ErrSearchWithoutRelay,
// ErrModerationWithoutRelay); one whose name can't name its services' users (ErrNameNotAUser); a data folder that
// systemd's files would read as another (ErrDataFolderNotPlain); a secret kept outside the secrets' folder, or
// anything else of the instance's kept in it (ErrSecretsFolder); and a profile or a catalogue it can't read: one
// folder doesn't hold, or one its package refuses, a write policy's profile its plugin can't build among them
// (profile.Build's refusals), with that package's error, naming the file's path in the instance.
func Render(in instance.Instance, folder fs.FS) ([]File, error) {
	if err := checkDataFolders(in); err != nil {
		return nil, err
	}
	if err := checkSecretsFolder(in); err != nil {
		return nil, err
	}
	in = inOrder(in)
	running := modulesOf(in)
	switch {
	case running.has(instance.Policy) && !running.has(instance.Relay):
		return nil, ErrPolicyWithoutRelay
	case running.has(instance.Search) && !running.has(instance.Relay):
		return nil, ErrSearchWithoutRelay
	case running.has(instance.Moderation) && !running.has(instance.Relay):
		return nil, ErrModerationWithoutRelay
	}
	if err := checkUserNames(in.Name); err != nil {
		return nil, err
	}
	where := layout{name: in.Name, running: running}
	read, err := readProfiles(in, running, folder)
	if err != nil {
		return nil, err
	}
	caps, events := readCapsOf(read.budget), eventLimitsOf(read.policy)
	files := units(where, in, events)
	files = append(files, users(where, in), folderFile(where))
	if relay, runs := running[instance.Relay]; runs {
		files = append(files, strfryConf(where, relay, caps, events))
		files = append(files, prunes(where, relay)...)
		if relay.NIP11 != nil {
			limits := limitationOf(relay, read.budget, caps, events, read.policy)
			document, err := nip11Document(where, *relay.NIP11, limits)
			if err != nil {
				return nil, err
			}
			files = append(files, document)
		}
		if policy, runs := running[instance.Policy]; runs {
			files = append(files, policyPlugin(where, policy))
		}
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

// checkDataFolders refuses, with ErrDataFolderNotPlain at its path in the instance file, a module's data folder that
// isn't plain names joined by slashes under the root. instance.Parse took it absolute and clean already.
func checkDataFolders(in instance.Instance) error {
	for index, module := range in.Modules {
		if !config.IsRelativePath(strings.TrimPrefix(module.Data, "/")) {
			return fmt.Errorf("%w: $.modules[%d].data", ErrDataFolderNotPlain, index)
		}
	}
	return nil
}

// checkSecretsFolder refuses, with ErrSecretsFolder at its path in the instance file, what would have the secrets'
// folder hold fewer than every secret of the instance's, or anything else: a secret kept elsewhere, a data folder in it
// or that holds it, and the one name that makes it the instance's own folder.
func checkSecretsFolder(in instance.Instance) error {
	if outside := in.SecretsOutside(secretsFolder); len(outside) > 0 {
		return fmt.Errorf("%w: $.secrets.%s", ErrSecretsFolder, outside[0])
	}
	for index, module := range in.Modules {
		if config.Overlaps(module.Data, secretsFolder) {
			return fmt.Errorf("%w: $.modules[%d].data", ErrSecretsFolder, index)
		}
	}
	if config.Overlaps(layout{name: in.Name}.instanceFile(), secretsFolder) {
		return fmt.Errorf("%w: $.name", ErrSecretsFolder)
	}
	return nil
}

// has reports whether the instance runs module.
func (m modules) has(module instance.ModuleKind) bool {
	_, runs := m[module]
	return runs
}
