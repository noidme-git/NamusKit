package render_test

import (
	"errors"
	"maps"
	"slices"
	"strings"
	"testing"
	"testing/fstest"

	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/policy/content"
	"github.com/noidme-git/NamusKit/relay/render"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// opening is a folder one of an instance's services opens on its host, and whether it writes there.
type opening struct {
	folder string
	writes bool
}

// secretsFolder is the folder an instance's secrets are kept in, as the sample instance names them: root's, as each
// secret in it is the user's whose service reads it.
const secretsFolder = "/etc/relay/secrets"

// openings are the folders each service opens on the host of an instance called name that runs every module and keeps
// each one's data in the folder data gives for it. They're written out here from the services' commands (relay/cmd) and
// from strfry, not from the render, so the render's own table is held to them:
//
//   - strfry writes the relay's database, as the relay's service and as its prune's; and it opens the database to write
//     whichever of its commands it runs, and marks each reader in the database's lock file, so a service that runs its
//     scan writes there too;
//   - relay-policy, the plugin strfry runs, keeps its state, reads the ban list, and puts the drafts of the tickets its
//     rules open in the spool;
//   - search-relay keeps its index, reads the ban list, makes its control socket in its runtime folder, and reads the
//     events the relay stores through strfry's scan, which -scan names;
//   - blob-server keeps its blobs, reads the ban list, puts the drafts of the tickets its screen opens in the spool,
//     makes each app's control socket in its runtime folder, and reads the events that name its blobs, and the keys
//     that may upload, through strfry's scan, which its configuration names as its relay's;
//   - mod-worker keeps its cases and their evidence, appends to the ban list, with a lock beside it, removes each
//     draft from the spool as it takes it, has strfry delete events from the relay's database and import them back, by
//     the command its configuration names as the store's, and makes its staff's socket in its runtime folder; it's the
//     moderation that the search relay's and the blob server's control sockets take orders from, which it gives
//     without writing in their folders; and it reads its keys, each a secret its profile names;
//   - the gate and the push relay keep their own state, and open nothing another service keeps; and the push relay
//     reads the key it signs with, a secret each of its apps' profiles names (package push).
func openings(name string, data map[string]string) map[string][]opening {
	database, bans, drafts := data["relay"]+"/db", data["relay"]+"/bans", data["relay"]+"/drafts"
	sockets := func(module string) string { return "/run/" + name + "-" + module }
	return map[string][]opening{
		"relay":  {{database, true}, {data["policy"], true}, {bans, false}, {drafts, true}},
		"prune":  {{database, true}},
		"search": {{data["search"], true}, {bans, false}, {database, true}, {sockets("search"), true}},
		"blob":   {{data["blob"], true}, {bans, false}, {drafts, true}, {database, true}, {sockets("blob"), true}},
		"moderation": {{data["moderation"], true}, {bans, true}, {drafts, true}, {database, true},
			{sockets("moderation"), true}, {sockets("search"), false}, {sockets("blob"), false}, {secretsFolder, false}},
		"gate": {{data["gate"], true}},
		"push": {{data["push"], true}, {secretsFolder, false}},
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
// a path the render made up, rather than read from the instance, shows, and whose write policy is the public-listings
// template, which flags what a moderator is to look at.
func fullInstances(t *testing.T) []fullInstance {
	t.Helper()
	sample := map[string]string{}
	for _, module := range []string{"relay", "policy", "gate", "search", "blob", "push", "moderation"} {
		sample[module] = "/var/lib/sample/" + module
	}
	everything := miniFolder(`{"module":"relay","data":"/srv/events","port":7777,`+
		`"retention":{"events":[{"kinds":[1059],"after":"7d"}]}},`+
		`{"module":"policy","data":"/srv/rules","profile":"policy.json","catalogue":"lists/catalogue.json"},`+
		`{"module":"gate","data":"/srv/door","port":7778,"profile":"gate.json"},`+
		`{"module":"search","data":"/srv/index","port":7779,"profile":"search.json","clientAddressHeader":"x-client"},`+
		`{"module":"blob","data":"/srv/photos","port":7780,"apps":[{"name":"chat","profile":"blob.json"}]},`+
		`{"module":"push","data":"/srv/rings","port":7781,"apps":[{"name":"chat","profile":"push.json"}]},`+
		`{"module":"moderation","data":"/srv/cases","profile":"moderation.json",`+
		`"retention":{"cases":"30d","evidence":"180d"}}`, publicListings(t))
	everything["gate.json"] = &fstest.MapFile{Data: readFile(t, "testdata/sample/gate.json")}
	return []fullInstance{
		{"sample", sampleFolder(t), sample},
		{"mini", everything, map[string]string{"relay": "/srv/events", "policy": "/srv/rules", "gate": "/srv/door",
			"search": "/srv/index", "blob": "/srv/photos", "push": "/srv/rings", "moderation": "/srv/cases"}},
	}
}

// publicListings are the public-listings template, as policy.json, with the list files it names beside it, and a
// catalogue its rules check listings against, as lists/catalogue.json.
func publicListings(t *testing.T) map[string]string {
	t.Helper()
	files := map[string]string{"policy.json": string(readFile(t, "../templates/policy/public-listings.json")),
		"lists/catalogue.json": `{"v":1,"version":1,"namespace":"shop","attributes":[],"categories":[{"id":"tools"},` +
			`{"id":"saws","parent":"tools","price":"required"},{"id":"found","price":"none"}]}`}
	for _, name := range []string{"lists/moderators", "lists/operators", "lists/screen.json"} {
		files[name] = string(readFile(t, "../templates/policy/"+name))
	}
	return files
}

// sandbox is what a unit gives its service: the user it runs as, the folders it may write, those it can't see, and
// each other setting's values, in the unit's order.
type sandbox struct {
	user           string
	writes, hidden []string
	settings       map[string][]string
}

// sandboxOf reads what the unit of service, of the instance called name, gives it.
func sandboxOf(t *testing.T, files map[string]render.File, name, service string) sandbox {
	t.Helper()
	path := "host/etc/systemd/system/" + name + "-" + service + ".service"
	unit, isGiven := files[path]
	if !isGiven {
		t.Fatalf("no %s; gave %v", path, paths(files))
	}
	got := sandbox{settings: map[string][]string{}}
	for line := range strings.Lines(string(unit.Data)) {
		setting, value, isSetting := strings.Cut(strings.TrimSpace(line), "=")
		switch {
		case !isSetting || strings.HasPrefix(line, "#"):
		case setting == "User":
			got.user = value
		case setting == "ReadWritePaths":
			got.writes = append(got.writes, strings.Fields(value)...)
		case setting == "InaccessiblePaths":
			got.hidden = append(got.hidden, strings.Fields(value)...)
		default:
			got.settings[setting] = append(got.settings[setting], value)
		}
	}
	return got
}

// foldersOf lists the folders of openings.
func foldersOf(openings []opening) []string {
	var folders []string
	for _, each := range openings {
		folders = append(folders, each.folder)
	}
	return folders
}

// isWithin reports whether path is one of folders, or in one.
func isWithin(folders []string, path string) bool {
	return slices.ContainsFunc(folders, func(folder string) bool {
		return path == folder || strings.HasPrefix(path, folder+"/")
	})
}

// ownersOf are the folders and files the tmpfiles.d file of the instance called name makes, each with the user it
// gives it to; it fails the test for one that isn't its owner's alone, but for the secrets' folder, which a service
// passes through to its own.
func ownersOf(t *testing.T, files map[string]render.File, name string) map[string]string {
	t.Helper()
	owners := map[string]string{}
	for line := range strings.Lines(string(files["host/etc/tmpfiles.d/"+name+".conf"].Data)) {
		if strings.HasPrefix(line, "#") {
			continue
		}
		words := strings.Fields(line)
		if len(words) != 6 {
			t.Errorf("tmpfiles.d has the line %q; want six words", line)
			continue
		}
		mode := map[string]string{"d": "0700", "f": "0600"}[words[0]]
		if words[1] == secretsFolder {
			mode = "0711"
		}
		if words[2] != mode || words[3] != words[4] {
			t.Errorf("tmpfiles.d has the line %q; want its mode %q and its group its user's", line, mode)
		}
		owners[words[1]] = words[3]
	}
	return owners
}

// TestWhoeverOpensAFolderOwnsItAndWritesItWhenItsCommandDoes: a folder is its owner's alone, so whichever services
// open one run as the user tmpfiles.d gives it to, but for the secrets', which is root's, as each secret in it is its
// own reader's; and a service's unit lets it write a folder exactly when its command writes there, so a service that
// only reads the ban list can't change it.
func TestWhoeverOpensAFolderOwnsItAndWritesItWhenItsCommandDoes(t *testing.T) {
	for _, full := range fullInstances(t) {
		t.Run(full.name, func(t *testing.T) {
			files := rendered(t, parsed(t, full.folder, full.name+".json"), full.folder)
			owners := ownersOf(t, files, full.name)
			for service, opens := range openings(full.name, full.data) {
				unit := sandboxOf(t, files, full.name, service)
				for _, each := range opens {
					want := unit.user
					if each.folder == secretsFolder {
						want = "root"
					}
					if owner := owners[each.folder]; owner != want {
						t.Errorf("the %s, which runs as %s, opens %s, which is %q's, want %s's", service, unit.user,
							each.folder, owner, want)
					}
					if mayWrite := isWithin(unit.writes, each.folder); mayWrite != each.writes {
						t.Errorf("the %s's unit lets it write %s: %t, want %t", service, each.folder, mayWrite, each.writes)
					}
				}
			}
		})
	}
}

// TestNoServiceSeesAFolderItDoesntOpen: the services that share a user could each open whatever another keeps, so a
// service's unit hides from it every folder another opens or the render makes, but those it opens and those that hold
// one: from the relay's, which reads what strangers send, the moderation worker's cases, evidence and keys and every
// control socket. No unit takes such a folder's absence for granted, with systemd's "-", as one that started without
// its folder would hide nothing.
func TestNoServiceSeesAFolderItDoesntOpen(t *testing.T) {
	for _, full := range fullInstances(t) {
		t.Run(full.name, func(t *testing.T) {
			files := rendered(t, parsed(t, full.folder, full.name+".json"), full.folder)
			kept := slices.Collect(maps.Keys(ownersOf(t, files, full.name)))
			for _, opens := range openings(full.name, full.data) {
				kept = append(kept, foldersOf(opens)...)
			}
			for service, opens := range openings(full.name, full.data) {
				opened, unit := foldersOf(opens), sandboxOf(t, files, full.name, service)
				for _, path := range slices.Compact(slices.Sorted(slices.Values(kept))) {
					isSeen := isWithin(opened, path) ||
						slices.ContainsFunc(opened, func(folder string) bool { return isWithin([]string{path}, folder) })
					if isHidden := isWithin(unit.hidden, path); isHidden == isSeen {
						t.Errorf("the %s's unit hides %s: %t, want %t", service, path, isHidden, !isSeen)
					}
				}
			}
		})
	}
}

// TestTheSecretsFolderHoldsEverySecretAndNothingElse: the units hide the secrets' folder from the services that read
// none, so the render refuses, by its path in the instance file, a secret kept elsewhere, which none of them would
// hide; a data folder in it or that holds it, which a service would see it by; and an instance whose own folder, with
// the profiles its services read, it would be.
func TestTheSecretsFolderHoldsEverySecretAndNothingElse(t *testing.T) {
	tests := []struct {
		name   string
		change func(in *instance.Instance)
		names  string
	}{
		{"a secret kept elsewhere", func(in *instance.Instance) {
			in.Secrets = map[string]instance.SecretPath{"audit": secretsFolder + "/audit.key", "worker": "/srv/worker.key"}
		}, "$.secrets.worker"},
		{"a data folder in the secrets' folder", func(in *instance.Instance) {
			in.Modules[0].Data = secretsFolder + "/relay"
		}, "$.modules[0].data"},
		{"a data folder that holds it", func(in *instance.Instance) { in.Modules[0].Data = "/etc/relay" },
			"$.modules[0].data"},
		{"an instance whose own folder it is", func(in *instance.Instance) { in.Name = "secrets" }, "$.name"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			folder := miniFolder(relayOnly, nil)
			in := parsed(t, folder, "mini.json")
			test.change(&in)
			files, err := render.Render(in, folder)
			if !errors.Is(err, render.ErrSecretsFolder) || !strings.HasSuffix(err.Error(), ": "+test.names) {
				t.Errorf("Render gave %d files and %v; want %v at %s", len(files), err, render.ErrSecretsFolder, test.names)
			}
		})
	}
}

// commands are the services that run one of these packages' commands, Go programs, rather than strfry.
func commands() []string {
	return []string{"search", "blob", "moderation", "gate", "push"}
}

// TestNoServiceReadsAnothersMemory: systemd gives each service a user namespace of its own, in which it may trace and
// read no process of another's, even one that runs as the same user; and the calls that would do it are refused, with
// an error, on top of a command's own list of the calls it may make, which has to come first, as systemd takes a
// filter's first list for its sense.
func TestNoServiceReadsAnothersMemory(t *testing.T) {
	const refused = "~@debug process_vm_readv process_vm_writev"
	for _, full := range fullInstances(t) {
		t.Run(full.name, func(t *testing.T) {
			files := rendered(t, parsed(t, full.folder, full.name+".json"), full.folder)
			for service := range openings(full.name, full.data) {
				settings := sandboxOf(t, files, full.name, service).settings
				if got := settings["PrivateUsers"]; !slices.Equal(got, []string{"yes"}) {
					t.Errorf("the %s's unit has PrivateUsers=%q, want yes", service, got)
				}
				filters := []string{refused}
				if slices.Contains(commands(), service) {
					filters = []string{"@system-service", refused}
				}
				if got := settings["SystemCallFilter"]; !slices.Equal(got, filters) {
					t.Errorf("the %s's unit filters calls by %q, want %q", service, got, filters)
				}
				if got := settings["SystemCallErrorNumber"]; !slices.Equal(got, []string{"EPERM"}) {
					t.Errorf("the %s's unit answers a refused call with %q, want EPERM", service, got)
				}
			}
		})
	}
}

// TestAServiceKeepsTheHostsProcessIDsWhereWritersAreToldApartByThem: the relay's database and the spool of drafts tell
// the processes that write there apart by their IDs, LMDB by the byte of its lock file each one locks and the spool by
// its temporary files' names, so two that counted processes apart could take each other's. A service that writes in
// either keeps the host's process IDs, and any other has its own, and so can't signal another service.
func TestAServiceKeepsTheHostsProcessIDsWhereWritersAreToldApartByThem(t *testing.T) {
	for _, full := range fullInstances(t) {
		t.Run(full.name, func(t *testing.T) {
			files := rendered(t, parsed(t, full.folder, full.name+".json"), full.folder)
			relay := full.data["relay"]
			for service, opens := range openings(full.name, full.data) {
				var want []string
				if !slices.Contains(opens, opening{relay + "/db", true}) &&
					!slices.Contains(opens, opening{relay + "/drafts", true}) {
					want = []string{"yes"}
				}
				if got := sandboxOf(t, files, full.name, service).settings["PrivatePIDs"]; !slices.Equal(got, want) {
					t.Errorf("the %s's unit has PrivatePIDs=%q, want %q", service, got, want)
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

// TestTheSampleBacksUpWhatItsRenderMakes: the state files the sample instance's backup copies are those a render of
// it gives its services: each file tmpfiles.d makes, which is the relay's ban list, and the case journal, in the folder
// tmpfiles.d makes for the moderation worker's own state (cmd/mod-worker holds the sample to its place there).
func TestTheSampleBacksUpWhatItsRenderMakes(t *testing.T) {
	folder := sampleFolder(t)
	in := parsed(t, folder, "sample.json")
	var want []string
	for line := range strings.Lines(string(rendered(t, in, folder)["host/etc/tmpfiles.d/sample.conf"].Data)) {
		words := strings.Fields(line)
		if words[0] == "f" {
			want = append(want, words[1])
		}
		if words[0] == "d" && strings.HasSuffix(words[1], "/moderation") {
			want = append(want, words[1]+"/cases/cases.journal")
		}
	}
	slices.Sort(want)
	if got := slices.Sorted(slices.Values(in.Backup.Files)); !slices.Equal(got, want) {
		t.Errorf("the sample's backup copies %q, want what a render of it makes, %q", got, want)
	}
}

// moderationOn is a moderation module whose profile is moderation.json.
const moderationOn = `,{"module":"moderation","data":"/var/lib/mini/moderation","profile":"moderation.json",` +
	`"retention":{"cases":"30d","evidence":"180d"}}`

// TestAFlagNeedsTheModerationWorker: a write policy's flags put drafts of tickets in the spool the moderation worker
// takes them from, so the public-listings template, whose content rule flags links, renders for an instance that runs
// the worker, whose spool the plugin is given and tmpfiles.d makes; with no worker to take the drafts, it's refused at
// the flag, and an instance that flags nothing has no spool.
func TestAFlagNeedsTheModerationWorker(t *testing.T) {
	const spool = "/var/lib/mini/relay/drafts"
	names := func(files map[string]render.File) (plugin, tmpfiles bool) {
		return strings.Contains(string(files["host/opt/relay/mini/policy-plugin"].Data), " --drafts '"+spool+"'"),
			ownersOf(t, files, "mini")[spool] == "mini-services"
	}

	folder := miniFolder(relayWithCataloguedPolicy+moderationOn, publicListings(t))
	if plugin, tmpfiles := names(rendered(t, parsed(t, folder, "mini.json"), folder)); !plugin || !tmpfiles {
		t.Errorf("with the worker, the plugin is given the spool: %t, and tmpfiles.d makes it: %t; want both", plugin,
			tmpfiles)
	}

	folder = miniFolder(relayWithCataloguedPolicy, publicListings(t))
	files, err := render.Render(parsed(t, folder, "mini.json"), folder)
	refusals, _ := errors.AsType[strict.Errors](err)
	if want := (strict.Error{Path: "$.rules[12].options.on[1].action", Problem: content.NoDrafts}); !slices.Contains(
		refusals, want) {
		t.Errorf("with no worker, Render gave %d files and %v; want the refusal %v", len(files), err, want)
	}

	folder = miniFolder(relayWithPolicy, map[string]string{"policy.json": policyOf(acceptOneAndSeven)})
	if plugin, tmpfiles := names(rendered(t, parsed(t, folder, "mini.json"), folder)); plugin || tmpfiles {
		t.Errorf("with no worker and no flag, the plugin is given a spool: %t, and tmpfiles.d makes it: %t; want neither",
			plugin, tmpfiles)
	}
}
