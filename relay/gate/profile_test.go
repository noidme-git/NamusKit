package gate_test

import (
	"errors"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/gate"
	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// day is a day of 24 hours, as a profile's "1d" gives it.
const day = 24 * time.Hour

// profileScope is where the tests' profiles sit: profiles/gate.json, with no sets and no secrets.
var profileScope = config.Scope{Profile: "profiles/gate.json"}

// golden reads a profile from testdata/profiles.
func golden(t *testing.T, name string) []byte {
	t.Helper()
	data, err := os.ReadFile(filepath.Join("testdata", "profiles", name))
	if err != nil {
		t.Fatalf("ReadFile: %v", err)
	}
	return data
}

func TestGoldenProfiles(t *testing.T) {
	tests := []struct {
		file string
		want gate.Profile
	}{
		{"mailbox.json", gate.Profile{
			Read: gate.ReadPolicy{Rules: []gate.ReadRule{
				{Kinds: kinds(1059, 21059), Who: gate.Recipient},
				{Who: gate.AnyLogin},
			}},
			Write: gate.WritePolicy{
				Rules:  []gate.WriteRule{{Who: gate.Anyone, Attest: gate.AttestLog}},
				Attest: gate.AttestPolicy{Scope: gate.NewKeys, Apps: []string{"ABCDE12345.org.example.mailbox"}},
			},
			Enforce:  false,
			RuleRefs: false,
			Words: gate.Words{
				gate.ReadNeedsLogin:          "sign in to read",
				gate.ReadNeedsRecipientLogin: "sign in as the recipient to read",
			},
			Bans: config.Target{File: "profiles/bans"},
		}},
		{"listings.json", gate.Profile{
			Read: gate.ReadPolicy{Rules: []gate.ReadRule{
				{Kinds: kinds(0, 5, 1985, 10050, 30402), Who: gate.Anyone},
				{Kinds: kinds(1059), Who: gate.Recipient},
				{Kinds: kinds(1984), Who: gate.AnyModerator},
			}},
			Write: gate.WritePolicy{
				Rules: []gate.WriteRule{
					{Kinds: kinds(0, 5, 62, 1984, 10050, 30402), Who: gate.Author, Attest: gate.AttestRequire},
					{Kinds: kinds(1059), Who: gate.AnyLogin, Attest: gate.AttestRequire},
					{Kinds: kinds(1985), Who: gate.NoOne},
				},
				Attest: gate.AttestPolicy{Scope: gate.NewKeys, Apps: []string{"ABCDE12345.org.example.listings"}},
			},
			Enforce:     true,
			RuleRefs:    true,
			Moderators:  config.Target{File: "profiles/lists/moderators"},
			Operators:   config.Target{File: "profiles/lists/operators"},
			Bans:        config.Target{File: "profiles/bans"},
			BudgetWords: budget.Words{budget.TooManyValues: "split a long list over several filters"},
			Budget: budget.Limits{
				ConnectionsPerNetwork:      30,
				SubscriptionsPerConnection: 20,
				FiltersPerRequest:          50,
				ValuesPerFilter:            64,
				GeohashCells:               true,
				MaxLimit:                   500,
				ReadsPerNetwork:            budget.Rate{Count: 60, Per: 20 * time.Second},
				Wraps: budget.WriteLimit{Kinds: kinds(1059), PerLogin: budget.Rate{Count: 30, Per: time.Hour},
					PerDevice: budget.Rate{Count: 60, Per: time.Hour}},
				Reports:           budget.WriteLimit{Kinds: kinds(1984), PerDevice: budget.Rate{Count: 5, Per: day}},
				NewKeysPerNetwork: budget.Rate{Count: 20, Per: day},
				NewKeysPerDevice:  budget.Rate{Count: 3, Per: 30 * day},
			},
		}},
	}
	for _, test := range tests {
		t.Run(test.file, func(t *testing.T) {
			got, err := gate.ParseProfile(golden(t, test.file), profileScope)
			if err != nil {
				t.Fatalf("ParseProfile: %v", err)
			}
			if !reflect.DeepEqual(got, test.want) {
				t.Errorf("ParseProfile =\n%+v\nwant\n%+v", got, test.want)
			}
		})
	}
}

func TestProfileFaults(t *testing.T) {
	// valid is the smallest profile ParseProfile takes, which each test changes in one place.
	const valid = `{"v":1,"read":[{"who":"anyone"}],"write":[{"who":"anyone"}]}`
	key := strings.Repeat("a", 64)
	tests := []struct {
		name    string
		profile string
		scope   config.Scope
		want    strict.Errors
	}{
		{"another version", strings.Replace(valid, `"v":1`, `"v":2`, 1), profileScope,
			strict.Errors{{Path: "$.v", Problem: gate.UnsupportedVersion}}},
		{"no version", `{"read":[{"who":"anyone"}],"write":[{"who":"anyone"}]}`, profileScope,
			strict.Errors{{Path: "$", Problem: strict.MissingVersion}}},
		{"a key the profile doesn't have", strings.Replace(valid, `"v":1`, `"v":1,"limits":{}`, 1), profileScope,
			strict.Errors{{Path: "$.limits", Problem: strict.UnknownKey}}},
		{"a budget's name it doesn't have", strings.Replace(valid, `"v":1`, `"v":1,"budget":{"subsPerSocket":20}`, 1),
			profileScope, strict.Errors{{Path: "$.budget.subsPerSocket", Problem: strict.UnknownKey}}},
		{"a budget's per that isn't a duration", strings.Replace(valid, `"v":1`,
			`"v":1,"budget":{"newKeysPerDevice":{"count":3,"per":"1M"}}`, 1), profileScope,
			strict.Errors{{Path: "$.budget.newKeysPerDevice.per", Problem: config.BadDuration}}},
		{"a budget's number below zero", strings.Replace(valid, `"v":1`, `"v":1,"budget":{"valuesPerFilter":-1}`, 1),
			profileScope, strict.Errors{{Path: "$.budget.valuesPerFilter", Problem: budget.BelowZero}}},
		{"a budget's class with a kind NIP-01 doesn't have", strings.Replace(valid, `"v":1`,
			`"v":1,"budget":{"wraps":{"kinds":[105900],"perLogin":{"count":30,"per":"1h"}}}`, 1), profileScope,
			strict.Errors{{Path: "$.budget.wraps.kinds[0]", Problem: nostr.OutOfRange}}},
		{"a budget's rate for a class with no kinds", strings.Replace(valid, `"v":1`,
			`"v":1,"budget":{"reports":{"perDevice":{"count":5,"per":"1d"}}}`, 1), profileScope,
			strict.Errors{{Path: "$.budget.reports.kinds", Problem: budget.PacesNothing}}},
		{"a key in another case", strings.Replace(valid, `"read"`, `"Read"`, 1), profileScope,
			strict.Errors{{Path: "$.Read", Problem: strict.KeyInAnotherCase}}},
		{"no read rules", `{"v":1,"write":[{"who":"anyone"}]}`, profileScope,
			strict.Errors{{Path: "$.read", Problem: gate.Missing}}},
		{"an empty list of write rules", `{"v":1,"read":[{"who":"anyone"}],"write":[]}`, profileScope,
			strict.Errors{{Path: "$.write", Problem: gate.Missing}}},
		{"a read rule with no who", `{"v":1,"read":[{"kinds":[1]}],"write":[{"who":"anyone"}]}`, profileScope,
			strict.Errors{{Path: "$.read[0].who", Problem: gate.Missing}}},
		{"a read rule's who that writes take", strings.Replace(valid, `[{"who":"anyone"}],"write"`,
			`[{"who":"author"}],"write"`, 1), profileScope,
			strict.Errors{{Path: "$.read[0].who", Problem: gate.NotAReadWho}}},
		{"a who no rule takes", strings.Replace(valid, `[{"who":"anyone"}],"write"`, `[{"who":"everyone"}],"write"`,
			1), profileScope, strict.Errors{{Path: "$.read[0].who", Problem: gate.NotAReadWho}}},
		{"a write rule's who that reads take", strings.Replace(valid, `"write":[{"who":"anyone"}]`,
			`"write":[{"who":"recipient"}]`, 1), profileScope,
			strict.Errors{{Path: "$.write[0].who", Problem: gate.NotAWriteWho}}},
		{"an attest mode there isn't", strings.Replace(valid, `"write":[{"who":"anyone"}]`,
			`"write":[{"who":"anyone","attest":"sometimes"}]`, 1), profileScope,
			strict.Errors{{Path: "$.write[0].attest", Problem: gate.NotAnAttestMode}}},
		{"an attestation asked of no app", strings.Replace(valid, `"write":[{"who":"anyone"}]`,
			`"write":[{"who":"anyone","attest":"require"}]`, 1), profileScope,
			strict.Errors{{Path: "$.write[0].attest", Problem: gate.NoApps}}},
		{"an attest block with a scope there isn't and no apps", strings.Replace(valid, `"v":1`,
			`"v":1,"attest":{"scope":"some","apps":[]}`, 1), profileScope,
			strict.Errors{{Path: "$.attest.scope", Problem: gate.NotAnAttestScope},
				{Path: "$.attest.apps", Problem: gate.Missing}}},
		{"moderators read with no moderators named", strings.Replace(valid, `[{"who":"anyone"}],"write"`,
			`[{"kinds":[1984],"who":"moderators"},{"who":"anyone"}],"write"`, 1), profileScope,
			strict.Errors{{Path: "$.read[0].who", Problem: gate.NoModerators}}},
		{"an empty list of kinds", strings.Replace(valid, `[{"who":"anyone"}],"write"`,
			`[{"kinds":[],"who":"anyone"}],"write"`, 1), profileScope,
			strict.Errors{{Path: "$.read[0].kinds", Problem: gate.EmptyKinds}}},
		{"kinds NIP-01 doesn't have", strings.Replace(valid, `[{"who":"anyone"}],"write"`,
			`[{"kinds":[1,65536,-1],"who":"anyone"}],"write"`, 1), profileScope,
			strict.Errors{{Path: "$.read[0].kinds[1]", Problem: nostr.OutOfRange},
				{Path: "$.read[0].kinds[2]", Problem: nostr.OutOfRange}}},
		{"a kind an earlier rule names", strings.Replace(valid, `[{"who":"anyone"}],"write"`,
			`[{"kinds":[1059],"who":"recipient"},{"kinds":[1,1059],"who":"anyone"}],"write"`, 1), profileScope,
			strict.Errors{{Path: "$.read[1].kinds[1]", Problem: gate.KindNamedBefore}}},
		{"a kind named twice in one rule", strings.Replace(valid, `"write":[{"who":"anyone"}]`,
			`"write":[{"kinds":[1,1],"who":"author"}]`, 1), profileScope,
			strict.Errors{{Path: "$.write[0].kinds[1]", Problem: gate.KindNamedBefore}}},
		{"a rule after one that names no kinds", strings.Replace(valid, `[{"who":"anyone"}],"write"`,
			`[{"who":"login"},{"kinds":[1059],"who":"recipient"}],"write"`, 1), profileScope,
			strict.Errors{{Path: "$.read[1]", Problem: gate.RuleUnreached}}},
		{"a key written inline", strings.Replace(valid, `"v":1`, `"v":1,"exempt":"@`+key+`"`, 1), profileScope,
			strict.Errors{{Path: "$.exempt", Problem: config.InlineKey}}},
		{"a list that isn't a reference", strings.Replace(valid, `"v":1`, `"v":1,"moderators":"lists/moderators"`, 1),
			profileScope, strict.Errors{{Path: "$.moderators", Problem: config.BadRef}}},
		{"a set where a list file belongs", strings.Replace(valid, `"v":1`, `"v":1,"exempt":"@operators"`, 1),
			config.Scope{Profile: "profiles/gate.json", Sets: []string{"operators"}},
			strict.Errors{{Path: "$.exempt", Problem: gate.NotAListFile}}},
		{"words for a refusal the gate doesn't give", strings.Replace(valid, `"v":1`,
			`"v":1,"words":{"read.everything":"no"}`, 1), profileScope,
			strict.Errors{{Path: `$.words["read.everything"]`, Problem: gate.UnknownRefusal}}},
		{"no words for a refusal", strings.Replace(valid, `"v":1`, `"v":1,"words":{"write.author":""}`, 1),
			profileScope, strict.Errors{{Path: `$.words["write.author"]`, Problem: gate.BadWords}}},
		{"two lines of words", strings.Replace(valid, `"v":1`, `"v":1,"words":{"write.author":"log in\nas the author"}`,
			1), profileScope, strict.Errors{{Path: `$.words["write.author"]`, Problem: gate.BadWords}}},
		{"words that end as a rule does", strings.Replace(valid, `"v":1`,
			`"v":1,"words":{"write.author":"log in [write.author]"}`, 1), profileScope,
			strict.Errors{{Path: `$.words["write.author"]`, Problem: gate.BadWords}}},
		{"words for a refusal the budget doesn't give", strings.Replace(valid, `"v":1`,
			`"v":1,"words":{"budget.values":"split it","budget.everything":"no"}`, 1), profileScope,
			strict.Errors{{Path: `$.words["budget.everything"]`, Problem: gate.UnknownRefusal}}},
		{"no words for a budget's refusal", strings.Replace(valid, `"v":1`, `"v":1,"words":{"budget.values":""}`, 1),
			profileScope, strict.Errors{{Path: `$.words["budget.values"]`, Problem: gate.BadWords}}},
		{"a budget's refusal in words that end as a rule does", strings.Replace(valid, `"v":1`,
			`"v":1,"words":{"budget.reads":"slow down [budget.reads retry=5]"}`, 1), profileScope,
			strict.Errors{{Path: `$.words["budget.reads"]`, Problem: gate.BadWords}}},
		{"six faults, each with its path", `{"v":2,"read":[{"kinds":[1],"who":"author"},{"kinds":[],"who":"anyone"}],` +
			`"write":[{"who":"anyone","attest":"log"}],"moderators":"@lists/moderators","words":{"read.none":""},` +
			`"budget":{"readsPerNetwork":{"count":60}}}`,
			profileScope, strict.Errors{
				{Path: "$.v", Problem: gate.UnsupportedVersion},
				{Path: "$.read[0].who", Problem: gate.NotAReadWho},
				{Path: "$.read[1].kinds", Problem: gate.EmptyKinds},
				{Path: "$.write[0].attest", Problem: gate.NoApps},
				{Path: `$.words["read.none"]`, Problem: gate.BadWords},
				{Path: "$.budget.readsPerNetwork.per", Problem: budget.NoTimeToRefill},
			}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			profile, err := gate.ParseProfile([]byte(test.profile), test.scope)
			var got strict.Errors
			if !errors.As(err, &got) {
				t.Fatalf("ParseProfile = %+v, %v; want refusals %v", profile, err, test.want)
			}
			if !reflect.DeepEqual(got, test.want) {
				t.Errorf("ParseProfile refused\n%v\nwant\n%v", got, test.want)
			}
			if !reflect.DeepEqual(profile, gate.Profile{}) {
				t.Errorf("ParseProfile gave %+v with its refusals; want the zero Profile", profile)
			}
		})
	}
}

