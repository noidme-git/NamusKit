package render_test

import (
	"strings"
	"testing"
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
