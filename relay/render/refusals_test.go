package render_test

import (
	"errors"
	"io/fs"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/policy/access"
	"github.com/noidme-git/NamusKit/relay/policy/content"
	"github.com/noidme-git/NamusKit/relay/policy/listing"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/policy/shape"
	"github.com/noidme-git/NamusKit/relay/render"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// gateOn is a gate module whose profile is gate.json.
const gateOn = `,{"module":"gate","data":"/var/lib/mini/gate","port":7778,"profile":"gate.json"}`

// relayWithCataloguedPolicy is a relay and a write policy whose profile is policy.json, with the catalogue in force
// at lists/catalogue.json.
const relayWithCataloguedPolicy = relayOnly + `,{"module":"policy","data":"/var/lib/mini/policy",` +
	`"profile":"policy.json","catalogue":"lists/catalogue.json"}`

// checkedListings are a write policy's rules that take listings (kind 30402) whose topics name a category in the
// catalogue in force.
const checkedListings = `{"rule":"kinds","options":{"accept":[30402]}},{"rule":"catalogue","options":{"kinds":[30402]}}`

func TestRenderRefuses(t *testing.T) {
	tests := []struct {
		name     string
		modules  string
		profiles map[string]string
		is       error         // an error the refusal is, when it's one
		refusal  *strict.Error // a refusal it holds, at its path in the profile, when it holds one
		names    string        // what its words name
	}{
		{name: "a policy with no relay to run it",
			modules:  `{"module":"policy","data":"/var/lib/mini/policy","profile":"policy.json"}`,
			profiles: map[string]string{"policy.json": policyOf(acceptOneAndSeven)}, is: render.ErrPolicyWithoutRelay},
		{name: "a search relay with no relay to follow",
			modules: `{"module":"search","data":"/var/lib/mini/search","port":7779,"profile":"search.json",` +
				`"clientAddressHeader":"x-client-address"}`, is: render.ErrSearchWithoutRelay},
		{name: "a moderation worker with no relay to moderate",
			modules: strings.TrimPrefix(moderationOn, ","), is: render.ErrModerationWithoutRelay},
		{name: "a data folder with a space, which systemd and tmpfiles.d read as the end of a path",
			modules: `{"module":"relay","data":"/var/lib/mini/a relay","port":7777}`, is: render.ErrDataFolderNotPlain,
			names: "$.modules[0].data"},
		{name: "a data folder with a specifier, which systemd and tmpfiles.d read as another folder",
			modules: relayOnly + `,{"module":"gate","data":"/var/lib/mini/%h","port":7778,"profile":"gate.json"}`,
			is:      render.ErrDataFolderNotPlain, names: "$.modules[1].data"},
		{name: "a profile the folder doesn't hold", modules: relayOnly + gateOn, is: fs.ErrNotExist,
			names: "gate.json"},
		{name: "a gate profile its package refuses", modules: relayOnly + gateOn,
			profiles: map[string]string{"gate.json": `{"v":1}`}, names: "gate.json"},
		{name: "a policy profile its package refuses", modules: relayWithPolicy,
			profiles: map[string]string{"policy.json": `{"rules":[]}`},
			refusal:  &strict.Error{Path: "$", Problem: strict.MissingVersion}, names: "policy.json"},
		{name: "options of a rule the render reads that its package refuses", modules: relayWithPolicy,
			profiles: map[string]string{"policy.json": policyOf(`{"rule":"dates","options":{"windows":"3d"}}`)},
			refusal:  &strict.Error{Path: "$.rules[0].options.windows", Problem: strict.WrongType}},
		{name: "a dates window that leaves out how far back it reaches", modules: relayWithPolicy,
			profiles: map[string]string{"policy.json": policyOf(acceptOneAndSeven +
				`,{"rule":"dates","options":{"windows":[{"kinds":[1],"ahead":"5m"}]}}`)},
			refusal: &strict.Error{Path: "$.rules[1].options.windows[0].past", Problem: shape.NoDuration}},
		{name: "a count below zero", modules: relayWithPolicy,
			profiles: map[string]string{"policy.json": policyOf(acceptOneAndSeven +
				`,{"rule":"size","options":{"limits":[{"kinds":[1],"maxTags":-1}]}}`)},
			refusal: &strict.Error{Path: "$.rules[1].options.limits[0].maxTags", Problem: shape.BadCount}},
		{name: "a content length in two units", modules: relayWithPolicy,
			profiles: map[string]string{"policy.json": policyOf(acceptOneAndSeven + `,{"rule":"size","options":` +
				`{"limits":[{"kinds":[1],"maxContent":{"bytes":10,"codepoints":10}}]}}`)},
			refusal: &strict.Error{Path: "$.rules[1].options.limits[0].maxContent", Problem: shape.OneUnit}},
		{name: "a bucket that holds no event", modules: relayWithPolicy,
			profiles: map[string]string{"policy.json": policyOf(
				`{"rule":"rate","options":{"network":{"burst":0,"perSecond":3}}}`)},
			refusal: &strict.Error{Path: "$.rules[0].options.network.burst", Problem: access.BadBurst}},
		{name: "a bucket that gains no event", modules: relayWithPolicy,
			profiles: map[string]string{"policy.json": policyOf(
				`{"rule":"rate","options":{"key":{"burst":5,"perSecond":0}}}`)},
			refusal: &strict.Error{Path: "$.rules[0].options.key.perSecond", Problem: access.BadRate}},
		{name: "a rule the write policy has none of", modules: relayWithPolicy,
			profiles: map[string]string{"policy.json": policyOf(acceptOneAndSeven + `,{"rule":"kind"}`)},
			refusal:  &strict.Error{Path: "$.rules[1].rule", Problem: profile.UnknownRule}, names: "policy.json"},
		{name: "a catalogue rule, and no catalogue in force", modules: relayWithPolicy,
			profiles: map[string]string{"policy.json": policyOf(checkedListings)},
			refusal:  &strict.Error{Path: "$.rules[1].options", Problem: listing.NoCatalogue}, names: "policy.json"},
		{name: "a flag, with no moderation worker to take its ticket drafts", modules: relayWithPolicy,
			profiles: map[string]string{"policy.json": policyOf(acceptOneAndSeven + `,{"rule":"content","options":` +
				`{"screen":"@lists/screen.json","fields":[{"kinds":[1],"content":true}],` +
				`"on":[{"classes":["link"],"action":"flag","clock":"review"}]}}`),
				"lists/screen.json": string(readFile(t, "../templates/policy/lists/screen.json"))},
			refusal: &strict.Error{Path: "$.rules[1].options.on[0].action", Problem: content.NoDrafts},
			names:   "policy.json"},
		{name: "a catalogue in force the folder doesn't hold", modules: relayWithCataloguedPolicy,
			profiles: map[string]string{"policy.json": policyOf(checkedListings)}, is: fs.ErrNotExist,
			names: "lists/catalogue.json"},
		{name: "a catalogue in force its package refuses", modules: relayWithCataloguedPolicy,
			profiles: map[string]string{"policy.json": policyOf(checkedListings),
				"lists/catalogue.json": `{"v":1,"version":0,"namespace":"shop","attributes":[],` +
					`"categories":[{"id":"tools"}]}`},
			refusal: &strict.Error{Path: "$.version", Problem: catalogue.NotAVersion}, names: "lists/catalogue.json"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			folder := miniFolder(test.modules, test.profiles)
			files, err := render.Render(parsed(t, folder, "mini.json"), folder)
			if err == nil {
				t.Fatalf("Render gave %d files, want a refusal", len(files))
			}
			if test.is != nil && !errors.Is(err, test.is) {
				t.Errorf("Render: %v, want %v", err, test.is)
			}
			if test.refusal != nil {
				refusals, _ := errors.AsType[strict.Errors](err)
				if !slices.Contains(refusals, *test.refusal) {
					t.Errorf("Render: %v, want the refusal %v", err, *test.refusal)
				}
			}
			if !strings.Contains(err.Error(), test.names) {
				t.Errorf("Render: %v, want it to name %q", err, test.names)
			}
		})
	}
}
