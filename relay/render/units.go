package render

import (
	"encoding/json"
	"slices"
	"strconv"
	"strings"

	"github.com/noidme-git/NamusKit/relay/instance"
)

// ErrNameNotAUser is an instance whose name can't name its services' users, which are the name, "-" and "services", or
// a module's: a lower-case letter, then lower-case letters, digits, "_" and "-", and short enough that each user's name
// takes at most 31 characters, as systemd takes them.
const ErrNameNotAUser Error = `render: the instance's name can't name its services' users: a lower-case letter, then ` +
	`lower-case letters, digits, "_" and "-", 20 at most`

// longestUserName is the longest name systemd takes for a user. An instance's name of 20 characters, the most it may
// have, leaves room in it for "-" and any module's name, "moderation" the longest, and for "-services".
const longestUserName = 31

// checkUserNames refuses an instance whose name can't name its services' users.
func checkUserNames(name string) error {
	if name == "" || name[0] < 'a' || name[0] > 'z' || len(name+"-"+string(instance.Moderation)) > longestUserName {
		return ErrNameNotAUser
	}
	for _, c := range []byte(name) {
		if !(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '_' || c == '-') {
			return ErrNameNotAUser
		}
	}
	return nil
}

// service is how a module runs as a service of its own: its program, what the service is called, and whether the
// program is one of these packages' commands, a Go program, rather than the relay's own software.
type service struct {
	program, title string
	command        bool
}

// serviceOf is module's service, and false for the write policy, which strfry runs as its plugin, in the relay's.
func serviceOf(module instance.ModuleKind) (service, bool) {
	switch module {
	case instance.Relay:
		return service{program: "strfry", title: "relay (strfry)"}, true
	case instance.Gate:
		return service{program: "relay-gate", title: "gate", command: true}, true
	case instance.Search:
		return service{program: "search-relay", title: "search relay", command: true}, true
	case instance.Blob:
		return service{program: "blob-server", title: "blob server", command: true}, true
	case instance.Push:
		return service{program: "push-relay", title: "push relay", command: true}, true
	case instance.Moderation:
		return service{program: "mod-worker", title: "moderation worker", command: true}, true
	}
	return service{}, false
}

// sandboxSettings are the settings that keep each unit's service to its own part of the host, a module's or the
// relay's prune: which of the instance's folders it may write and which it can't see, by its sandbox, and what of the
// host none of them needs. They come after a command's own list of the calls it may make, as systemd takes a filter's
// first list for its sense: of a command's list, which allows, the second takes calls away; alone, it refuses them.
const sandboxSettings = `ReadWritePaths={{.Sandbox.Writes}}
{{- with .Sandbox.Hidden}}
# What this service doesn't open, it can't see.
{{- range .}}
InaccessiblePaths={{.}}
{{- end}}
{{- end}}
# Its user namespace is its own: no other service of the instance's, even as this user, can trace it or read its memory.
PrivateUsers=yes
{{- if .Sandbox.OwnProcessIDs}}
# Its process IDs are its own: it can't name another service's process, to signal it.
PrivatePIDs=yes
{{- end}}
NoNewPrivileges=yes
CapabilityBoundingSet=
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
PrivateDevices=yes
ProtectKernelTunables=yes
ProtectKernelModules=yes
ProtectKernelLogs=yes
ProtectControlGroups=yes
ProtectClock=yes
ProtectHostname=yes
RestrictNamespaces=yes
RestrictRealtime=yes
RestrictSUIDSGID=yes
LockPersonality=yes
SystemCallArchitectures=native
SystemCallFilter=~@debug process_vm_readv process_vm_writev
SystemCallErrorNumber=EPERM
`

// unitTemplate is a module's systemd unit, with the values the render gives it.
const unitTemplate = `# The {{.Title}} of the instance {{.Instance}}, rendered from the instance.
# Render it again rather than edit it: the next render replaces it.

[Unit]
Description={{.Instance}} {{.Title}}
Wants=network-online.target
After={{.After}}
StartLimitIntervalSec=0

[Service]
Type=simple
User={{.Sandbox.User}}
Group={{.Sandbox.User}}
{{- range .Environment}}
Environment={{.}}
{{- end}}
ExecStart={{.ExecStart}}
Restart=always
RestartSec=3
TimeoutStopSec=20
UMask=0077
{{- with .Memory}}
MemoryMax={{.}}
{{- end}}
MemorySwapMax=0
{{- with .CPU}}
CPUQuota={{.}}%
{{- end}}
{{- with .Tasks}}
TasksMax={{.}}
{{- end}}
LimitNOFILE={{.OpenFiles}}
LimitCORE=0
{{- if .Command}}
MemoryDenyWriteExecute=yes
SystemCallFilter=@system-service
ProtectProc=invisible
ProcSubset=pid
RemoveIPC=yes
PrivateIPC=yes
{{- end}}
RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX
` + sandboxSettings + `{{- with .Port}}
SocketBindDeny=any
SocketBindAllow=tcp:{{.}}
{{- end}}

[Install]
WantedBy=multi-user.target
`

// unitValues are the values unitTemplate takes; a limit at zero is one the module leaves to the host.
type unitValues struct {
	Instance, Title, After, ExecStart   string
	Sandbox                             sandbox
	Environment                         []string
	Command                             bool
	Memory, CPU, Tasks, OpenFiles, Port int64
}

// defaultOpenFiles is how many files a service may hold open when its module's resources don't say: strfry holds one
// for each client's connection, and the host's own default of 1024 would turn clients away.
const defaultOpenFiles = 65536

