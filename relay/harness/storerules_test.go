package harness

import (
	"fmt"
	"maps"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// The store rules. The kit's store-rules vectors (relay-vectors/store-rules.json) give what a relay keeps of the
// events it's sent, and how it answers each, as NIP-01, NIP-09 and NIP-40 say and the kit's in-memory relay does: a
// case sends signed events to a relay, each on the relay's date, then reads every event the relay serves at a later
// date. Each store case the facts file records strfry's outcome of is held to the vectors' case of that name here, so
// the kit's in-memory relay and strfry can't disagree unseen.

// storeStep is one event a store case sends: the relay's date as it arrives, in seconds since 1970, and the event.
type storeStep struct {
	Event      nostr.Event `json:"event"`
	ReceivedAt int64       `json:"receivedAt"`
}

// storeInput is a store case's input: the events it sends, in order, and the date it reads the relay at.
type storeInput struct {
	Steps  []storeStep `json:"steps"`
	ReadAt int64       `json:"readAt"`
}

// storeAnswer is a relay's answer to one event: whether it says OK, and its message.
type storeAnswer struct {
	Accepted bool   `json:"accepted"`
	Message  string `json:"message"`
}

// storeExpect is what the kit's relay makes of a store case: its answer to each event, in order, and the IDs of the
// events it serves at the case's date, newest first and, of one date, the lowest ID first.
type storeExpect struct {
	Answers []storeAnswer `json:"answers"`
	Stored  []string      `json:"stored"`
}

// storeCase is one case of the store-rules vectors.
type storeCase struct {
	input  storeInput
	expect storeExpect
}

// storeCases reads the store-rules vectors, by case, failing the test where the repository's vectors don't hold them.
func storeCases(t *testing.T) map[string]storeCase {
	t.Helper()
	cases := map[string]storeCase{}
	for _, c := range vectors.Require(t, "store-rules").Cases {
		var read storeCase
		c.Decode(t, &read.input, &read.expect)
		cases[c.Name] = read
	}
	return cases
}

// steps gives, for each ID, the index of the first of the case's steps that sent its event; or an error for an ID
// none of them sent.
func (c storeCase) steps(ids []string) ([]int, error) {
	found := make([]int, 0, len(ids))
	for _, id := range ids {
		step := slices.IndexFunc(c.input.Steps, func(s storeStep) bool { return s.Event.ID == id })
		if step < 0 {
			return nil, fmt.Errorf("an event no step sent is served")
		}
		found = append(found, step)
	}
	return found, nil
}

// outcome is what the vectors expect of the case, as a store outcome.
func (c storeCase) outcome() (storeOutcome, error) {
	stored, err := c.steps(c.expect.Stored)
	if err != nil {
		return storeOutcome{}, err
	}
	return storeOutcome{answers: c.expect.Answers, stored: stored}, nil
}

// isModelled reports whether followtest's fake models the case: none of its steps sends a deletion, or an event with
// an expiration tag, as the fake keeps neither.
func (c storeCase) isModelled() bool {
	return !c.expires() && !slices.ContainsFunc(c.input.Steps, func(s storeStep) bool {
		return s.Event.Kind == deletion
	})
}

// expires reports whether one of the case's steps sends an event with an expiration tag.
func (c storeCase) expires() bool {
	return slices.ContainsFunc(c.input.Steps, func(s storeStep) bool {
		_, expires, err := s.Event.Expiration()
		return expires || err != nil
	})
}

// vectorProblems holds each store case recorded to the vectors' case of that name, and gives each difference: a case
// the vectors don't hold, another number of steps, another answer to a step, or other steps served, or the same in
// another order.
func vectorProblems(recorded recordedFacts, cases map[string]storeCase) []string {
	var problems []string
	for _, name := range slices.Sorted(maps.Keys(recorded.stores)) {
		strfry := recorded.stores[name]
		c, held := cases[name]
		if !held {
			problems = append(problems, name+": the vectors hold no such case")
			continue
		}
		kit, err := c.outcome()
		if err != nil {
			problems = append(problems, fmt.Sprintf("%s: the vectors: %v", name, err))
			continue
		}
		if len(strfry.answers) != len(kit.answers) {
			problems = append(problems, fmt.Sprintf("%s: strfry answered %d steps, and the case has %d", name,
				len(strfry.answers), len(kit.answers)))
			continue
		}
		for step, answer := range strfry.answers {
			if answer != kit.answers[step] {
				problems = append(problems, fmt.Sprintf("%s: step %d: strfry answered %+v, and the vectors %+v", name,
					step, answer, kit.answers[step]))
			}
		}
		if !slices.Equal(strfry.stored, kit.stored) {
			problems = append(problems, fmt.Sprintf("%s: strfry serves steps %v, and the vectors %v", name,
				strfry.stored, kit.stored))
		}
	}
	return problems
}

func TestTheVectorsAgreeWithEachRecordedFact(t *testing.T) {
	if problems := vectorProblems(readFactsFile(t), storeCases(t)); len(problems) > 0 {
		t.Errorf("what strfry was recorded doing contradicts the kit's store-rules vectors, which its in-memory relay "+
			"follows:\n%s", strings.Join(problems, "\n"))
	}
}

func TestEveryStoreFactNamesCasesTheVectorsHold(t *testing.T) {
	cases := storeCases(t)
	for _, f := range pinnedFacts() {
		for _, name := range f.cases {
			if _, held := cases[name]; !held {
				t.Errorf("%s records strfry's outcome of %s, which the store-rules vectors don't hold", f.id, name)
			}
		}
	}
}

func TestVectorProblemsNamesEachCaseStrfryContradicts(t *testing.T) {
	cases := storeCases(t)
	agreeing := func(name string) storeOutcome {
		outcome, err := cases[name].outcome()
		if err != nil {
			t.Fatal(err)
		}
		outcome.answers, outcome.stored = slices.Clone(outcome.answers), slices.Clone(outcome.stored)
		return outcome
	}
	every := map[string]storeOutcome{}
	for _, f := range pinnedFacts() {
		for _, name := range f.cases {
			every[name] = agreeing(name)
		}
	}
	const refused = "replaceable-refuses-an-older-version-after-a-newer-one"
	otherWords := agreeing(refused)
	otherWords.answers[1].Message = "blocked: an older version"
	taken := agreeing("an-expired-event-is-refused")
	taken.answers[0] = storeAnswer{Accepted: true}
	gone := agreeing("an-expired-event-stays-kept")
	gone.stored = []int{}
	reordered := agreeing("addressable-keeps-the-newest-of-each-address")
	slices.Reverse(reordered.stored)
	fewer := agreeing("a-deletion-by-address-takes-the-versions-up-to-its-date")
	fewer.answers = fewer.answers[:2]
	tests := []struct {
		name   string
		stores map[string]storeOutcome
		want   []string
	}{
		{"none recorded", nil, nil},
		{"every case recorded as the vectors have it", every, nil},
		{"other words for a refusal", map[string]storeOutcome{refused: otherWords}, []string{refused + ": step 1: " +
			"strfry answered {Accepted:false Message:blocked: an older version}, and the vectors " +
			"{Accepted:false Message:replaced: have newer event}"}},
		{"an expired event taken", map[string]storeOutcome{"an-expired-event-is-refused": taken}, []string{
			"an-expired-event-is-refused: step 0: strfry answered {Accepted:true Message:}, and the vectors " +
				"{Accepted:false Message:invalid: event expired}"}},
		{"an expired event served no more", map[string]storeOutcome{"an-expired-event-stays-kept": gone},
			[]string{"an-expired-event-stays-kept: strfry serves steps [], and the vectors [0]"}},
		{"the events served in another order", map[string]storeOutcome{
			"addressable-keeps-the-newest-of-each-address": reordered}, []string{fmt.Sprintf(
			"addressable-keeps-the-newest-of-each-address: strfry serves steps %v, and the vectors %v",
			reordered.stored, every["addressable-keeps-the-newest-of-each-address"].stored)}},
		{"another number of steps", map[string]storeOutcome{
			"a-deletion-by-address-takes-the-versions-up-to-its-date": fewer}, []string{
			"a-deletion-by-address-takes-the-versions-up-to-its-date: strfry answered 2 steps, and the case has 5"}},
		{"a case the vectors don't hold", map[string]storeOutcome{"a-case-of-another-kit": gone},
			[]string{"a-case-of-another-kit: the vectors hold no such case"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got := vectorProblems(recordedFacts{stores: test.stores}, cases)
			if !slices.Equal(got, test.want) {
				t.Errorf("got %q\nwant %q", got, test.want)
			}
		})
	}
}
