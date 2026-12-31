package render

import (
	"slices"

	"github.com/noidme-git/NamusKit/relay/instance"
)

// layout is where an instance's files sit on its host: the render's own, the same for every instance but for its
// name, which instance.Parse keeps to letters, digits, ".", "_" and "-", so it can't climb out of a folder; and where
// the modules it runs keep their state, which is the instance's to say, in each one's data folder.
type layout struct {
	name    string
	running modules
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

// inInstanceFolder is the path on the host of a file in the instance's folder, given by its path in the instance: a
// profile, a list file beside one, or the catalogue in force.
func (l layout) inInstanceFolder(path string) string {
	return "/etc/relay/" + l.name + "/" + path
}

// secretsFolder is the folder the instance's secrets are kept in, all of them and nothing else (checkSecretsFolder), so
// the units can hide them from a service that reads none. Each secret in it is its reader's user's, as package keyfile
// takes one, so the folder is root's.
const secretsFolder = "/etc/relay/secrets"

// servicesUser is the services' user: the one user the modules that share the relay's files run as, as the packages
// they share them through take each other's files (banfile, spool, control).
func (l layout) servicesUser() string {
	return l.name + "-services"
}

// user is the user module runs as, which owns each folder it opens: the services' user for a module that shares a
// folder with another (shared), whichever of them the instance runs; one of its own for a module that shares none.
func (l layout) user(module instance.ModuleKind) string {
	if slices.ContainsFunc(l.shared(), func(each folder) bool { return each.uses[module] != 0 }) {
		return l.servicesUser()
	}
	return l.name + "-" + string(module)
}

// inServiceOf lists the modules module's service runs: the module, and in the relay's the write policy too, when the
// instance runs one, as strfry runs it as its plugin.
func (l layout) inServiceOf(module instance.ModuleKind) []instance.ModuleKind {
	if module == instance.Relay && l.running.has(instance.Policy) {
		return []instance.ModuleKind{instance.Relay, instance.Policy}
	}
	return []instance.ModuleKind{module}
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

// instanceFile is the path of the instance file, in the instance's folder beside its profiles, named for the
// instance: the file a command that runs an instance's module is given.
func (l layout) instanceFile() string {
	return l.inInstanceFolder(l.name + ".json")
}

// runtimeFolder is the folder under /run where module's service makes the sockets it serves, or "" when the instance
// doesn't run it.
func (l layout) runtimeFolder(module instance.ModuleKind) string {
	if !l.running.has(module) {
		return ""
	}
	return "/run/" + l.name + "-" + string(module)
}

// controlSocket is the path of the control socket module's service listens on (package control), in its runtime
// folder.
func (l layout) controlSocket(module instance.ModuleKind) string {
	return l.runtimeFolder(module) + "/control.sock"
}

// inRelaysData is the folder called name in the relay's data folder, or "" when the instance runs no relay.
func (l layout) inRelaysData(name string) string {
	relay, runs := l.running[instance.Relay]
	if !runs {
		return ""
	}
	return relay.Data + "/" + name
}

// database is the folder strfry keeps the relay's database in.
func (l layout) database() string {
	return l.inRelaysData("db")
}

// banFolder is the folder of the relay's ban list, which holds nothing else: a writer makes its lock beside the list,
// so it writes in the folder, and in none that holds more.
func (l layout) banFolder() string {
	return l.inRelaysData("bans")
}

// bans is the relay's ban list (package banfile).
func (l layout) bans() string {
	return l.banFolder() + "/bans.jsonl"
}

// drafts is the spool of ticket drafts (package spool), or "" when the instance runs no moderation worker, as nothing
// would take a draft out of it.
func (l layout) drafts() string {
	if !l.running.has(instance.Moderation) {
		return ""
	}
	return l.inRelaysData("drafts")
}

// onHost is where a file at path on the host goes under the folder a render is written to.
func onHost(path string) string {
	return "host" + path
}
