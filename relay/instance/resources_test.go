package instance_test

import (
	"testing"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/strict"
)

func TestResourcesAreRead(t *testing.T) {
	got, err := instance.Parse([]byte(withModules(`{"module":"relay","data":"/var/lib/sample/relay","port":7777,` +
		`"resources":{"memory":536870912,"cpu":50,"tasks":64,"openFiles":4096}},` +
		`{"module":"gate","data":"/var/lib/sample/gate","port":7778,"profile":"gate.json"}`)))
	if err != nil {
		t.Fatalf("refused: %v", err)
	}
	resources := got.Modules[0].Resources
	if resources == nil || resources.Memory == nil || *resources.Memory != config.Size(536870912) ||
		resources.CPU == nil || *resources.CPU != 50 || resources.Tasks == nil || *resources.Tasks != 64 ||
		resources.OpenFiles == nil || *resources.OpenFiles != 4096 {
		t.Fatalf("resources %+v", resources)
	}
	if got.Modules[1].Resources != nil {
		t.Errorf("a module that gives no resources: %+v, want nil", got.Modules[1].Resources)
	}
}

func TestResourcesAreChecked(t *testing.T) {
	const relay = `{"module":"relay","data":"/var/lib/sample/relay","port":7777,"resources":`
	tests := []struct {
		name, modules string
		want          strict.Errors
	}{
		{"some of them", relay + `{"memory":268435456}}`, nil},
		{"none of them", relay + `{}}`, nil},
		{"on the write policy, which runs in the relay's service",
			`{"module":"policy","data":"/var/lib/sample/policy","profile":"policy.json",` +
				`"resources":{"memory":268435456}}`,
			strict.Errors{{Path: "$.modules[0].resources", Problem: instance.NotTaken}}},
		{"no memory at all", relay + `{"memory":0}}`,
			strict.Errors{{Path: "$.modules[0].resources.memory", Problem: instance.BadResource}}},
		{"no processor time", relay + `{"cpu":0}}`,
			strict.Errors{{Path: "$.modules[0].resources.cpu", Problem: instance.BadResource}}},
		{"tasks below none", relay + `{"tasks":-1}}`,
			strict.Errors{{Path: "$.modules[0].resources.tasks", Problem: instance.BadResource}}},
		{"no open files", relay + `{"openFiles":0}}`,
			strict.Errors{{Path: "$.modules[0].resources.openFiles", Problem: instance.BadResource}}},
		{"a key the format doesn't have", relay + `{"swap":0}}`,
			strict.Errors{{Path: "$.modules[0].resources.swap", Problem: strict.UnknownKey}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			_, err := instance.Parse([]byte(withModules(test.modules)))
			checkRefusals(t, err, test.want)
		})
	}
}
