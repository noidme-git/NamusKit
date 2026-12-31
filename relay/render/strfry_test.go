package render_test

import (
	"testing"
	"testing/fstest"
)

// strfryConf is where the render puts the sample's strfry.conf.
const strfryConf = "host/opt/relay/sample/strfry.conf"

func TestStrfryConfOfTheSample(t *testing.T) {
	files := renderSample(t)
	checkGolden(t, files, strfryConf)
	if mode := files[strfryConf].Mode; mode != 0o644 {
		t.Errorf("mode %v, want 0644", mode)
	}
	conf := string(files[strfryConf].Data)
	// Each line's value from its source, written out: the instance, the gate profile's budget, the private-mailbox
	// template's dates.
	for _, line := range []string{
		`db = "/var/lib/sample/relay/db/"`,
		`bind = "::1"`,
		`port = 7777`,
		`name = "Sample relay"`,
		`description = "A relay for a sample app."`,
		`contact = "ops@example.org"`,
		`plugin = "/opt/relay/sample/policy-plugin"`,
		`maxFilterLimit = 400`,
		`maxSubsPerConnection = 30`,
		`maxReqFilterSize = 40`,
		`rejectEventsOlderThanSeconds = 259200`,
		`rejectEventsNewerThanSeconds = 900`,
		`rejectEphemeralEventsOlderThanSeconds = 60`,
		`invalidEvents = false`,
		`dumpInAll = false`,
		`dumpInEvents = false`,
		`dumpInReqs = false`,
	} {
		if !hasLine(conf, line) {
			t.Errorf("strfry.conf has no line %q", line)
		}
	}
}

// miniInstance is an instance of one hostname whose modules are modules, a JSON array's items.
func miniInstance(modules string) []byte {
	return miniInstanceOn(`"relay.example.org"`, modules)
}

// miniInstanceOn is an instance on hostnames, a JSON array's items, whose modules are modules.
func miniInstanceOn(hostnames, modules string) []byte {
	return []byte(`{"v":1,"name":"mini","host":{"provider":"p","region":"r","size":"s"},` +
		`"hostnames":[` + hostnames + `],"modules":[` + modules + `]}`)
}

// miniFolder is a folder holding miniInstance(modules) as mini.json and each of profiles, by path.
func miniFolder(modules string, profiles map[string]string) fstest.MapFS {
	folder := fstest.MapFS{"mini.json": {Data: miniInstance(modules)}}
	for path, data := range profiles {
		folder[path] = &fstest.MapFile{Data: []byte(data)}
	}
	return folder
}

// The modules and profiles the strfry.conf tests compose.
const (
	relayOnly         = `{"module":"relay","data":"/var/lib/mini/relay","port":7777}`
	relayWithPolicy   = relayOnly + `,{"module":"policy","data":"/var/lib/mini/policy","profile":"policy.json"}`
	acceptOneAndSeven = `{"rule":"kinds","options":{"accept":[1,7]}}`
)

// policyOf is a policy profile that runs rules, a JSON array's items.
func policyOf(rules string) string {
	return `{"v":1,"rules":[` + rules + `]}`
}

