package render

import (
	"fmt"

	"github.com/noidme-git/NamusKit/relay/instance"
)

// layout is where an instance's files sit on its host: the render's own, the same for every instance but for its
// name, which instance.Parse keeps to letters, digits, ".", "_" and "-", so it can't climb out of a folder; and each
// module's data folder, which the instance names.
type layout struct {
	name    string
	folders map[instance.ModuleKind]string // each module's data folder, as the instance names it
}

// layoutOf is where in's files sit on its host. It refuses a module's data folder the host's units and tmpfiles.d
// can't name as it's written, with ErrDataFolderNotPlain.
func layoutOf(in instance.Instance) (layout, error) {
	where := layout{name: in.Name, folders: make(map[instance.ModuleKind]string, len(in.Modules))}
	for _, module := range in.Modules {
		if !isPlainFolder(module.Data) {
			return layout{}, fmt.Errorf("%w: the %s module's", ErrDataFolderNotPlain, module.Module)
		}
		where.folders[module.Module] = module.Data
	}
	return where, nil
}

// isPlainFolder reports whether folder holds ASCII letters, digits, "/", ".", "_" and "-" alone, which every file the
// render writes reads as one path, as it's written.
func isPlainFolder(folder string) bool {
	for _, c := range []byte(folder) {
		if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '/' || c == '.' || c == '_' ||
			c == '-') {
			return false
		}
	}
	return folder != ""
}

// release is the folder of the instance's programs, in its bin folder, and of the files the render writes for them.
func (l layout) release() string {
	return "/opt/relay/" + l.name
}

// program is the path of one of the instance's programs.
func (l layout) program(name string) string {
	return l.release() + "/bin/" + name
}

// strfryConf is the path of the relay's configuration.
func (l layout) strfryConf() string {
	return l.release() + "/strfry.conf"
}

// nip11 is the path of the relay's NIP-11 document, which the gate serves.
func (l layout) nip11() string {
	return l.release() + "/nip11.json"
}

// policyPlugin is the path of the program strfry runs as its write-policy plugin.
func (l layout) policyPlugin() string {
	return l.release() + "/policy-plugin"
}

// profile is the path of one of the instance's profiles, given by its path in the instance.
func (l layout) profile(path string) string {
	return "/etc/relay/" + l.name + "/" + path
}

// data is the folder module keeps its data in, as the instance names it.
func (l layout) data(module instance.ModuleKind) string {
	return l.folders[module]
}

// user is the user module's service runs as, which owns its data folder.
func (l layout) user(module instance.ModuleKind) string {
	return l.name + "-" + string(module)
}

// unit is the name of module's systemd unit.
func (l layout) unit(module instance.ModuleKind) string {
	return l.unitNamed(string(module) + ".service")
}

// unitNamed is the name of the instance's systemd unit called suffix, such as "prune.timer".
func (l layout) unitNamed(suffix string) string {
	return l.name + "-" + suffix
}

// unitFile is the path of module's systemd unit.
func (l layout) unitFile(module instance.ModuleKind) string {
	return l.unitFileNamed(string(module) + ".service")
}

// unitFileNamed is the path of the instance's systemd unit called suffix.
func (l layout) unitFileNamed(suffix string) string {
	return "/etc/systemd/system/" + l.unitNamed(suffix)
}

// commandConfig is the path of the configuration a module's command reads, in its own format, beside the files the
// render writes; the render doesn't write it yet.
func (l layout) commandConfig(module instance.ModuleKind) string {
	return l.release() + "/" + string(module) + ".json"
}

// database is the folder the relay keeps its database in, in its data folder.
func (l layout) database() string {
	return l.data(instance.Relay) + "/db"
}

// loopback is the address each module listens on: the host's IPv6 loopback, so only the host reaches a module, the
// gate and the tunnel through it.
const loopback = "::1"

// onHost is where a file at path on the host goes under the folder a render is written to.
func onHost(path string) string {
	return "host" + path
}
