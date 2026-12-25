package render_test

import (
	"encoding/json"
	"errors"
	"testing"

	"github.com/noidme-git/NamusKit/relay/render"
)

// TestEachModuleKeepsItsDataInTheFolderTheInstanceNames: every file that names a module's data folder names the one
// the instance gives it, wherever that is: strfry.conf's database, the units and the prunes' writable paths, the
// write policy's state folder and tmpfiles.d's folders.
func TestEachModuleKeepsItsDataInTheFolderTheInstanceNames(t *testing.T) {
	folder := miniFolder(`{"module":"relay","data":"/srv/mini/events","port":7777,`+
		`"retention":{"events":[{"kinds":[1059],"after":"7d"}]}},`+
		`{"module":"policy","data":"/srv/mini/policy-state","profile":"policy.json"},`+
		`{"module":"blob","data":"/mnt/blobs_2/mini.store","port":7780,"apps":[{"name":"chat","profile":"blob.json"}]}`,
		map[string]string{"policy.json": policyOf(acceptOneAndSeven)})
	files := rendered(t, parsed(t, folder, "mini.json"), folder)
	tests := []struct{ file, line string }{
		{"host/opt/relay/mini/strfry.conf", `db = "/srv/mini/events/db/"`},
		{"host/etc/systemd/system/mini-relay.service", "ReadWritePaths=/srv/mini/events /srv/mini/policy-state"},
		{"host/etc/systemd/system/mini-blob.service", "ReadWritePaths=/mnt/blobs_2/mini.store"},
		{"host/etc/systemd/system/mini-prune.service", "ReadWritePaths=/srv/mini/events"},
		{"host/etc/tmpfiles.d/mini.conf", "d /srv/mini/events 0700 mini-relay mini-relay -"},
		{"host/etc/tmpfiles.d/mini.conf", "d /srv/mini/events/db 0700 mini-relay mini-relay -"},
		{"host/etc/tmpfiles.d/mini.conf", "d /srv/mini/policy-state 0700 mini-relay mini-relay -"},
		{"host/etc/tmpfiles.d/mini.conf", "d /mnt/blobs_2/mini.store 0700 mini-blob mini-blob -"},
		{"host/opt/relay/mini/policy-plugin", "exec '/opt/relay/mini/bin/relay-policy' --profile " +
			"'/etc/relay/mini/policy.json' --state '/srv/mini/policy-state'"},
	}
	for _, test := range tests {
		file, isGiven := files[test.file]
		if !isGiven {
			t.Errorf("no %s", test.file)
			continue
		}
		if !hasLine(string(file.Data), test.line) {
			t.Errorf("%s has no line %q:\n%s", test.file, test.line, file.Data)
		}
	}
}

// TestRenderRefusesADataFolderItCantWriteAsOneWord: systemd's units and tmpfiles.d split a path at a space and read
// "%" as the start of a specifier, so a data folder of more than letters, digits, "/", ".", "_" and "-" would name
// other folders than the instance's, or none; the render refuses it rather than write such a line.
func TestRenderRefusesADataFolderItCantWriteAsOneWord(t *testing.T) {
	tests := []struct {
		name, data string
		refused    bool
	}{
		{"letters, digits and the marks a folder's name takes", "/srv/Relay-1/data_2/events.db", false},
		{"a space, which ends one writable path and starts another", "/var/lib/mini /etc", true},
		{"a percent sign, a specifier's start", "/srv/100%h", true},
		{"a quote", `/srv/"mini"`, true},
		{"a backslash, an escape's start", `/srv/mini\x20relay`, true},
		{"a semicolon", "/srv/mini;relay", true},
		{"a letter beyond ASCII", "/srv/mïni", true},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			data, err := json.Marshal(test.data)
			if err != nil {
				t.Fatal(err)
			}
			folder := miniFolder(`{"module":"relay","data":`+string(data)+`,"port":7777}`, nil)
			_, err = render.Render(parsed(t, folder, "mini.json"), folder)
			if refused := errors.Is(err, render.ErrDataFolderNotPlain); refused != test.refused {
				t.Errorf("Render: %v, want refused %v", err, test.refused)
			}
		})
	}
}