// units renders a systemd unit for each module the instance runs as a service of its own: every one but the write
// policy, which runs in the relay's. Each keeps within its sandbox and its module's resources. The search relay's runs
// search-relay as its flags take it, with the relay's events' bounds the render worked out.
func units(where layout, in instance.Instance, events eventLimits) []File {
	var files []File
	for _, module := range in.Modules {
		run, isService := serviceOf(module.Module)
		if !isService {
			continue
		}
		values := unitValues{Instance: where.name, Title: run.title, After: "network-online.target",
			Sandbox: where.sandboxOf(where.inServiceOf(module.Module)...), Command: run.command,
			OpenFiles: defaultOpenFiles, Port: int64(module.Port)}
		switch module.Module {
		case instance.Relay:
			values.ExecStart = strfryCommand(where) + " relay"
		case instance.Search:
			values.ExecStart = searchCommand(where, module, events)
		default:
			values.ExecStart = where.program(run.program) + " -config " + where.commandConfig(module.Module)
		}
		if module.Module != instance.Relay && where.running.has(instance.Relay) {
			values.After += " " + where.unit(instance.Relay)
		}
		if run.command {
			// A Go program's traceback can show what its goroutines held, so it prints none.
			values.Environment = append(values.Environment, "GOTRACEBACK=none")
		}
		if limits := module.Resources; limits != nil {
			values.takeResources(*limits, run.command)
		}
		files = append(files, File{Path: onHost(where.unitFile(module.Module)), Mode: readable,
			Data: filled(unitTemplate, values)})
	}
	return files
}

// searchCommand is the command line search's unit runs search-relay with, as its flags take it: the instance file;
// its control socket, in its runtime folder; the relay's ban list; the relay's longest message, as strfry.conf
// sets it; the relay's scan, strfry's of its database, which gives a second's events whole, however many an author
// dates into it, where a read over the relay's socket stops at its cap; and the header the search module's front gives
// each client's address in, which the instance requires of it.
func searchCommand(where layout, search instance.Module, events eventLimits) string {
	scan, err := json.Marshal([]string{where.program("strfry"), "--config=" + where.strfryConf(), "scan"})
	if err != nil {
		panic("render: a list of strings fails to encode: " + err.Error()) // one always encodes
	}
	return strings.Join([]string{where.program("search-relay"),
		"-instance", execWord(where.instanceFile()),
		"-control", execWord(where.controlSocket(instance.Search)),
		"-bans", execWord(where.bans()),
		"-relay-max-message", strconv.FormatInt(events.messageBytes, 10),
		"-scan", execWord(string(scan)),
		"-client-address-header", execWord(search.ClientAddressHeader)}, " ")
}

// execWord is s as one word of a systemd unit's command line, which systemd reads back as s: as it is when it holds
// only letters, digits and "/._:@+,=-"; otherwise in double quotes, with a backslash before each backslash and
// double quote, and each "%" and "$" written twice, as systemd reads one as a specifier and the other as a variable,
// even in quotes.
func execWord(s string) string {
	isPlain := s != "" && !strings.ContainsFunc(s, func(r rune) bool {
		isLetterOrDigit := r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z' || r >= '0' && r <= '9'
		return !isLetterOrDigit && !strings.ContainsRune("/._:@+,=-", r)
	})
	if isPlain {
		return s
	}
	return `"` + strings.NewReplacer(`\`, `\\`, `"`, `\"`, "%", "%%", "$", "$$").Replace(s) + `"`
}

// takeResources sets the unit's limits from a module's resources: a command's Go runtime keeps its heap under three
// quarters of its memory, so it collects garbage before the service reaches its cap.
func (v *unitValues) takeResources(limits instance.Resources, command bool) {
	if limits.Memory != nil {
		v.Memory = int64(*limits.Memory)
		if command {
			v.Environment = append(v.Environment, "GOMEMLIMIT="+strconv.FormatInt(v.Memory/4*3, 10))
		}
	}
	if limits.CPU != nil {
		v.CPU = int64(*limits.CPU)
	}
	if limits.Tasks != nil {
		v.Tasks = int64(*limits.Tasks)
	}
	if limits.OpenFiles != nil {
		v.OpenFiles = int64(*limits.OpenFiles)
	}
}

// fileHeader opens a file the render writes for systemd: what it is, and that a render replaces it.
func fileHeader(what string) string {
	return "# " + what + ", rendered from the instance.\n" +
		"# Render it again rather than edit it: the next render replaces it.\n"
}

// users renders the sysusers.d file that makes the users the instance's services run as, each once.
func users(where layout, in instance.Instance) File {
	var out strings.Builder
	out.WriteString(fileHeader("The users the instance's services run as"))
	var made []string
	for _, module := range in.Modules {
		if user := where.user(module.Module); !slices.Contains(made, user) {
			made = append(made, user)
			out.WriteString("u " + user + " -\n")
		}
	}
	return File{Path: onHost("/etc/sysusers.d/" + where.name + ".conf"), Mode: readable, Data: []byte(out.String())}
}

// folderFile renders the tmpfiles.d file that makes the folders the instance keeps on its host, and the relay's ban
// list in its own, empty until the moderation worker bans anything.
func folderFile(where layout) File {
	var out strings.Builder
	out.WriteString(fileHeader("The folders the instance's services keep, each its user's alone, and its secrets'"))
	for _, each := range where.folders() {
		out.WriteString("d " + each.path + " " + each.mode + " " + each.user + " " + each.user + " -\n")
		if each.path == where.banFolder() {
			out.WriteString("f " + where.bans() + " 0600 " + each.user + " " + each.user + " -\n")
		}
	}
	return File{Path: onHost("/etc/tmpfiles.d/" + where.name + ".conf"), Mode: readable, Data: []byte(out.String())}
}
