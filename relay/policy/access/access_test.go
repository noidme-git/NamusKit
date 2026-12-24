package access_test

import (
	"errors"
	"slices"
	"strconv"
	"strings"
	"testing"
	"testing/fstest"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/access"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The tests drive the package through its one seam, as a relay does: a profile names its rules, Register makes them,
// profile.Build makes the chain, and the chain decides.

// profileFile is the profile's path in the test's file system; list files sit beside it.
const profileFile = "relay/profile.json"

// step is one rule of a test profile: its name, and its options as JSON.
type step struct {
	rule, options string
}

// build builds the profile that runs steps in order, answering with rule references when ruleRefs is on, with files
// beside it, by their names in the profile's folder.
func build(ruleRefs bool, files map[string]string, steps ...step) (*chain.Chain, error) {
	rules := make([]string, len(steps))
	for index, s := range steps {
		rules[index] = `{"rule":"` + s.rule + `","options":` + s.options + `}`
	}
	document := `{"v":1,"reasons":{"ruleRefs":` + strconv.FormatBool(ruleRefs) + `},"rules":[` +
		strings.Join(rules, ",") + `]}`
	fsys := fstest.MapFS{profileFile: {Data: []byte(document)}}
	for name, data := range files {
		fsys["relay/"+name] = &fstest.MapFile{Data: []byte(data)}
	}
	p, err := profile.Load(fsys, profileFile)
	if err != nil {
		return nil, err
	}
	var r profile.Registry
	access.Register(&r)
	return profile.Build(p, profile.Deps{Rules: &r})
}

// chainOf is the chain of the profile that runs steps, with rule references on, failing the test when it doesn't
// build.
func chainOf(t *testing.T, files map[string]string, steps ...step) *chain.Chain {
	t.Helper()
	c, err := build(true, files, steps...)
	if err != nil {
		t.Fatalf("building the profile: %v", err)
	}
	return c
}

// refusals are what building the profile of one rule refuses, failing the test when it builds.
func refusals(t *testing.T, files map[string]string, rule, options string) strict.Errors {
	t.Helper()
	_, err := build(true, files, step{rule, options})
	refused, isRefusal := errors.AsType[strict.Errors](err)
	if !isRefusal {
		t.Fatalf("building the profile: got %v, want its refusals", err)
	}
	return refused
}

// checkRefusals runs a table of options a rule's constructor refuses, each with the refusals expected.
func checkRefusals(t *testing.T, rule string, files map[string]string, tests []refusalTest) {
	t.Helper()
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := refusals(t, files, rule, test.options); !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", got, test.want)
			}
		})
	}
}

// refusalTest is options a rule's constructor refuses, and its refusals.
type refusalTest struct {
	name    string
	options string
	want    strict.Errors
}

// Keys of the people in the tests, as 64 lowercase hex digits.
var (
	alice = strings.Repeat("a1", 32)
	bob   = strings.Repeat("b2", 32)
	carol = strings.Repeat("c3", 32)
)

// noon is when the tests' events are decided, unless a test says otherwise.
var noon = time.Date(2026, 12, 1, 12, 0, 0, 0, time.UTC)

// event is an event by alice of kind, with id and tags, dated an hour before noon. The rules read an event's fields
// as they are: the relay checks its ID and signature before its write policy runs.
func event(kind nostr.Kind, id string, tags ...[]string) nostr.Event {
	return nostr.Event{ID: id, PubKey: alice, CreatedAt: noon.Add(-time.Hour).Unix(), Kind: kind, Tags: tags,
		Sig: strings.Repeat("0", 128)}
}

// by is ev by author.
func by(author string, ev nostr.Event) nostr.Event {
	ev.PubKey = author
	return ev
}

// input is ev as a client on network sends it, received and decided at now.
func input(ev nostr.Event, network string, now time.Time) policy.Input {
	return policy.Input{Event: ev, Source: policy.Source{Type: policy.SourceIPv4, Network: network}, Received: now,
		Now: now}
}

// answer is what c answers in's sender, reading f: "" for an acceptance.
func answer(c *chain.Chain, in policy.Input, f policy.Facts) string {
	return c.Decide(in, f).String()
}
