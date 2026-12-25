package render_test

import (
	"encoding/json"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/gate"
	"github.com/noidme-git/NamusKit/relay/render"
)

// nip11Document is where the render puts the sample's NIP-11 document.
const nip11Document = "host/opt/relay/sample/nip11.json"

// published reads the limitation of the NIP-11 document at path in files, failing the test when there's none.
func published(t *testing.T, files map[string]render.File, path string) map[string]any {
	t.Helper()
	file, isGiven := files[path]
	if !isGiven {
		t.Fatalf("no %s; gave %v", path, paths(files))
	}
	var document struct {
		Limitation map[string]any `json:"limitation"`
	}
	if err := json.Unmarshal(file.Data, &document); err != nil {
		t.Fatalf("%s isn't JSON: %v", path, err)
	}
	return document.Limitation
}

func TestNIP11OfTheSample(t *testing.T) {
	files := renderSample(t)
	checkGolden(t, files, nip11Document)
	if mode := files[nip11Document].Mode; mode != 0o644 {
		t.Errorf("mode %v, want 0644", mode)
	}
}

func TestNIP11PublishesTheProfilesNumbers(t *testing.T) {
	files := renderSample(t)
	limitation := published(t, files, nip11Document)
	profile, err := gate.ParseProfile(readFile(t, "testdata/sample/gate.json"), parsed(t, sampleFolder(t),
		"sample.json").Scope("profiles/gate.json", nil))
	if err != nil {
		t.Fatalf("gate.ParseProfile: %v", err)
	}
	gates := profile.Budget.Limitation()
	// The private-mailbox template's numbers: its widest window three days back and fifteen minutes ahead. Its rate,
	// sixty at once from a network, then three a second, is no network's: the sample names no header its front gives
	// clients' addresses in, so its relay sees them all at the loopback, as one network.
	want := map[string]any{
		"max_subscriptions":      float64(gates.MaxSubscriptions),
		"max_filters":            float64(gates.MaxFilters),
		"max_filter_values":      float64(gates.MaxFilterValues),
		"max_limit":              float64(gates.MaxLimit),
		"default_limit":          float64(gates.DefaultLimit),
		"created_at_lower_limit": (3 * 24 * time.Hour).Seconds(),
		"created_at_upper_limit": (15 * time.Minute).Seconds(),
		"max_message_length":     float64(131072),
		"max_event_tags":         float64(2000),
	}
	checkLimitation(t, limitation, want)
}

// checkLimitation fails the test unless got holds exactly want's keys, each with want's value.
func checkLimitation(t *testing.T, got, want map[string]any) {
	t.Helper()
	gotJSON, _ := json.Marshal(got)
	wantJSON, _ := json.Marshal(want)
	if string(gotJSON) != string(wantJSON) {
		t.Errorf("limitation\n got %s\nwant %s", gotJSON, wantJSON)
	}
}

