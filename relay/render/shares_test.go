package render_test

import (
	"slices"
	"strings"
	"testing"
	"testing/fstest"

	"github.com/noidme-git/NamusKit/relay/render"
)

// opening is a folder one of an instance's services opens on its host, and whether it writes there.
type opening struct {
	folder string
	writes bool
}

// openings are the folders each service opens on the host of an instance that runs every module and keeps each
// one's data in the folder data gives for it. They're written out here from the services' commands (relay/cmd) and
// from strfry, not from the render, so the render's own table is held to them:
//
//   - strfry writes the relay's database, as the relay's service and as its prune's;
//   - relay-policy, the plugin strfry runs, keeps its state, and reads the ban list;
//   - search-relay keeps its index, and reads the ban list;
//   - blob-server keeps its blobs, and reads the ban list;
//   - mod-worker keeps its cases and their evidence, appends to the ban list, with a lock beside it, and has strfry
//     delete from the relay's database, by the command its configuration names as the store's;
//   - the gate and the push relay keep their own state, and open nothing another service keeps.
func openings(data map[string]string) map[string][]opening {
	database, bans := data["relay"]+"/db", data["relay"]+"/bans"
	return map[string][]opening{
		"relay":      {{database, true}, {data["policy"], true}, {bans, false}},
		"prune":      {{database, true}},
		"search":     {{data["search"], true}, {bans, false}},
		"blob":       {{data["blob"], true}, {bans, false}},
		"moderation": {{data["moderation"], true}, {bans, true}, {database, true}},
		"gate":       {{data["gate"], true}},
		"push":       {{data["push"], true}},
	}
}

// fullInstance is an instance that runs every module, with its folder as its operator keeps it and where it keeps
// each module's data.
type fullInstance struct {
	name   string
	folder fstest.MapFS
	data   map[string]string
}

// fullInstances are the kit's sample, which runs every module, and another whose data folders share no beginning, so
// a path the render made up, rather than read from the instance, shows.
func fullInstances(t *testing.T) []fullInstance {
	t.Helper()
	sample := map[string]string{}
	for _, module := range []string{"relay", "policy", "gate", "search", "blob", "push", "moderation"} {
		sample[module] = "/var/lib/sample/" + module
	}
	everything := miniFolder(`{"module":"relay","data":"/srv/events","port":7777,`+
		`"retention":{"events":[{"kinds":[1059],"after":"7d"}]}},`+
		`{"module":"policy","data":"/srv/rules","profile":"policy.json"},`+
		`{"module":"gate","data":"/srv/door","port":7778,"profile":"gate.json"},`+
		`{"module":"search","data":"/srv/index","port":7779,"profile":"search.json","clientAddressHeader":"x-client"},`+
		`{"module":"blob","data":"/srv/photos","port":7780,"apps":[{"name":"chat","profile":"blob.json"}]},`+
		`{"module":"push","data":"/srv/rings","port":7781,"apps":[{"name":"chat","profile":"push.json"}]},`+
		`{"module":"moderation","data":"/srv/cases","profile":"moderation.json",`+
		`"retention":{"cases":"30d","evidence":"180d"}}`,
		map[string]string{"policy.json": policyOf(acceptOneAndSeven),
			"gate.json": string(readFile(t, "testdata/sample/gate.json"))})
	return []fullInstance{
		{"sample", sampleFolder(t), sample},
		{"mini", everything, map[string]string{"relay": "/srv/events", "policy": "/srv/rules", "gate": "/srv/door",
			"search": "/srv/index", "blob": "/srv/photos", "push": "/srv/rings", "moderation": "/srv/cases"}},
	}
}

// sandbox is what a unit gives its service: the user it runs as, and the folders it may write.
type sandbox struct {
	user   string
	writes []string
}

// sandboxOf reads what the unit of service, of the instance called name, gives it.
func sandboxOf(t *testing.T, files map[string]render.File, name, service string) sandbox {
	t.Helper()
	path := "host/etc/systemd/system/" + name + "-" + service + ".service"
	unit, isGiven := files[path]
	if !isGiven {
		t.Fatalf("no %s; gave %v", path, paths(files))
	}
	var got sandbox
	for line := range strings.Lines(string(unit.Data)) {
		setting, value, _ := strings.Cut(strings.TrimSpace(line), "=")
		switch setting {
		case "User":
			got.user = value
		case "ReadWritePaths":
			got.writes = append(got.writes, strings.Fields(value)...)
		}
	}
	return got
}

