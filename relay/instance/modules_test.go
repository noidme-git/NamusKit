package instance_test

import (
	"slices"
	"testing"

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
	got, err := instance.Parse([]byte(withModules(`
 {"module":"relay","port":7777,"nip11":{"name":"A sample relay","contact":"ops@example.org"}},
 {"module":"gate","profile":"profiles/gate.json","port":7778,"route":{"hostname":"relay.example.org","path":"/"}},
 {"module":"policy","profile":"profiles/policy.json"},
 {"module":"push","port":7779,"route":{"hostname":"relay.example.org","path":"/push/v1"},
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
	got, err := instance.Parse([]byte(withModules(`
 {"module":"push","port":7779,"route":{"hostname":"push.example.org","path":"/push/v1"},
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
	const push = `{"module":"push","port":7779,"apps":[{"name":"chat","profile":"apps/chat.json"}]}`
	tests := []struct {
		name, modules string
		want          strict.Errors
	}{
		{"an unknown module", `{"module":"mailer"}`,
			strict.Errors{{Path: "$.modules[0].module", Problem: instance.UnknownModule}}},
		{"no module", `{"profile":"profiles/policy.json"}`,
			strict.Errors{{Path: "$.modules[0].module", Problem: instance.Missing}}},
		{"a module twice", `{"module":"policy","profile":"a.json"},{"module":"policy","profile":"b.json"}`,
			strict.Errors{{Path: "$.modules[1].module", Problem: instance.Repeated}}},
		{"no profile", `{"module":"policy"}`,
			strict.Errors{{Path: "$.modules[0].profile", Problem: instance.Missing}}},
		{"a profile outside the folder", `{"module":"policy","profile":"../policy.json"}`,
			strict.Errors{{Path: "$.modules[0].profile", Problem: instance.BadProfilePath}}},
		{"a profile's path with a space", `{"module":"policy","profile":"profiles/x y.json"}`,
			strict.Errors{{Path: "$.modules[0].profile", Problem: instance.BadProfilePath}}},
		{"a profile from the root", `{"module":"policy","profile":"/etc/policy.json"}`,
			strict.Errors{{Path: "$.modules[0].profile", Problem: instance.BadProfilePath}}},
		{"a profile on a shared module", `{"module":"push","port":7779,"profile":"push.json",
			"apps":[{"name":"chat","profile":"apps/chat.json"}]}`,
			strict.Errors{{Path: "$.modules[0].profile", Problem: instance.NotTaken}}},
		{"a shared module with no apps", `{"module":"blob","port":7780}`,
			strict.Errors{{Path: "$.modules[0].apps", Problem: instance.Missing}}},
		{"apps on a module for one app", `{"module":"gate","profile":"gate.json","port":7778,
			"apps":[{"name":"chat","profile":"apps/chat.json"}]}`,
			strict.Errors{{Path: "$.modules[0].apps", Problem: instance.NotTaken}}},
		{"an app twice", `{"module":"push","port":7779,
			"apps":[{"name":"chat","profile":"apps/a.json"},{"name":"chat","profile":"apps/b.json"}]}`,
			strict.Errors{{Path: "$.modules[0].apps[1].name", Problem: instance.Repeated}}},
		{"an app with no profile", `{"module":"push","port":7779,"apps":[{"name":"chat"}]}`,
			strict.Errors{{Path: "$.modules[0].apps[0].profile", Problem: instance.Missing}}},
		{"an app with no name", `{"module":"push","port":7779,"apps":[{"profile":"apps/chat.json"}]}`,
			strict.Errors{{Path: "$.modules[0].apps[0].name", Problem: instance.Missing}}},
		{"an app's name that climbs", `{"module":"push","port":7779,"apps":[{"name":"..","profile":"apps/chat.json"}]}`,
			strict.Errors{{Path: "$.modules[0].apps[0].name", Problem: instance.BadName}}},
		{"a port on a module that doesn't listen", `{"module":"policy","profile":"policy.json","port":7777}`,
			strict.Errors{{Path: "$.modules[0].port", Problem: instance.NotTaken}}},
		{"no port on a module that listens", `{"module":"relay"}`,
			strict.Errors{{Path: "$.modules[0].port", Problem: instance.Missing}}},
		{"a port out of range", `{"module":"relay","port":70000}`,
			strict.Errors{{Path: "$.modules[0].port", Problem: instance.BadPort}}},
		{"a port twice", `{"module":"relay","port":7777},` + `{"module":"gate","profile":"gate.json","port":7777}`,
			strict.Errors{{Path: "$.modules[1].port", Problem: instance.Repeated}}},
		{"a route to a hostname not listed", `{"module":"relay","port":7777,
			"route":{"hostname":"other.example.org","path":"/"}}`,
			strict.Errors{{Path: "$.modules[0].route.hostname", Problem: instance.UnknownHostname}}},
		{"a route with no path", `{"module":"relay","port":7777,"route":{"hostname":"relay.example.org"}}`,
			strict.Errors{{Path: "$.modules[0].route.path", Problem: instance.Missing}}},
		{"a route's relative path", `{"module":"relay","port":7777,
			"route":{"hostname":"relay.example.org","path":"search"}}`,
			strict.Errors{{Path: "$.modules[0].route.path", Problem: instance.BadRoutePath}}},
		{"a route's path that climbs", `{"module":"relay","port":7777,
			"route":{"hostname":"relay.example.org","path":"/a/../b"}}`,
			strict.Errors{{Path: "$.modules[0].route.path", Problem: instance.BadRoutePath}}},
		{"a route's path with a query", `{"module":"relay","port":7777,
			"route":{"hostname":"relay.example.org","path":"/a?b"}}`,
			strict.Errors{{Path: "$.modules[0].route.path", Problem: instance.BadRoutePath}}},
		{"a route twice", `{"module":"relay","port":7777,"route":{"hostname":"relay.example.org","path":"/"}},
			{"module":"gate","profile":"gate.json","port":7778,"route":{"hostname":"relay.example.org","path":"/"}}`,
			strict.Errors{{Path: "$.modules[1].route", Problem: instance.Repeated}}},
		{"a route on a module that doesn't listen", `{"module":"policy","profile":"policy.json",
			"route":{"hostname":"relay.example.org","path":"/"}}`,
			strict.Errors{{Path: "$.modules[0].route", Problem: instance.NotTaken}}},
		{"NIP-11 on the search relay", `{"module":"search","profile":"search.json","port":7781,"nip11":{"name":"Search"}}`, nil},
		{"NIP-11 on a module that isn't a relay", `{"module":"gate","profile":"gate.json","port":7778,"nip11":{"name":"Gate"}}`,
			strict.Errors{{Path: "$.modules[0].nip11", Problem: instance.NotTaken}}},
		{"a shared module beside an app's", push + `,{"module":"policy","profile":"policy.json"}`, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			_, err := instance.Parse([]byte(withModules(test.modules)))
			checkRefusals(t, err, test.want)
		})
	}
}
