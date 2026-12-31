package render_test

import (
	"errors"
	"slices"
	"strconv"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/render"
)

// The sample's units and the files that make its services' users and data folders.
const (
	sysusers = "host/etc/sysusers.d/sample.conf"
	tmpfiles = "host/etc/tmpfiles.d/sample.conf"
)

// sampleUnits are the units the sample runs: one for each module it runs, but the write policy, which strfry runs.
func sampleUnits() []string {
	var units []string
	for _, module := range []string{"relay", "gate", "search", "blob", "push", "moderation"} {
		units = append(units, "host/etc/systemd/system/sample-"+module+".service")
	}
	return units
}

func TestUnitsOfTheSample(t *testing.T) {
	files := renderSample(t)
	for _, path := range append(sampleUnits(), sysusers, tmpfiles) {
		checkGolden(t, files, path)
		if mode := files[path].Mode; mode != 0o644 {
			t.Errorf("%s: mode %v, want 0644", path, mode)
		}
	}
	if got, want := unitsOf(files), sorted(sampleUnits()); !slices.Equal(got, want) {
		t.Errorf("units %v, want %v", got, want)
	}
}

// unitsOf lists the modules' services files has, sorted: every service but the prune's.
func unitsOf(files map[string]render.File) []string {
	var units []string
	for _, path := range paths(files) {
		if strings.HasPrefix(path, "host/etc/systemd/system/") && strings.HasSuffix(path, ".service") &&
			!strings.HasSuffix(path, "-prune.service") {
			units = append(units, path)
		}
	}
	return units
}

// sorted is list, sorted.
func sorted(list []string) []string {
	return slices.Sorted(slices.Values(list))
}

func TestAModuleNotRunHasNoUnit(t *testing.T) {
	const unit = "host/etc/systemd/system/mini-"
	tests := []struct {
		name    string
		modules string
		want    []string
	}{
		{"the relay alone", relayOnly, []string{unit + "relay.service"}},
		{"the relay and its policy, which strfry runs", relayWithPolicy, []string{unit + "relay.service"}},
		{"the relay and the gate", relayOnly + gateOn, []string{unit + "relay.service", unit + "gate.service"}},
		{"the blob server alone", `{"module":"blob","data":"/var/lib/mini/blob","port":7780,` +
			`"apps":[{"name":"chat","profile":"blob.json"}]}`, []string{unit + "blob.service"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			folder := miniFolder(test.modules, map[string]string{"policy.json": policyOf(acceptOneAndSeven),
				"gate.json": string(readFile(t, "testdata/sample/gate.json"))})
			files := rendered(t, parsed(t, folder, "mini.json"), folder)
			if got := unitsOf(files); !slices.Equal(got, sorted(test.want)) {
				t.Errorf("units %v, want %v", got, test.want)
			}
		})
	}
}

func TestUnitsTakeTheModulesResources(t *testing.T) {
	const relayUnit, gateUnit = "host/etc/systemd/system/mini-relay.service", "host/etc/systemd/system/mini-gate.service"
	tests := []struct {
		name     string
		modules  string
		unit     string
		want     []string
		wantNone []string // the beginnings of lines it has none of
	}{
		{"every limit", `{"module":"relay","data":"/var/lib/mini/relay","port":7777,` +
			`"resources":{"memory":536870912,"cpu":50,"tasks":64,"openFiles":4096}}`, relayUnit,
			[]string{"MemoryMax=536870912", "CPUQuota=50%", "TasksMax=64", "LimitNOFILE=4096", "MemorySwapMax=0"},
			[]string{"Environment=GOMEMLIMIT="}},
		{"none: the host's own, but open files", relayOnly, relayUnit, []string{"LimitNOFILE=65536"},
			[]string{"MemoryMax=", "CPUQuota=", "TasksMax="}},
		{"a command's memory: its Go runtime keeps under three quarters of it", relayOnly +
			`,{"module":"gate","data":"/var/lib/mini/gate","port":7778,"profile":"gate.json",` +
			`"resources":{"memory":402653184,"cpu":150}}`, gateUnit,
			[]string{"MemoryMax=402653184", "Environment=GOMEMLIMIT=301989888", "CPUQuota=150%"}, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			folder := miniFolder(test.modules, map[string]string{"gate.json": string(readFile(t, "testdata/sample/gate.json"))})
			files := rendered(t, parsed(t, folder, "mini.json"), folder)
			unit := string(files[test.unit].Data)
			for _, line := range test.want {
				if !hasLine(unit, line) {
					t.Errorf("%s has no line %q:\n%s", test.unit, line, unit)
				}
			}
			for _, start := range test.wantNone {
				if strings.Contains(unit, "\n"+start) {
					t.Errorf("%s has a line %q…:\n%s", test.unit, start, unit)
				}
			}
		})
	}
}