func TestNIP11Limitation(t *testing.T) {
	const withText = `{"module":"relay","data":"/var/lib/mini/relay","port":7777,"nip11":{"name":"Mini"}}`
	withPolicy := withText + `,{"module":"policy","data":"/var/lib/mini/policy","profile":"policy.json"}`
	// A relay whose front gives each client's address, so it tells one network from another.
	withAddresses := `{"module":"relay","data":"/var/lib/mini/relay","port":7777,"nip11":{"name":"Mini"},` +
		`"clientAddressHeader":"x-client-address"}` +
		`,{"module":"policy","data":"/var/lib/mini/policy","profile":"policy.json"}`
	strfrys := map[string]any{"max_subscriptions": float64(20), "max_filters": float64(200), "max_limit": float64(500),
		"default_limit": float64(500), "max_message_length": float64(131072), "max_event_tags": float64(2000),
		"created_at_upper_limit": float64(900)}
	with := func(changes map[string]any) map[string]any {
		limitation := map[string]any{"created_at_lower_limit": float64(94608000)}
		for key, value := range strfrys {
			limitation[key] = value
		}
		for key, value := range changes {
			if value == nil {
				delete(limitation, key)
				continue
			}
			limitation[key] = value
		}
		return limitation
	}
	network := func(burst, refill float64) map[string]any {
		return map[string]any{"network": map[string]any{"burst": burst, "refill_per_second": refill}}
	}
	tests := []struct {
		name    string
		modules string
		policy  string
		want    map[string]any
	}{
		{"no gate and no policy: strfry's own", withText, "", with(nil)},
		{"a rate that paces every event", withAddresses, policyOf(acceptOneAndSeven +
			`,{"rule":"rate","options":{"network":{"burst":20,"perSecond":0.5},"key":{"burst":5,"perSecond":0.2}}}`),
			with(map[string]any{"write_buckets": map[string]any{
				"key":     map[string]any{"burst": float64(5), "refill_per_second": 0.2},
				"network": map[string]any{"burst": float64(20), "refill_per_second": 0.5}}})},
		{"a rate that paces every event, behind a front that gives no client's address: the key's bucket alone, as " +
			"every client is one network to the relay", withPolicy, policyOf(acceptOneAndSeven +
			`,{"rule":"rate","options":{"network":{"burst":20,"perSecond":0.5},"key":{"burst":5,"perSecond":0.2}}}`),
			with(map[string]any{"write_buckets": map[string]any{
				"key": map[string]any{"burst": float64(5), "refill_per_second": 0.2}}})},
		{"a network's rate alone, behind a front that gives no client's address: no bucket", withPolicy,
			policyOf(acceptOneAndSeven + `,{"rule":"rate","options":{"network":{"burst":60,"perSecond":3}}}`), with(nil)},
		{"two rates: the stricter of each", withAddresses, policyOf(acceptOneAndSeven +
			`,{"rule":"rate","options":{"network":{"burst":20,"perSecond":5}}}` +
			`,{"rule":"rate","options":{"id":"again","network":{"burst":60,"perSecond":3}}}`),
			with(map[string]any{"write_buckets": network(20, 3)})},
		{"a rate of the kinds the policy takes", withAddresses, policyOf(acceptOneAndSeven +
			`,{"rule":"rate","options":{"network":{"burst":20,"perSecond":5},"kinds":[7,1]}}`),
			with(map[string]any{"write_buckets": network(20, 5)})},
		{"a rate before the kinds rule, of the kinds it takes: the relay's pace, whatever the rules' order", withPolicy,
			policyOf(`{"rule":"rate","options":{"key":{"burst":5,"perSecond":0.2},"kinds":[7,1]}},` + acceptOneAndSeven),
			with(map[string]any{"write_buckets": map[string]any{
				"key": map[string]any{"burst": float64(5), "refill_per_second": 0.2}}})},
		{"a rate of some of the kinds: a refusal, not the relay's pace", withAddresses, policyOf(acceptOneAndSeven +
			`,{"rule":"rate","options":{"network":{"burst":20,"perSecond":5},"kinds":[7]}}`), with(nil)},
		{"a rate of one source: not the relay's pace", withAddresses, policyOf(acceptOneAndSeven +
			`,{"rule":"rate","options":{"network":{"burst":20,"perSecond":5},"sources":["IP4"]}}`), with(nil)},
		{"content bounded for every kind, in either unit: the loosest", withPolicy, policyOf(acceptOneAndSeven +
			`,{"rule":"size","options":{"limits":[{"kinds":[1],"maxContent":{"codepoints":8000}},` +
			`{"kinds":[7],"maxContent":{"bytes":4096}}]}}`), with(map[string]any{"max_content_length": float64(8000)})},
		{"content unbounded for a kind: none", withPolicy, policyOf(acceptOneAndSeven +
			`,{"rule":"size","options":{"limits":[{"kinds":[1],"maxContent":{"codepoints":8000}}]}}`), with(nil)},
		{"tags bounded for every kind: the loosest, as strfry keeps it", withPolicy, policyOf(acceptOneAndSeven +
			`,{"rule":"size","options":{"limits":[{"kinds":[1],"maxTags":10},{"kinds":[7],"maxTags":40}]}}`),
			with(map[string]any{"max_event_tags": float64(40)})},
		{"dates for every kind: the widest, as strfry keeps them", withPolicy, policyOf(acceptOneAndSeven +
			`,{"rule":"dates","options":{"windows":[{"kinds":[1],"past":"1d","ahead":"5m"},` +
			`{"kinds":[7],"past":"2h","ahead":"1h"}]}}`),
			with(map[string]any{"created_at_lower_limit": float64(86400), "created_at_upper_limit": float64(3600)})},
		{"ephemeral kinds alone: their bound on age", withPolicy, policyOf(
			`{"rule":"kinds","options":{"accept":[20001,20002]}},{"rule":"dates","options":{"windows":[` +
				`{"kinds":[20001,20002],"past":"30s","ahead":"30s"}]}}`),
			with(map[string]any{"created_at_lower_limit": float64(30), "created_at_upper_limit": float64(30)})},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			folder := miniFolder(test.modules, map[string]string{"policy.json": test.policy})
			files := rendered(t, parsed(t, folder, "mini.json"), folder)
			checkLimitation(t, published(t, files, "host/opt/relay/mini/nip11.json"), test.want)
		})
	}
}

func TestNIP11LeftOutKeepsTheRelaysOwn(t *testing.T) {
	folder := miniFolder(relayOnly, nil)
	files := rendered(t, parsed(t, folder, "mini.json"), folder)
	if _, isGiven := files["host/opt/relay/mini/nip11.json"]; isGiven {
		t.Errorf("a NIP-11 document for an instance that leaves NIP-11 out; gave %v", paths(files))
	}
}

func TestNIP11WritesTheInstancesText(t *testing.T) {
	folder := miniFolder(`{"module":"relay","data":"/var/lib/mini/relay","port":7777,`+
		`"nip11":{"name":"Mini","description":"A relay.",`+
		`"contact":"mailto:ops@example.org"}}`, nil)
	files := rendered(t, parsed(t, folder, "mini.json"), folder)
	var document nip11Text
	if err := json.Unmarshal(files["host/opt/relay/mini/nip11.json"].Data, &document); err != nil {
		t.Fatal(err)
	}
	if want := (nip11Text{"Mini", "A relay.", "mailto:ops@example.org"}); document != want {
		t.Errorf("text %+v, want %+v", document, want)
	}
}

// nip11Text is a NIP-11 document's text.
type nip11Text struct {
	Name        string `json:"name"`
	Description string `json:"description"`
	Contact     string `json:"contact"`
}
