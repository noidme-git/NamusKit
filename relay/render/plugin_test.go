package render_test

import (
	"testing"

	"github.com/noidme-git/NamusKit/relay/instance"
)

// policyPlugin is where the render puts the sample's write-policy plugin.
const policyPlugin = "host/opt/relay/sample/policy-plugin"

func TestPolicyPluginOfTheSample(t *testing.T) {
	files := renderSample(t)
	checkGolden(t, files, policyPlugin)
	if mode := files[policyPlugin].Mode; mode != 0o755 {
		t.Errorf("mode %v, want 0755", mode)
	}
}

func TestPolicyPluginKeepsEachPathOneWord(t *testing.T) {
	// A path may hold what a shell reads as its own: each path stays one word, as it is. instance.Parse takes a
	// profile's path of plain names alone, so the test gives the path on the parsed instance, as a caller could.
	path := "it's $HOME `id` *.json"
	folder := miniFolder(relayWithPolicy, map[string]string{path: policyOf(acceptOneAndSeven)})
	in := parsed(t, folder, "mini.json")
	for index := range in.Modules {
		if in.Modules[index].Module == instance.Policy {
			in.Modules[index].Profile = path
		}
	}
	files := rendered(t, in, folder)
	plugin, isGiven := files["host/opt/relay/mini/policy-plugin"]
	if !isGiven {
		t.Fatalf("no policy-plugin; gave %v", paths(files))
	}
	want := `exec '/opt/relay/mini/bin/relay-policy' --profile '/etc/relay/mini/it'\''s $HOME ` + "`id`" +
		` *.json' --state '/var/lib/mini/policy'`
	if !hasLine(string(plugin.Data), want) {
		t.Errorf("policy-plugin has no line %q:\n%s", want, plugin.Data)
	}
}

func TestNoPolicyNoPlugin(t *testing.T) {
	folder := miniFolder(relayOnly, nil)
	files := rendered(t, parsed(t, folder, "mini.json"), folder)
	if _, isGiven := files["host/opt/relay/mini/policy-plugin"]; isGiven {
		t.Errorf("a policy-plugin for an instance that runs no policy; gave %v", paths(files))
	}
}