func TestProfileReason(t *testing.T) {
	mailbox, err := gate.ParseProfile(golden(t, "mailbox.json"), profileScope)
	if err != nil {
		t.Fatalf("ParseProfile: %v", err)
	}
	listings, err := gate.ParseProfile(golden(t, "listings.json"), profileScope)
	if err != nil {
		t.Fatalf("ParseProfile: %v", err)
	}
	tests := []struct {
		name    string
		profile gate.Profile
		refusal gate.Refusal
		want    string // as the gate sends it
	}{
		{"in the profile's words, with no rule", mailbox, gate.ReadNeedsLogin, "auth-required: sign in to read"},
		{"in the package's words, with no rule", mailbox, gate.ReadNeedsRecipient,
			"restricted: these events are read by their recipient (#p)"},
		{"in the package's words, naming its rule", listings, gate.WriteNeedsAttestation,
			"auth-required: log in with an attestation to publish [write.attest]"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := test.profile.Reason(test.refusal).String(); got != test.want {
				t.Errorf("Reason = %q; want %q", got, test.want)
			}
		})
	}
}

// A budget's decision is sent under the profile as its rules' refusals are: in the profile's words, or else package
// budget's; naming its rule, and for a pace its wait as the retry, when the profile's refusals name their rules; and
// with neither when they don't, the text a relay sent before it named its rules, which reads back as it is.
func TestProfileBudgetReason(t *testing.T) {
	mailbox, err := gate.ParseProfile(golden(t, "mailbox.json"), profileScope)
	if err != nil {
		t.Fatalf("ParseProfile: %v", err)
	}
	listings, err := gate.ParseProfile(golden(t, "listings.json"), profileScope)
	if err != nil {
		t.Fatalf("ParseProfile: %v", err)
	}
	quiet, err := gate.ParseProfile([]byte(`{"v":1,"read":[{"who":"anyone"}],"write":[{"who":"anyone"}],`+
		`"reasons":{"ruleRefs":false},"words":{"budget.reads":"slow down"},`+
		`"budget":{"readsPerNetwork":{"count":60,"per":"20s"}}}`), profileScope)
	if err != nil {
		t.Fatalf("ParseProfile: %v", err)
	}
	tooWide := budget.Decision{Refusal: budget.TooManyValues}
	tooFast := budget.Decision{Refusal: budget.ReadsTooFast, Retry: 90 * time.Second}
	tests := []struct {
		name     string
		profile  gate.Profile
		decision budget.Decision
		want     string // as the gate sends it
	}{
		{"in the profile's words, naming its rule", listings, tooWide,
			"restricted: split a long list over several filters [budget.values]"},
		{"a pace in the budget's words, naming its rule and retry", listings, tooFast,
			"rate-limited: reading too fast from this network [budget.reads retry=90]"},
		{"in the budget's words, with no rule", mailbox, tooWide, "restricted: too many values in one filter"},
		{"a pace in the budget's words, with no rule or retry", mailbox, tooFast,
			"rate-limited: reading too fast from this network"},
		{"a pace in the profile's words, with no rule or retry", quiet, tooFast, "rate-limited: slow down"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			reason := test.profile.BudgetReason(test.decision)
			if got := reason.String(); got != test.want {
				t.Errorf("BudgetReason = %q; want %q", got, test.want)
			}
			if err := reason.Validate(); err != nil {
				t.Errorf("BudgetReason doesn't read back: %v", err)
			}
		})
	}
	t.Run("a decision that refuses nothing", func(t *testing.T) {
		for _, profile := range []gate.Profile{mailbox, listings} {
			if got := profile.BudgetReason(budget.Decision{}); got != (nostr.Reason{}) {
				t.Errorf("BudgetReason = %+v; want none", got)
			}
		}
	})
}
