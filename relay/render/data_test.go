package render_test

import (
	"testing"
)

// TestEachModuleKeepsItsDataInTheFolderTheInstanceNames: the instance names where each module keeps its state, and
// the render writes that folder wherever a file names one: the folder tmpfiles.d makes for the module's user, the
// relay's database and ban list in the relay's, each in a folder of its own, the folders a service may write, the
// relay's database in strfry.conf, the write policy's state and the relay's ban list in its plugin, and the folder the
// relay's prunes write.
func TestEachModuleKeepsItsDataInTheFolderTheInstanceNames(t *testing.T) {
	folder := miniFolder(`{"module":"relay","data":"/srv/mini/relay-store","port":7777,`+
		`"retention":{"events":[{"kinds":[1059],"after":"7d"}]}},`+
		`{"module":"policy","data":"/srv/mini/policy-state","profile":"policy.json"},`+
		`{"module":"gate","data":"/srv/mini/gate-store","port":7778,"profile":"gate.json"}`,
		map[string]string{"policy.json": policyOf(acceptOneAndSeven),
			"gate.json": string(readFile(t, "testdata/sample/gate.json"))})
	files := rendered(t, parsed(t, folder, "mini.json"), folder)
	for path, lines := range map[string][]string{
		"host/etc/tmpfiles.d/mini.conf": {
			"d /srv/mini/relay-store 0700 mini-services mini-services -",
			"d /srv/mini/relay-store/db 0700 mini-services mini-services -",
			"d /srv/mini/relay-store/bans 0700 mini-services mini-services -",
			"f /srv/mini/relay-store/bans/bans.jsonl 0600 mini-services mini-services -",
			"d /srv/mini/policy-state 0700 mini-services mini-services -",
			"d /srv/mini/gate-store 0700 mini-gate mini-gate -",
		},
		"host/etc/systemd/system/mini-relay.service": {"ReadWritePaths=/srv/mini/policy-state /srv/mini/relay-store/db"},
		"host/etc/systemd/system/mini-gate.service":  {"ReadWritePaths=/srv/mini/gate-store"},
		"host/etc/systemd/system/mini-prune.service": {"ReadWritePaths=/srv/mini/relay-store/db"},
		"host/opt/relay/mini/strfry.conf":            {`db = "/srv/mini/relay-store/db/"`},
		"host/opt/relay/mini/policy-plugin": {`exec '/opt/relay/mini/bin/relay-policy' ` +
			`--profile '/etc/relay/mini/policy.json' --state '/srv/mini/policy-state' ` +
			`--bans '/srv/mini/relay-store/bans/bans.jsonl'`},
	} {
		file, isGiven := files[path]
		if !isGiven {
			t.Errorf("no %s; gave %v", path, paths(files))
			continue
		}
		for _, line := range lines {
			if !hasLine(string(file.Data), line) {
				t.Errorf("%s has no line %q:\n%s", path, line, file.Data)
			}
		}
	}
}