// isWithin reports whether path is one of folders, or in one.
func isWithin(folders []string, path string) bool {
	return slices.ContainsFunc(folders, func(folder string) bool {
		return path == folder || strings.HasPrefix(path, folder+"/")
	})
}

// ownersOf are the folders and files the tmpfiles.d file of the instance called name makes, each with the user it
// gives it to; it fails the test for one that its owner's alone doesn't hold.
func ownersOf(t *testing.T, files map[string]render.File, name string) map[string]string {
	t.Helper()
	owners := map[string]string{}
	for line := range strings.Lines(string(files["host/etc/tmpfiles.d/"+name+".conf"].Data)) {
		if strings.HasPrefix(line, "#") {
			continue
		}
		words := strings.Fields(line)
		if len(words) != 6 || words[3] != words[4] || words[0] == "d" && words[2] != "0700" ||
			words[0] == "f" && words[2] != "0600" {
			t.Errorf("tmpfiles.d has the line %q; want a folder at 0700 or a file at 0600, its owner's alone", line)
			continue
		}
		owners[words[1]] = words[3]
	}
	return owners
}

// TestWhoeverOpensAFolderOwnsItAndWritesItWhenItsCommandDoes: a folder is its owner's alone, so whichever services
// open one run as the user tmpfiles.d gives it to; and a service's unit lets it write a folder exactly when its
// command writes there, so a service that only reads the ban list can't change it.
func TestWhoeverOpensAFolderOwnsItAndWritesItWhenItsCommandDoes(t *testing.T) {
	for _, full := range fullInstances(t) {
		t.Run(full.name, func(t *testing.T) {
			files := rendered(t, parsed(t, full.folder, full.name+".json"), full.folder)
			owners := ownersOf(t, files, full.name)
			for service, opens := range openings(full.data) {
				unit := sandboxOf(t, files, full.name, service)
				for _, each := range opens {
					if owner := owners[each.folder]; owner != unit.user {
						t.Errorf("the %s runs as %s, and opens %s, which is %q's", service, unit.user, each.folder, owner)
					}
					if mayWrite := isWithin(unit.writes, each.folder); mayWrite != each.writes {
						t.Errorf("the %s's unit lets it write %s: %t, want %t", service, each.folder, mayWrite, each.writes)
					}
				}
			}
		})
	}
}

// TestTheServicesThatShareRunAsOneUser: the services that share the relay's files run as one user, the services'
// user, whichever of them the instance runs, so none's user changes when another is turned on; and a service that
// shares none, the gate and the push relay, runs as a user of its own. sysusers.d makes each user once.
func TestTheServicesThatShareRunAsOneUser(t *testing.T) {
	const blob = `{"module":"blob","data":"/var/lib/mini/blob","port":7780,"apps":[{"name":"chat","profile":"blob.json"}]}`
	const push = `{"module":"push","data":"/var/lib/mini/push","port":7781,"apps":[{"name":"chat","profile":"push.json"}]}`
	tests := []struct {
		name, modules string
		want          []string
	}{
		{"the relay alone", relayOnly, []string{"mini-services"}},
		{"the blob server alone", blob, []string{"mini-services"}},
		{"the push relay alone", push, []string{"mini-push"}},
		{"the relay, its policy, the gate and the blob server", relayWithPolicy + gateOn + "," + blob,
			[]string{"mini-gate", "mini-services"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			folder := miniFolder(test.modules, map[string]string{"policy.json": policyOf(acceptOneAndSeven),
				"gate.json": string(readFile(t, "testdata/sample/gate.json"))})
			files := rendered(t, parsed(t, folder, "mini.json"), folder)
			var got []string
			for line := range strings.Lines(string(files["host/etc/sysusers.d/mini.conf"].Data)) {
				if !strings.HasPrefix(line, "#") {
					got = append(got, strings.TrimSuffix(strings.TrimPrefix(line, "u "), " -\n"))
				}
			}
			if slices.Sort(got); !slices.Equal(got, test.want) {
				t.Errorf("sysusers.d makes %q, want %q", got, test.want)
			}
		})
	}
}
