package shape_test

import (
	"errors"
	"maps"
	"slices"
	"strconv"
	"strings"
	"testing"
	"testing/fstest"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/policy/shape"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// now is the time the relay decides at in every test, on the test's clock, never the system's: a whole second.
var now = time.Unix(1_700_000_000, 0).UTC()

// build builds a profile with the package's rules: rules are its entries, each as JSON, and its reasons give rule
// references when refs is true. files are list files beside it.
func build(refs bool, files fstest.MapFS, rules ...string) (*chain.Chain, error) {
	text := `{"v": 1, "reasons": {"ruleRefs": ` + strconv.FormatBool(refs) + `}, "rules": [` +
		strings.Join(rules, ", ") + `]}`
	return buildProfile(text, files)
}

// buildProfile builds the profile text, whole, with the package's rules, beside files.
func buildProfile(text string, files fstest.MapFS) (*chain.Chain, error) {
	fsys := fstest.MapFS{"profile.json": {Data: []byte(text)}}
	maps.Copy(fsys, files)
	loaded, err := profile.Load(fsys, "profile.json")
	if err != nil {
		return nil, err
	}
	var registry profile.Registry
	shape.Register(&registry)
	return profile.Build(loaded, profile.Deps{Rules: &registry})
}

// built is the chain build makes, failing t when it refuses the profile.
func built(t *testing.T, refs bool, rules ...string) *chain.Chain {
	t.Helper()
	c, err := build(refs, nil, rules...)
	if err != nil {
		t.Fatalf("the profile didn't build: %v", err)
	}
	return c
}

// answer is c's answer to event, as one sender sends it and the relay decides at the time given: the reason's text
// as its sender reads it, empty for an acceptance.
func answer(c *chain.Chain, event nostr.Event, at time.Time) string {
	in := policytest.NewSender("alice").Input(event, at)
	return c.Decide(in, &policytest.Facts{}).Verdict.String()
}

// refusals are the faults Build finds in a profile of rules, each as strict gives it: "path: problem".
func refusals(t *testing.T, files fstest.MapFS, rules ...string) []string {
	t.Helper()
	_, err := build(true, files, rules...)
	found, isErrors := errors.AsType[strict.Errors](err)
	if !isErrors {
		t.Fatalf("built with no refusal, or failed otherwise: %v", err)
	}
	var lines []string
	for _, refusal := range found {
		lines = append(lines, refusal.Error())
	}
	return lines
}

// checkRefusals checks that a profile of rules is refused with exactly want, in order.
func checkRefusals(t *testing.T, files fstest.MapFS, want []string, rules ...string) {
	t.Helper()
	if got := refusals(t, files, rules...); !slices.Equal(got, want) {
		t.Errorf("refused with\n  %s\nwant\n  %s", strings.Join(got, "\n  "), strings.Join(want, "\n  "))
	}
}