func TestStrfryConfLimits(t *testing.T) {
	tests := []struct {
		name     string
		modules  string
		profiles map[string]string
		want     []string
	}{
		{"with no gate, strfry's own read caps", relayOnly, nil,
			[]string{`maxFilterLimit = 500`, `maxSubsPerConnection = 20`, `maxReqFilterSize = 200`}},
		{"with no policy, no plugin", relayOnly, nil, []string{`plugin = ""`}},
		{"with no NIP-11, the relay's own information left empty", relayOnly, nil,
			[]string{`name = ""`, `description = ""`, `contact = ""`}},
		{"tags bounded for every kind the policy takes: the loosest bound", relayWithPolicy,
			map[string]string{"policy.json": policyOf(acceptOneAndSeven + `,{"rule":"size","options":{"limits":[` +
				`{"kinds":[1],"maxTags":10},{"kinds":[7],"maxTags":40}]}}`)},
			[]string{`maxNumTags = 40`}},
		{"a kind with no bound on tags: strfry's own bound", relayWithPolicy,
			map[string]string{"policy.json": policyOf(acceptOneAndSeven +
				`,{"rule":"size","options":{"limits":[{"kinds":[1],"maxTags":10}]}}`)},
			[]string{`maxNumTags = 2000`}},
		{"a kind with no bound, beside one bound above strfry's own: that one, so strfry refuses nothing it takes",
			relayWithPolicy, map[string]string{"policy.json": policyOf(acceptOneAndSeven +
				`,{"rule":"size","options":{"limits":[{"kinds":[1],"maxTags":3000}]}}`)},
			[]string{`maxNumTags = 3000`}},
		{"events bounded in size for every kind: the largest, and twice it for a message", relayWithPolicy,
			map[string]string{"policy.json": policyOf(acceptOneAndSeven + `,{"rule":"size","options":{"limits":[` +
				`{"kinds":[1,7],"maxBytes":100000,"maxTagValue":2048}]}}`)},
			[]string{`maxEventSize = 100000`, `maxWebsocketPayloadSize = 200000`, `maxTagValSize = 2048`}},
		{"events smaller than strfry's own size: a message keeps strfry's own size", relayWithPolicy,
			map[string]string{"policy.json": policyOf(acceptOneAndSeven + `,{"rule":"size","options":{"limits":[` +
				`{"kinds":[1,7],"maxBytes":32768}]}}`)},
			[]string{`maxEventSize = 32768`, `maxWebsocketPayloadSize = 131072`}},
		{"a date window for every kind: the widest", relayWithPolicy,
			map[string]string{"policy.json": policyOf(acceptOneAndSeven + `,{"rule":"dates","options":{"windows":[` +
				`{"kinds":[1],"past":"1d","ahead":"5m"},{"kinds":[7],"past":"2h","ahead":"1h"}]}}`)},
			[]string{`rejectEventsOlderThanSeconds = 86400`, `rejectEventsNewerThanSeconds = 3600`}},
		{"two rules on one kind: the stricter of them is the kind's", relayWithPolicy,
			map[string]string{"policy.json": policyOf(acceptOneAndSeven + `,{"rule":"dates","options":{"windows":[` +
				`{"kinds":[1,7],"past":"1d","ahead":"1h"}]}},{"rule":"dates","options":{"id":"again","windows":[` +
				`{"kinds":[7],"past":"2h","ahead":"5m"}]}}`)},
			[]string{`rejectEventsOlderThanSeconds = 86400`, `rejectEventsNewerThanSeconds = 3600`}},
		{"no kinds rule: every kind is taken, so no window bounds them all", relayWithPolicy,
			map[string]string{"policy.json": policyOf(`{"rule":"dates","options":{"windows":[` +
				`{"kinds":[1],"past":"1d","ahead":"5m"}]}}`)},
			[]string{`rejectEventsOlderThanSeconds = 94608000`, `rejectEventsNewerThanSeconds = 900`}},
		{"an ephemeral kind's window: its own bound", relayWithPolicy,
			map[string]string{"policy.json": policyOf(`{"rule":"kinds","options":{"accept":[1,20001]}},` +
				`{"rule":"dates","options":{"windows":[{"kinds":[1],"past":"1d","ahead":"5m"},` +
				`{"kinds":[20001],"past":"30s","ahead":"30s"}]}}`)},
			[]string{`rejectEphemeralEventsOlderThanSeconds = 30`, `rejectEventsOlderThanSeconds = 86400`}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			folder := miniFolder(test.modules, test.profiles)
			files := rendered(t, parsed(t, folder, "mini.json"), folder)
			conf, isGiven := files["host/opt/relay/mini/strfry.conf"]
			if !isGiven {
				t.Fatalf("no strfry.conf; gave %v", paths(files))
			}
			for _, line := range test.want {
				if !hasLine(string(conf.Data), line) {
					t.Errorf("strfry.conf has no line %q:\n%s", line, conf.Data)
				}
			}
		})
	}
}

func TestStrfryConfReadsClientsAddressesFromTheHeaderTheInstanceNames(t *testing.T) {
	tests := []struct {
		name, relay, want string
	}{
		{"a front that gives no client's address: none, so strfry sees each client at the loopback", relayOnly,
			`realIpHeader = ""`},
		{"the header the front gives each client's address in",
			`{"module":"relay","data":"/var/lib/mini/relay","port":7777,"clientAddressHeader":"x-client-address"}`,
			`realIpHeader = "x-client-address"`},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			folder := miniFolder(test.relay, nil)
			conf := string(rendered(t, parsed(t, folder, "mini.json"), folder)["host/opt/relay/mini/strfry.conf"].Data)
			if !hasLine(conf, test.want) {
				t.Errorf("strfry.conf has no line %q:\n%s", test.want, conf)
			}
		})
	}
}

func TestStrfryConfWritesTheInstancesTextAsStrings(t *testing.T) {
	// NIP-11's text is the operator's, any string: each stays one string on its own line, whatever it holds.
	folder := miniFolder(`{"module":"relay","data":"/var/lib/mini/relay","port":7777,"nip11":{"name":"a \"b\" \\ c",`+
		`"description":"one line\n} plugin = \"/tmp/x\" # two","contact":"<ops> & co"}}`, nil)
	files := rendered(t, parsed(t, folder, "mini.json"), folder)
	conf := string(files["host/opt/relay/mini/strfry.conf"].Data)
	for _, line := range []string{
		`name = "a \"b\" \\ c"`,
		`description = "one line\n} plugin = \"/tmp/x\" # two"`,
		`contact = "<ops> & co"`,
		`plugin = ""`,
	} {
		if !hasLine(conf, line) {
			t.Errorf("strfry.conf has no line %q:\n%s", line, conf)
		}
	}
}
