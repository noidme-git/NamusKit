package render_test

import (
	"testing"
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
	// A profile's path may hold what a shell reads as its own: each path stays one word, as it is.
	path := "it's $HOME `id` *.json"
	folder := miniFolder(`{"module":"relay","port":7777},{"module":"policy","profile":"`+path+`"}`,
		map[string]string{path: policyOf(acceptOneAndSeven)})
	files := rendered(t, parsed(t, folder, "mini.json"), folder)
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
