package render

import (
	"strconv"
	"strings"

	"github.com/noidme-git/NamusKit/relay/instance"
)

// ErrNameNotAUser is an instance whose name can't name its services' users, which are the name, "-" and the
// module's: a lower-case letter, then lower-case letters, digits, "_" and "-", and short enough that each user's name
// takes at most 31 characters, as systemd takes them.
const ErrNameNotAUser Error = `render: the instance's name can't name its services' users: a lower-case letter, then ` +
	`lower-case letters, digits, "_" and "-", 20 at most`

// longestUserName is the longest name systemd takes for a user; the longest module's, "-moderation", leaves 20
// characters of it for the instance's name.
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
User={{.User}}
Group={{.User}}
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
ReadWritePaths={{.Writes}}
{{- with .Runtime}}
RuntimeDirectory={{.}}
RuntimeDirectoryMode=0700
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
RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX
RestrictNamespaces=yes
RestrictRealtime=yes
RestrictSUIDSGID=yes
LockPersonality=yes
SystemCallArchitectures=native
{{- if .Command}}
MemoryDenyWriteExecute=yes
SystemCallFilter=@system-service
SystemCallErrorNumber=EPERM
ProtectProc=invisible
ProcSubset=pid
RemoveIPC=yes
PrivateIPC=yes
{{- end}}
{{- with .Port}}
SocketBindDeny=any
SocketBindAllow=tcp:{{.}}
{{- end}}

[Install]
WantedBy=multi-user.target
`

// unitValues are the values unitTemplate takes; a limit at zero is one the module leaves to the host, and Runtime,
// when it isn't empty, names the folder systemd makes under /run for the service alone.
type unitValues struct {
	Instance, Title, After, User, ExecStart, Writes, Runtime string
	Environment                                              []string
	Command                                                  bool
	Memory, CPU, Tasks, OpenFiles, Port                      int64
}

// defaultOpenFiles is how many files a service may hold open when its module's resources don't say: strfry holds one
// for each client's connection, and the host's own default of 1024 would turn clients away.
const defaultOpenFiles = 65536

// units renders a systemd unit for each module the instance runs as a service of its own: every one but the write
// policy, which runs in the relay's. Each runs as its own user, in its own data folder, within its resources. The
// search relay's runs search-relay as its flags take it, with the relay's events' bounds the render worked out.
func units(where layout, in instance.Instance, running modules, events eventLimits) []File {
	var files []File
	for _, module := range in.Modules {
		run, isService := serviceOf(module.Module)
		if !isService {
			continue
		}
		values := unitValues{Instance: where.name, Title: run.title, After: "network-online.target",
			User: where.user(module.Module), Writes: module.Data, Command: run.command,
			OpenFiles: defaultOpenFiles, Port: int64(module.Port)}
		switch module.Module {
		case instance.Relay:
			values.ExecStart = strfryCommand(where) + " relay"
			if running.has(instance.Policy) {
				values.Writes += " " + running[instance.Policy].Data
			}
		case instance.Search:
			values.ExecStart = searchCommand(where, module, running[instance.Relay], events)
			values.Runtime = where.runtimeFolder(module.Module)
		default:
			values.ExecStart = where.program(run.program) + " -config " + where.commandConfig(module.Module)
		}
		if module.Module != instance.Relay && running.has(instance.Relay) {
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
// its control socket, in the unit's runtime folder; the relay's ban list; the relay's longest message, as strfry.conf
// sets it; -socket-only, as the relay's database is the relay's user's alone, so the search relay reads the relay over
// its socket, where a second dated with more events than a read gives is read short; and the header the search
// module's front gives each client's address in, which the instance requires of it.
func searchCommand(where layout, search, relay instance.Module, events eventLimits) string {
	return strings.Join([]string{where.program("search-relay"),
		"-instance", execWord(where.instanceFile()),
		"-control", execWord(where.controlSocket(instance.Search)),
		"-bans", execWord(bans(relay)),
		"-relay-max-message", strconv.FormatInt(events.messageBytes, 10),
		"-socket-only",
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

// users renders the sysusers.d file that makes each service's user: the instance's name, "-" and its module's.
func users(where layout, in instance.Instance) File {
	var out strings.Builder
	out.WriteString(fileHeader("The users the instance's services run as"))
	for _, module := range in.Modules {
		if _, isService := serviceOf(module.Module); isService {
			out.WriteString("u " + where.user(module.Module) + " -\n")
		}
	}
	return File{Path: onHost("/etc/sysusers.d/" + where.name + ".conf"), Mode: readable, Data: []byte(out.String())}
}

// dataFolders renders the tmpfiles.d file that makes each module's data folder, its service's user's alone: the
// relay's database in the relay's, with the relay's ban list, empty until the moderation worker bans anything, and the
// write policy's folder for the relay's user, as strfry runs the policy.
func dataFolders(where layout, in instance.Instance) File {
	var out strings.Builder
	out.WriteString(fileHeader("The instance's data folders, each its service's alone"))
	folder := func(path string, owner instance.ModuleKind) {
		user := where.user(owner)
		out.WriteString("d " + path + " 0700 " + user + " " + user + " -\n")
	}
	for _, module := range in.Modules {
		switch module.Module {
		case instance.Relay:
			folder(module.Data, instance.Relay)
			folder(database(module), instance.Relay)
			user := where.user(instance.Relay)
			out.WriteString("f " + bans(module) + " 0600 " + user + " " + user + " -\n")
		case instance.Policy:
			folder(module.Data, instance.Relay)
		default:
			folder(module.Data, module.Module)
		}
	}
	return File{Path: onHost("/etc/tmpfiles.d/" + where.name + ".conf"), Mode: readable, Data: []byte(out.String())}
}