func TestTheRelaysServiceWritesThePolicysState(t *testing.T) {
	tests := []struct {
		name, modules, want string
	}{
		{"with a policy", relayWithPolicy, "ReadWritePaths=/var/lib/mini/policy /var/lib/mini/relay/db"},
		{"with none", relayOnly, "ReadWritePaths=/var/lib/mini/relay/db"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			folder := miniFolder(test.modules, map[string]string{"policy.json": policyOf(acceptOneAndSeven)})
			files := rendered(t, parsed(t, folder, "mini.json"), folder)
			unit := string(files["host/etc/systemd/system/mini-relay.service"].Data)
			if !hasLine(unit, test.want) {
				t.Errorf("the relay's unit has no line %q:\n%s", test.want, unit)
			}
		})
	}
}

func TestRenderRefusesANameThatNamesNoUser(t *testing.T) {
	for _, name := range []string{"Mini", "9lives", "my.relay", "abcdefghijklmnopqrstu"} {
		t.Run(name, func(t *testing.T) {
			folder := miniFolder(relayOnly, nil)
			in := parsed(t, folder, "mini.json")
			in.Name = name
			if _, err := render.Render(in, folder); !errors.Is(err, render.ErrNameNotAUser) {
				t.Errorf("Render: %v, want %v", err, render.ErrNameNotAUser)
			}
		})
	}
	for _, name := range []string{"mini", "relay_2-x", "abcdefghijklmnopqrst"} {
		t.Run(name, func(t *testing.T) {
			folder := miniFolder(relayOnly, nil)
			in := parsed(t, folder, "mini.json")
			in.Name = name
			if _, err := render.Render(in, folder); err != nil {
				t.Errorf("Render: %v", err)
			}
		})
	}
}

// TestASearchUnitGivesItsHeaderAsOneWordSystemdReadsAsWritten: a header's name may hold marks systemd reads in a
// command line, "%" as a specifier and "$" as a variable, and "'" as a quote, so the search relay's unit writes it in
// double quotes, with "%" and "$" written twice, and systemd gives the command the name as the instance writes it.
func TestASearchUnitGivesItsHeaderAsOneWordSystemdReadsAsWritten(t *testing.T) {
	tests := []struct{ header, word string }{
		{"x-client-address", " -client-address-header x-client-address\n"},
		{"x-%h'$a", ` -client-address-header "x-%%h'$$a"` + "\n"},
	}
	for _, test := range tests {
		folder := miniFolder(relayOnly+`,{"module":"search","data":"/var/lib/mini/search","port":7779,`+
			`"profile":"search.json","clientAddressHeader":`+strconv.Quote(test.header)+`}`, nil)
		files := rendered(t, parsed(t, folder, "mini.json"), folder)
		unit := string(files["host/etc/systemd/system/mini-search.service"].Data)
		if !strings.Contains(unit, test.word) {
			t.Errorf("the unit of a search relay whose header is %q holds no %q:\n%s", test.header, test.word, unit)
		}
	}
}
