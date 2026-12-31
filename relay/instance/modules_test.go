package instance_test

import (
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// withModules is an instance on two hostnames that runs the modules given, as the JSON of the modules' array.
func withModules(modules string) string {
	return `{"v":1,"name":"sample","host":{"provider":"example-cloud","region":"region-1","size":"small"},
 "hostnames":["relay.example.org","push.example.org"],"modules":[` + modules + `]}`
}

// modulesOf lists the modules an instance runs, in its order.
func modulesOf(i instance.Instance) []instance.ModuleKind {
	var found []instance.ModuleKind
	for _, module := range i.Modules {
		found = append(found, module.Module)
	}
	return found
}

// appsOf lists the names of the apps a module serves, in its order.
func appsOf(m instance.Module) []string {
	var found []string
	for _, app := range m.Apps {
		found = append(found, app.Name)
	}
	return found
}

func TestAnAppsInstanceNamesItsModules(t *testing.T) {
	got, err := parse(t, []byte(withModules(`
 {"module":"relay","data":"/var/lib/relay","port":7777,"nip11":{"name":"A sample relay","contact":"ops@example.org"}},
 {"module":"gate","data":"/var/lib/gate","profile":"profiles/gate.json","port":7778,"route":{"hostname":"relay.example.org","path":"/"}},
 {"module":"policy","data":"/var/lib/policy","profile":"profiles/policy.json"},
 {"module":"push","data":"/var/lib/push","port":7779,"route":{"hostname":"relay.example.org","path":"/push/v1"},
  "apps":[{"name":"sample","profile":"profiles/push.json"}]}`)))
	if err != nil {
		t.Fatalf("refused: %v", err)
	}
	if want := []instance.ModuleKind{instance.Relay, instance.Gate, instance.Policy, instance.Push}; !slices.Equal(modulesOf(got), want) {
		t.Fatalf("runs %v, want %v", modulesOf(got), want)
	}
	gate := got.Modules[1]
	if gate.Port != 7778 || gate.Route == nil || *gate.Route != (instance.Route{Hostname: "relay.example.org", Path: "/"}) {
		t.Fatalf("gate %+v", gate)
	}
	if got.Modules[0].NIP11 == nil || got.Modules[0].NIP11.Name != "A sample relay" {
		t.Fatalf("relay %+v", got.Modules[0])
	}
	if apps := appsOf(got.Modules[3]); !slices.Equal(apps, []string{"sample"}) {
		t.Fatalf("push serves %v", apps)
	}
}

func TestASharedPushRelayListsItsApps(t *testing.T) {
	got, err := parse(t, []byte(withModules(`
 {"module":"push","data":"/var/lib/push","port":7779,"route":{"hostname":"push.example.org","path":"/push/v1"},
  "apps":[{"name":"chat","profile":"apps/chat.json"},{"name":"market","profile":"apps/market.json"}]}`)))
	if err != nil {
		t.Fatalf("refused: %v", err)
	}
	if !slices.Equal(modulesOf(got), []instance.ModuleKind{instance.Push}) {
		t.Fatalf("runs %v", modulesOf(got))
	}
	push := got.Modules[0]
	if apps := appsOf(push); !slices.Equal(apps, []string{"chat", "market"}) || push.Apps[1].Profile != "apps/market.json" {
		t.Fatalf("push serves %+v", push.Apps)
	}
}

func TestModuleRefusals(t *testing.T) {
	const push = `{"module":"push","data":"/var/lib/push","port":7779,"apps":[{"name":"chat","profile":"apps/chat.json"}]}`
	tests := []struct {
		name, modules string
		want          strict.Errors
	}{
		{"an unknown module", `{"module":"mailer"}`,
			strict.Errors{{Path: "$.modules[0].module", Problem: instance.UnknownModule}}},
		{"no module", `{"profile":"profiles/policy.json"}`,
			strict.Errors{{Path: "$.modules[0].module", Problem: instance.Missing}}},
		{"a module twice", `{"module":"policy","data":"/var/lib/policy","profile":"a.json"},{"module":"policy","data":"/var/lib/policy-2","profile":"b.json"}`,
			strict.Errors{{Path: "$.modules[1].module", Problem: instance.Repeated}}},
		{"no profile", `{"module":"policy","data":"/var/lib/policy"}`,
			strict.Errors{{Path: "$.modules[0].profile", Problem: instance.Missing}}},
		{"a profile outside the folder", `{"module":"policy","data":"/var/lib/policy","profile":"../policy.json"}`,
			strict.Errors{{Path: "$.modules[0].profile", Problem: instance.BadProfilePath}}},
		{"a profile's path with a space", `{"module":"policy","data":"/var/lib/policy","profile":"profiles/x y.json"}`,
			strict.Errors{{Path: "$.modules[0].profile", Problem: instance.BadProfilePath}}},
		{"a profile from the root", `{"module":"policy","data":"/var/lib/policy","profile":"/etc/policy.json"}`,
			strict.Errors{{Path: "$.modules[0].profile", Problem: instance.BadProfilePath}}},
		{"a profile on a shared module", `{"module":"push","data":"/var/lib/push","port":7779,"profile":"push.json",
			"apps":[{"name":"chat","profile":"apps/chat.json"}]}`,
			strict.Errors{{Path: "$.modules[0].profile", Problem: instance.NotTaken}}},
		{"a shared module with no apps", `{"module":"blob","data":"/var/lib/blob","port":7780}`,
			strict.Errors{{Path: "$.modules[0].apps", Problem: instance.Missing}}},
		{"apps on a module for one app", `{"module":"gate","data":"/var/lib/gate","profile":"gate.json","port":7778,
			"apps":[{"name":"chat","profile":"apps/chat.json"}]}`,
			strict.Errors{{Path: "$.modules[0].apps", Problem: instance.NotTaken}}},
		{"an app twice", `{"module":"push","data":"/var/lib/push","port":7779,
			"apps":[{"name":"chat","profile":"apps/a.json"},{"name":"chat","profile":"apps/b.json"}]}`,
			strict.Errors{{Path: "$.modules[0].apps[1].name", Problem: instance.Repeated}}},
		{"an app with no profile", `{"module":"push","data":"/var/lib/push","port":7779,"apps":[{"name":"chat"}]}`,
			strict.Errors{{Path: "$.modules[0].apps[0].profile", Problem: instance.Missing}}},
		{"an app with no name", `{"module":"push","data":"/var/lib/push","port":7779,"apps":[{"profile":"apps/chat.json"}]}`,
			strict.Errors{{Path: "$.modules[0].apps[0].name", Problem: instance.Missing}}},
		{"an app's name that climbs", `{"module":"push","data":"/var/lib/push","port":7779,"apps":[{"name":"..","profile":"apps/chat.json"}]}`,
			strict.Errors{{Path: "$.modules[0].apps[0].name", Problem: config.BadAppName}}},
		{"an app's name in capitals", `{"module":"blob","data":"/var/lib/blob","port":7780,"apps":[{"name":"Chat","profile":"apps/chat.json"}]}`,
			strict.Errors{{Path: "$.modules[0].apps[0].name", Problem: config.BadAppName}}},
		{"an app's name that starts with a digit", `{"module":"blob","data":"/var/lib/blob","port":7780,"apps":[{"name":"9lives","profile":"apps/chat.json"}]}`,
			strict.Errors{{Path: "$.modules[0].apps[0].name", Problem: config.BadAppName}}},
		{"an app's name with a dot", `{"module":"push","data":"/var/lib/push","port":7779,"apps":[{"name":"a.b","profile":"apps/chat.json"}]}`,
			strict.Errors{{Path: "$.modules[0].apps[0].name", Problem: config.BadAppName}}},
		{"a port on a module that doesn't listen", `{"module":"policy","data":"/var/lib/policy","profile":"policy.json","port":7777}`,
			strict.Errors{{Path: "$.modules[0].port", Problem: instance.NotTaken}}},
		{"no port on a module that listens", `{"module":"relay","data":"/var/lib/relay"}`,
			strict.Errors{{Path: "$.modules[0].port", Problem: instance.Missing}}},
		{"a port out of range", `{"module":"relay","data":"/var/lib/relay","port":70000}`,
			strict.Errors{{Path: "$.modules[0].port", Problem: instance.BadPort}}},
		{"a port twice", `{"module":"relay","data":"/var/lib/relay","port":7777},` + `{"module":"gate","data":"/var/lib/gate","profile":"gate.json","port":7777}`,
			strict.Errors{{Path: "$.modules[1].port", Problem: instance.Repeated}}},
		{"a route to a hostname not listed", `{"module":"relay","data":"/var/lib/relay","port":7777,
			"route":{"hostname":"other.example.org","path":"/"}}`,
			strict.Errors{{Path: "$.modules[0].route.hostname", Problem: instance.UnknownHostname}}},
		{"a route with no path", `{"module":"relay","data":"/var/lib/relay","port":7777,"route":{"hostname":"relay.example.org"}}`,
			strict.Errors{{Path: "$.modules[0].route.path", Problem: instance.Missing}}},
		{"a route's relative path", `{"module":"relay","data":"/var/lib/relay","port":7777,
			"route":{"hostname":"relay.example.org","path":"search"}}`,
			strict.Errors{{Path: "$.modules[0].route.path", Problem: instance.BadRoutePath}}},
		{"a route's path that climbs", `{"module":"relay","data":"/var/lib/relay","port":7777,
			"route":{"hostname":"relay.example.org","path":"/a/../b"}}`,
			strict.Errors{{Path: "$.modules[0].route.path", Problem: instance.BadRoutePath}}},
		{"a route's path with a query", `{"module":"relay","data":"/var/lib/relay","port":7777,
			"route":{"hostname":"relay.example.org","path":"/a?b"}}`,
			strict.Errors{{Path: "$.modules[0].route.path", Problem: instance.BadRoutePath}}},
		{"a route twice", `{"module":"relay","data":"/var/lib/relay","port":7777,"route":{"hostname":"relay.example.org","path":"/"}},
			{"module":"gate","data":"/var/lib/gate","profile":"gate.json","port":7778,"route":{"hostname":"relay.example.org","path":"/"}}`,
			strict.Errors{{Path: "$.modules[1].route", Problem: instance.Repeated}}},
		{"a route on a module that doesn't listen", `{"module":"policy","data":"/var/lib/policy","profile":"policy.json",
			"route":{"hostname":"relay.example.org","path":"/"}}`,
			strict.Errors{{Path: "$.modules[0].route", Problem: instance.NotTaken}}},
		{"NIP-11 on the search relay", `{"module":"search","data":"/var/lib/search","profile":"search.json","port":7781,` +
			`"clientAddressHeader":"x-client-address","nip11":{"name":"Search"}}`, nil},
		{"NIP-11 on a module that isn't a relay", `{"module":"gate","data":"/var/lib/gate","profile":"gate.json","port":7778,"nip11":{"name":"Gate"}}`,
			strict.Errors{{Path: "$.modules[0].nip11", Problem: instance.NotTaken}}},
		{"a shared module beside an app's", push + `,{"module":"policy","data":"/var/lib/policy","profile":"policy.json"}`, nil},
		// The catalogue in force is the write policy's to read (relay-policy --catalogue), from the instance's folder.
		{"the catalogue in force, on the write policy", `{"module":"policy","data":"/var/lib/policy",` +
			`"profile":"policy.json","catalogue":"lists/catalogue.json"}`, nil},
		{"a catalogue on a module other than the write policy", `{"module":"gate","data":"/var/lib/gate",` +
			`"profile":"gate.json","port":7778,"catalogue":"catalogue.json"}`,
			strict.Errors{{Path: "$.modules[0].catalogue", Problem: instance.NotTaken}}},
		{"a catalogue outside the instance's folder", `{"module":"policy","data":"/var/lib/policy",` +
			`"profile":"policy.json","catalogue":"../catalogue.json"}`,
			strict.Errors{{Path: "$.modules[0].catalogue", Problem: instance.BadCataloguePath}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			_, err := parse(t, []byte(withModules(test.modules)))
			checkRefusals(t, err, test.want)
		})
	}
}

// A deployment's own values are written in its instance file, so a render needs nothing else: each module's data
// folder, apart from every other module's, and the release the relay's software is pinned to.
func TestAModulesDataFolder(t *testing.T) {
	relayIn := func(folder string) string {
		return `{"module":"relay","data":` + quoted(folder) + `,"port":7777}`
	}
	gateIn := func(folder string) string {
		return `{"module":"gate","data":` + quoted(folder) + `,"profile":"gate.json","port":7778}`
	}
	tests := []struct {
		name, modules string
		want          strict.Errors
	}{
		{"each module's own folder", relayIn("/var/lib/relay") + "," + gateIn("/var/lib/gate"), nil},
		{"a folder whose name starts as another's", relayIn("/var/lib/relay") + "," + gateIn("/var/lib/relay-gate"), nil},
		{"no folder", `{"module":"relay","port":7777}`,
			strict.Errors{{Path: "$.modules[0].data", Problem: instance.Missing}}},
		{"a relative folder", relayIn("var/lib/relay"),
			strict.Errors{{Path: "$.modules[0].data", Problem: instance.BadDataFolder}}},
		{"the root", relayIn("/"), strict.Errors{{Path: "$.modules[0].data", Problem: instance.BadDataFolder}}},
		{"a folder that climbs", relayIn("/var/lib/../relay"),
			strict.Errors{{Path: "$.modules[0].data", Problem: instance.BadDataFolder}}},
		{"a trailing slash", relayIn("/var/lib/relay/"),
			strict.Errors{{Path: "$.modules[0].data", Problem: instance.BadDataFolder}}},
		{"two modules in one folder", relayIn("/var/lib/relay") + "," + gateIn("/var/lib/relay"),
			strict.Errors{{Path: "$.modules[1].data", Problem: instance.SharedDataFolder}}},
		{"a folder inside another module's", relayIn("/var/lib/relay") + "," + gateIn("/var/lib/relay/gate"),
			strict.Errors{{Path: "$.modules[1].data", Problem: instance.SharedDataFolder}}},
		{"a folder holding another module's", relayIn("/var/lib/relay/events") + "," + gateIn("/var/lib/relay"),
			strict.Errors{{Path: "$.modules[1].data", Problem: instance.SharedDataFolder}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := parse(t, []byte(withModules(test.modules)))
			checkRefusals(t, err, test.want)
			if err == nil && got.Modules[0].Data != "/var/lib/relay" {
				t.Fatalf("the relay keeps its data in %q", got.Modules[0].Data)
			}
		})
	}
}

func TestTheRelaysSoftwarePin(t *testing.T) {
	const commit = "0123456789abcdef0123456789abcdef01234567"
	relayPinned := func(software string) string {
		return `{"module":"relay","data":"/var/lib/relay","port":7777,"software":` + software + `}`
	}
	tests := []struct {
		name, modules string
		want          strict.Errors
	}{
		{"a release and its commit", relayPinned(`{"version":"2.0.1","commit":"` + commit + `"}`), nil},
		{"no version", relayPinned(`{"commit":"` + commit + `"}`),
			strict.Errors{{Path: "$.modules[0].software.version", Problem: instance.Missing}}},
		{"no commit", relayPinned(`{"version":"2.0.1"}`),
			strict.Errors{{Path: "$.modules[0].software.commit", Problem: instance.Missing}}},
		{"a version with a space", relayPinned(`{"version":"2.0 beta","commit":"` + commit + `"}`),
			strict.Errors{{Path: "$.modules[0].software.version", Problem: instance.BadVersion}}},
		{"an abbreviated commit", relayPinned(`{"version":"2.0.1","commit":"0123abc"}`),
			strict.Errors{{Path: "$.modules[0].software.commit", Problem: instance.BadCommit}}},
		{"a commit in capitals", relayPinned(`{"version":"2.0.1","commit":"` + strings.ToUpper(commit) + `"}`),
			strict.Errors{{Path: "$.modules[0].software.commit", Problem: instance.BadCommit}}},
		{"a pin on a module built with these packages",
			`{"module":"gate","data":"/var/lib/gate","profile":"gate.json","port":7778,` +
				`"software":{"version":"2.0.1","commit":"` + commit + `"}}`,
			strict.Errors{{Path: "$.modules[0].software", Problem: instance.NotTaken}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := parse(t, []byte(withModules(test.modules)))
			checkRefusals(t, err, test.want)
			if err == nil && *got.Modules[0].Software != (instance.Software{Version: "2.0.1", Commit: commit}) {
				t.Fatalf("pinned to %+v", got.Modules[0].Software)
			}
		})
	}
}

// Loopback is where a module that listens takes its port: the host's IPv6 loopback, which nothing but the host
// reaches, where the modules and the instance's tunnel reach it.
func TestAModuleListensOnTheHostsIPv6Loopback(t *testing.T) {
	if got := instance.Loopback(7779); !got.Addr().IsLoopback() || !got.Addr().Is6() || got.String() != "[::1]:7779" {
		t.Errorf("Loopback(7779) = %v, want [::1]:7779", got)
	}
}
