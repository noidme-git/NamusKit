package render_test

import (
	"strings"
	"testing"
	"time"
)

// The sample's prune: its service and the timer that starts it.
const (
	pruneService = "host/etc/systemd/system/sample-prune.service"
	pruneTimer   = "host/etc/systemd/system/sample-prune.timer"
)

func TestPruneOfTheSample(t *testing.T) {
	files := renderSample(t)
	for _, path := range []string{pruneService, pruneTimer} {
		checkGolden(t, files, path)
		if mode := files[path].Mode; mode != 0o644 {
			t.Errorf("%s: mode %v, want 0644", path, mode)
		}
	}
}

// TestEachPruneHasLessThanItsTimersHour: systemd gives a oneshot service no time limit, and its timer starts none
// while it still runs, so a prune that hangs would stop every one after it. Its unit gives each prune's command, as
// systemd counts the limit, less than the shortest time between two runs: an hour, less the most the timer's delay may
// take off it.
func TestEachPruneHasLessThanItsTimersHour(t *testing.T) {
	files := renderSample(t)
	setting := func(path, name string) string {
		t.Helper()
		var values []string
		for line := range strings.Lines(string(files[path].Data)) {
			if value, isNamed := strings.CutPrefix(line, name+"="); isNamed {
				values = append(values, strings.TrimSpace(value))
			}
		}
		if len(values) != 1 {
			t.Fatalf("%s gives %s the values %q, want one", path, name, values)
		}
		return values[0]
	}
	if due := setting(pruneTimer, "OnCalendar"); due != "hourly" {
		t.Fatalf("the timer is due %s, and this test reads its interval as an hour", due)
	}
	delay, err := time.ParseDuration(setting(pruneTimer, "RandomizedDelaySec") + "s")
	if err != nil {
		t.Fatal(err)
	}
	limit, err := time.ParseDuration(strings.TrimSuffix(setting(pruneService, "TimeoutStartSec"), "in"))
	if err != nil {
		t.Fatal(err)
	}
	if most := time.Hour - delay; limit <= 0 || limit >= most {
		t.Errorf("one prune may run %v, want less than the %v between two runs", limit, most)
	}
}

func TestPruneTakesEachOfTheRelaysPrunes(t *testing.T) {
	const (
		service = "host/etc/systemd/system/mini-prune.service"
		timer   = "host/etc/systemd/system/mini-prune.timer"
		strfry  = "ExecStart=/opt/relay/mini/bin/strfry --config=/opt/relay/mini/strfry.conf --verbosity=WARNING delete "
	)
	tests := []struct {
		name    string
		modules string
		want    []string // its ExecStart lines, in order; none for no prune at all
	}{
		{"no prunes", relayOnly, nil},
		{"one prune of two kinds", `{"module":"relay","data":"/var/lib/mini/relay","port":7777,` +
			`"retention":{"events":[{"kinds":[1059,1501],"after":"7d"}]}}`,
			[]string{strfry + `--age=604800 '--filter={"kinds":[1059,1501]}'`}},
		{"a prune for each age, in the render's order: by kinds, each prune's kinds by number",
			`{"module":"relay","data":"/var/lib/mini/relay","port":7777,"retention":{"events":[` +
				`{"kinds":[1059],"after":"7d"},{"kinds":[20001,5],"after":"36h"}]}}`,
			[]string{strfry + `--age=129600 '--filter={"kinds":[5,20001]}'`,
				strfry + `--age=604800 '--filter={"kinds":[1059]}'`}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			folder := miniFolder(test.modules, nil)
			files := rendered(t, parsed(t, folder, "mini.json"), folder)
			unit, hasService := files[service]
			_, hasTimer := files[timer]
			if test.want == nil {
				if hasService || hasTimer {
					t.Errorf("a prune for a relay that prunes nothing; gave %v", paths(files))
				}
				return
			}
			if !hasService || !hasTimer {
				t.Fatalf("no prune service and timer; gave %v", paths(files))
			}
			var got []string
			for _, line := range strings.Split(string(unit.Data), "\n") {
				if strings.HasPrefix(line, "ExecStart=") {
					got = append(got, line)
				}
			}
			if strings.Join(got, "\n") != strings.Join(test.want, "\n") {
				t.Errorf("ExecStart lines\n%s\nwant\n%s", strings.Join(got, "\n"), strings.Join(test.want, "\n"))
			}
		})
	}
}
