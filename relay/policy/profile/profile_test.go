package profile_test

import (
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
)

// trace records, in order, the checks of the test rules.
type trace struct {
	checks []string
}

// note is a test rule: it records each check, and answers as its options say.
type note struct {
	id, answer, words string
	trace             *trace
}

func (n note) ID() string {
	return n.id
}

func (n note) Check(policy.Input, policy.Facts) (policy.Verdict, bool) {
	n.trace.checks = append(n.trace.checks, n.id)
	switch n.answer {
	case "refuse":
		return policy.Verdict{Action: policy.Reject,
			Reason: nostr.Reason{Code: nostr.CodeBlocked, Words: n.words, Rule: n.id}}, true
	case "hold":
		return policy.Verdict{Action: policy.Hold,
			Reason: nostr.Reason{Code: nostr.CodeRestricted, Words: policy.DefaultHeldWords, Rule: "hold." + n.id}}, true
	case "panic":
		panic("broken")
	}
	return policy.Verdict{}, false
}

// noteOptions are a note's options, as a profile gives them.
type noteOptions struct {
	ID     string     `json:"id"`
	Answer string     `json:"answer"`
	Words  config.Ref `json:"words"`
}

// registry registers the test rules, recording into t: "note", which its options describe, and "count", which says
// nothing and takes a limit.
func registry(t *trace) *profile.Registry {
	var r profile.Registry
	r.Add("note", func(o *profile.Options) policy.Rule {
		var options noteOptions
		if !o.Decode(&options) {
			return nil
		}
		made := note{id: options.ID, answer: options.Answer, words: "refused", trace: t}
		if options.Words != (config.Ref{}) {
			found, isFound := o.Reference("$.words", options.Words)
			if !isFound {
				return nil
			}
			made.words = strings.TrimSuffix(string(found.Data), "\n")
			if found.Set != "" {
				made.words = found.Values[0]
			}
		}
		return made
	})
	r.Add("count", func(o *profile.Options) policy.Rule {
		var options struct {
			Limit int `json:"limit"`
		}
		if !o.Decode(&options) {
			return nil
		}
		return note{id: "count", trace: t}
	})
	return &r
}

// facts is a fake that knows nothing.
type facts struct{}

func (facts) FirstSeen(string) (time.Time, bool)                { return time.Time{}, false }
func (facts) Live(string, string) int                           { return 0 }
func (facts) Address(nostr.Address) (policy.AddressFacts, bool) { return policy.AddressFacts{}, false }
func (facts) Held(string) (nostr.Reason, bool)                  { return nostr.Reason{}, false }
func (facts) Bans() *bans.List                                  { return bans.Parse(nil) }

func TestGoldenProfiles(t *testing.T) {
	tests := []struct {
		file    string
		answer  string
		checked []string
	}{
		{"order.json", "", []string{"third", "first", "count", "second"}},
		{"answers.json", "blocked: not on this relay [named]", []string{"listed", "named"}},
		{"lists.json", "blocked: not by this relay", []string{"from-file"}},
		{"failure.json", "error: try again later [broken]", []string{"broken"}},
	}
	golden := os.DirFS("testdata/golden")
	for _, test := range tests {
		t.Run(test.file, func(t *testing.T) {
			var checks trace
			loaded, err := profile.Load(golden, test.file)
			if err != nil {
				t.Fatal(err)
			}
			c, err := profile.Build(loaded, profile.Deps{Rules: registry(&checks)})
			if err != nil {
				t.Fatal(err)
			}
			if got := c.Decide(policy.Input{}, facts{}); got.String() != test.answer {
				t.Errorf("answered %q, want %q", got.String(), test.answer)
			}
			if !slices.Equal(checks.checks, test.checked) {
				t.Errorf("checked %q, want %q, the profile's order", checks.checks, test.checked)
			}
		})
	}
}
