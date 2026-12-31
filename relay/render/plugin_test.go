package render_test

import (
	"errors"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/render"
	"github.com/noidme-git/NamusKit/relay/strict"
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
	// A path a shell reads as its own never reaches the plugin, whose words are a profile's path and the write
	// policy's data folder: the instance takes a profile's path of plain names alone, and the render a data folder of
	// plain names alone. The plugin quotes each word all the same.
	const odd = "it's $HOME `id` *"
	_, err := instance.Parse(miniInstance(relayOnly + `,{"module":"policy","data":"/var/lib/mini/policy",` +
		`"profile":"` + odd + `.json"}`))
	if refusals, _ := errors.AsType[strict.Errors](err); !slices.Contains(refusals,
		strict.Error{Path: "$.modules[1].profile", Problem: instance.BadProfilePath}) {
		t.Errorf("instance.Parse of a profile's path a shell reads as its own: %v, want %q at $.modules[1].profile",
			err, instance.BadProfilePath)
	}
	folder := miniFolder(relayOnly+`,{"module":"policy","data":"/var/lib/mini/`+odd+`","profile":"policy.json"}`,
		map[string]string{"policy.json": policyOf(acceptOneAndSeven)})
	if _, err := render.Render(parsed(t, folder, "mini.json"), folder); !errors.Is(err, render.ErrDataFolderNotPlain) {
		t.Errorf("Render of a data folder a shell reads as its own: %v, want %v", err, render.ErrDataFolderNotPlain)
	}
}

func TestPolicyPluginNamesTheBanListAndTheCatalogueInForce(t *testing.T) {
	const tools = `{"v":1,"version":3,"namespace":"shop","attributes":[],` +
		`"categories":[{"id":"tools"},{"id":"saws","parent":"tools"}]}`
	const runs = "exec '/opt/relay/mini/bin/relay-policy' --profile '/etc/relay/mini/policy.json'" +
		" --state '/var/lib/mini/policy' --bans '/var/lib/mini/relay/bans/bans.jsonl'"
	tests := []struct {
		name, modules string
		profiles      map[string]string
		want          string // the line that runs relay-policy
	}{
		{"no catalogue in force", relayWithPolicy, map[string]string{"policy.json": policyOf(acceptOneAndSeven)}, runs},
		{"the catalogue in force, which the policy's rules check listings against", relayWithCataloguedPolicy,
			map[string]string{"policy.json": policyOf(checkedListings), "lists/catalogue.json": tools},
			runs + " --catalogue '/etc/relay/mini/lists/catalogue.json'"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			folder := miniFolder(test.modules, test.profiles)
			plugin := rendered(t, parsed(t, folder, "mini.json"), folder)["host/opt/relay/mini/policy-plugin"]
			if !hasLine(string(plugin.Data), test.want) {
				t.Errorf("the plugin:\n%s\nwant the line\n%s", plugin.Data, test.want)
			}
		})
	}
}

func TestNoPolicyNoPlugin(t *testing.T) {
	folder := miniFolder(relayOnly, nil)
	files := rendered(t, parsed(t, folder, "mini.json"), folder)
	if _, isGiven := files["host/opt/relay/mini/policy-plugin"]; isGiven {
		t.Errorf("a policy-plugin for an instance that runs no policy; gave %v", paths(files))
	}
}
