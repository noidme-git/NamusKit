package notices_test

import (
	"encoding/json"
	"errors"
	"reflect"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/notices"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// updateInput is a ticket's update as the kit's coding is given it: the operator's key that writes it and the
// reporter's it goes to, the text the reporter reads, the ticket and its state, the update's date, and its due date,
// record digest and decision when it has them. Times are seconds since 1970.
type updateInput struct {
	Author    string          `json:"author"`
	Date      int64           `json:"date"`
	Decision  *updateDecision `json:"decision"`
	Digest    *string         `json:"digest"`
	Due       *int64          `json:"due"`
	Recipient string          `json:"recipient"`
	State     string          `json:"state"`
	Text      string          `json:"text"`
	Ticket    string          `json:"ticket"`
}

// updateDecision is a decision an update tells of: its outcome, when it was made, whether no person made it, its
// reasons, and its appeal when it has one.
type updateDecision struct {
	Appeal    *updateAppeal  `json:"appeal"`
	Automated bool           `json:"automated"`
	Decided   int64          `json:"decided"`
	Outcome   string         `json:"outcome"`
	Reasons   []updateReason `json:"reasons"`
}

// updateReason is one of a decision's reasons, with its details when it has some.
type updateReason struct {
	Details *string `json:"details"`
	ID      string  `json:"id"`
	Title   string  `json:"title"`
}

// updateAppeal is where an appeal stands, with its deadline and route when it has them.
type updateAppeal struct {
	Route *string `json:"route"`
	State string  `json:"state"`
	Until *int64  `json:"until"`
}

// updateExpect is the private chat message the kit's coding writes for the update: a rumor, with its ID.
type updateExpect struct {
	Rumor json.RawMessage `json:"rumor"`
}

// orEmpty is the text text points to, or empty for none.
func orEmpty(text *string) string {
	if text == nil {
		return ""
	}
	return *text
}

// orZero is the time seconds points to, or the zero time for none.
func orZero(seconds *int64) time.Time {
	if seconds == nil {
		return time.Time{}
	}
	return time.Unix(*seconds, 0).UTC()
}

// ticketUpdateOf is the update input gives, as a TicketUpdate holds it, failing t when its ticket isn't a number.
func ticketUpdateOf(t *testing.T, input updateInput) notices.TicketUpdate {
	t.Helper()
	number, err := cases.ParseTicketNumber(input.Ticket)
	if err != nil {
		t.Fatalf("its ticket %q: %v", input.Ticket, err)
	}
	update := notices.TicketUpdate{Ticket: number, State: cases.TicketState(input.State),
		Date: time.Unix(input.Date, 0).UTC(), Due: orZero(input.Due), Digest: orEmpty(input.Digest)}
	if d := input.Decision; d != nil {
		decision := &notices.Decision{Outcome: d.Outcome, Decided: time.Unix(d.Decided, 0).UTC(),
			Automated: d.Automated}
		for _, reason := range d.Reasons {
			decision.Reasons = append(decision.Reasons, notices.Reason{ID: reason.ID, Title: reason.Title,
				Details: orEmpty(reason.Details)})
		}
		if a := d.Appeal; a != nil {
			decision.Appeal = &notices.Appeal{State: a.State, Until: orZero(a.Until), Route: orEmpty(a.Route)}
		}
		update.Decision = decision
	}
	return update
}

// A ticket's update is the very message the kit's coding writes: from the operator's key to the reporter's, dated as
// the update, with the reporter's text, and the tags in the kit's order, so a reporter's device reads each update a
// relay sends as the operator meant it, in every state, with every part of a decision and of its appeal. The kit has
// written the area, so a run without it fails.
func TestTicketUpdateVectors(t *testing.T) {
	vectors.Require(t, "ticket-updates").Run(t, func(t *testing.T, c vectors.Case) {
		var input updateInput
		var expect updateExpect
		c.Decode(t, &input, &expect)
		want, err := nostr.ParseRumor(expect.Rumor)
		if err != nil {
			t.Fatalf("its rumor doesn't read as an unsigned event with its own ID: %v", err)
		}
		rumor := ticketUpdateOf(t, input).Rumor(input.Recipient, input.Text)
		if rumor.PubKey != "" || rumor.ID != "" || rumor.Sig != "" {
			t.Fatalf("Rumor gave the key %q, the ID %q and the signature %q; want none, which the mailbox sets",
				rumor.PubKey, rumor.ID, rumor.Sig)
		}
		if !reflect.DeepEqual(rumor.Tags, want.Tags) {
			t.Fatalf("Rumor's tags are %q; the kit's are %q", rumor.Tags, want.Tags)
		}
		rumor.PubKey = input.Author
		if rumor.ID = rumor.ComputeID(); rumor.ID != want.ID {
			t.Fatalf("Rumor gave kind %d at %d with the text %q, the ID %s; the kit's is kind %d at %d with %q, %s",
				rumor.Kind, rumor.CreatedAt, rumor.Content, rumor.ID, want.Kind, want.CreatedAt, want.Content, want.ID)
		}
	})
}

// labelsInput is an event the kit reads labels from: a label event (NIP-32, kind 1985), or another that labels
// itself or carries a content warning (NIP-36), each signed.
type labelsInput struct {
	Event json.RawMessage `json:"event"`
}

// labelsExpect is what the kit reads: a label event's labels, the targets it labels, its comment and the tags it
// doesn't read as any of them; or the error it refuses a label event with; or another event's own labels and its
// content warning.
type labelsExpect struct {
	Comment        *string          `json:"comment"`
	ContentWarning *json.RawMessage `json:"contentWarning"`
	Labels         []kitLabel       `json:"labels"`
	Refused        string           `json:"refused"`
	SelfLabels     []kitLabel       `json:"selfLabels"`
	Tags           [][]string       `json:"tags"`
	Targets        []kitLabelTarget `json:"targets"`
}

// kitLabel is a label as the kit reads it: its word, in its namespace.
type kitLabel struct {
	Namespace string `json:"namespace"`
	Value     string `json:"value"`
}

// kitLabelTarget is what a label event labels, as the kit names it: an event, a person, an address, a relay or a
// topic, by its value.
type kitLabelTarget struct {
	Type  string `json:"type"`
	Value string `json:"value"`
}

// coarseWords are the words of the operator's public labels, the only ones it writes (plans.Label).
var coarseWords = []plans.Label{plans.LabelRemoved, plans.LabelHeld, plans.LabelWarning}

// targetTypes are the kit's names for what a label step names, by the tag that names each.
var targetTypes = map[string]string{"e": "event", "a": "address", "p": "person"}

// labelStep is a step of kind on word in namespace, naming targets: each a tag's name and value, of e, a or p.
func labelStep(kind plans.Kind, word plans.Label, namespace string, targets ...[]string) plans.Step {
	step := plans.Step{Kind: kind, Label: word, Namespace: namespace}
	for _, target := range targets {
		switch target[0] {
		case "e":
			step.Events = append(step.Events, target[1])
		case "a":
			step.Addresses = append(step.Addresses, target[1])
		case "p":
			step.Keys = append(step.Keys, target[1])
		}
	}
	return step
}

// has reports whether event has tag, exactly.
func has(event nostr.Event, tag ...string) bool {
	return slices.ContainsFunc(event.Tags, func(got []string) bool { return slices.Equal(got, tag) })
}

// sortedTags are tags in order, as a set of tags compares.
func sortedTags(tags [][]string) [][]string {
	sorted := slices.Clone(tags)
	slices.SortFunc(sorted, func(a, b []string) int { return slices.Compare(a, b) })
	return sorted
}

// The operator's labels agree with the kit's reading of labels, in its coarse words only. Unlabel withdraws an event
// for a step only when the kit reads it as a label of the step's word, in its namespace, on what the step names: never
// an event of another kind, whatever it labels itself with, nor one the kit refuses. It withdraws each label of a
// coarse word the kit reads on an event, an address or a person, written as Label writes one, in a namespace the
// event declares. Label writes no word but the coarse ones, and no label that names nothing, which the kit refuses;
// and for a label event that's one coarse word on events, addresses and persons alone, as the operator writes one, it
// writes that very event's tags. Each event comes signed by the key whose labels the operator's are, at its own date.
// The kit has written the area, so a run without it fails.
func TestLabelsVectors(t *testing.T) {
	moderator := nostrtest.NewSigner("vector moderator")
	vectors.Require(t, "labels").Run(t, func(t *testing.T, c vectors.Case) {
		var input labelsInput
		var expect labelsExpect
		c.Decode(t, &input, &expect)
		event, err := nostr.ParseEvent(input.Event)
		if err != nil {
			t.Fatalf("its event doesn't read as a signed event: %v", err)
		}
		if err := event.Verify(); err != nil {
			t.Fatalf("its event doesn't verify: %v", err)
		}
		if event.PubKey != moderator.PublicKey() {
			t.Fatalf("its event is by %s; the test's operator is %s", event.PubKey, moderator.PublicKey())
		}
		at := time.Unix(event.CreatedAt, 0).UTC()
		withdraws := func(step plans.Step) bool {
			t.Helper()
			_, withdrawn, err := notices.Unlabel(t.Context(), moderator, step, []nostr.Event{event}, at)
			if err != nil {
				t.Fatalf("Unlabel(%+v): %v", step, err)
			}
			return withdrawn
		}
		isLabelEvent := expect.Labels != nil && expect.Refused == ""
		checkWithdrawsOnlyWhatTheKitReads(t, event, expect, isLabelEvent, withdraws)
		switch {
		case expect.Refused != "":
			step := labelStep(plans.KindLabel, plans.LabelHeld, namespace)
			if _, err := notices.Label(t.Context(), moderator, step, at); !errors.Is(err, notices.ErrLabel) {
				t.Errorf("Label of a step that names nothing = %v; the kit refuses such a label, so want %v", err,
					notices.ErrLabel)
			}
		case isLabelEvent:
			checkLabelsTheKitReads(t, event, expect, moderator, at, withdraws)
		case expect.SelfLabels == nil:
			t.Fatal("the kit reads neither a label event, nor a refusal, nor an event's own labels")
		}
	})
}

// checkWithdrawsOnlyWhatTheKitReads checks that withdraws, Unlabel of the event for a step, is true for no step of a
// coarse word, in a namespace the event declares or the kit reads, on one of what the event's tags name or the event
// itself, unless the event is a label event the kit reads as a label of that word in that namespace on it. A step
// package plans refuses, as one naming a value that isn't an ID, Unlabel takes none of.
func checkWithdrawsOnlyWhatTheKitReads(t *testing.T, event nostr.Event, expect labelsExpect, isLabelEvent bool,
	withdraws func(plans.Step) bool) {
	t.Helper()
	var namespaces []string
	for _, tag := range event.Tags {
		if len(tag) == 2 && tag[0] == "L" {
			namespaces = append(namespaces, tag[1])
		}
	}
	for _, label := range slices.Concat(expect.Labels, expect.SelfLabels) {
		namespaces = append(namespaces, label.Namespace)
	}
	slices.Sort(namespaces)
	namespaces = slices.Compact(namespaces)
	targets := [][]string{{"e", event.ID}}
	for _, tag := range event.Tags {
		if len(tag) >= 2 && targetTypes[tag[0]] != "" && !slices.ContainsFunc(targets, func(target []string) bool {
			return slices.Equal(target, tag[:2])
		}) {
			targets = append(targets, tag[:2])
		}
	}
	for _, word := range coarseWords {
		for _, space := range namespaces {
			for _, target := range targets {
				step := labelStep(plans.KindUnlabel, word, space, target)
				if _, err := step.MarshalJSON(); err != nil {
					continue
				}
				reads := isLabelEvent && slices.Contains(expect.Labels, kitLabel{space, string(word)}) &&
					slices.Contains(expect.Targets, kitLabelTarget{targetTypes[target[0]], target[1]})
				if !reads && withdraws(step) {
					t.Errorf("Unlabel withdraws the event for %s in %s on %q, which the kit doesn't read it as", word,
						space, target)
				}
			}
		}
	}
}

// checkLabelsTheKitReads checks a label event the kit reads: Unlabel withdraws it for each coarse label on each
// event, address and person the kit reads, when it's written as Label writes one; Label refuses a step of each other
// word; and when the event is one coarse label on events, addresses and persons alone, as the operator writes one,
// Label writes its tags.
func checkLabelsTheKitReads(t *testing.T, event nostr.Event, expect labelsExpect, moderator nostr.Signer,
	at time.Time, withdraws func(plans.Step) bool) {
	t.Helper()
	var named [][]string
	for _, target := range expect.Targets {
		for name, kind := range targetTypes {
			if kind == target.Type && has(event, name, target.Value) {
				named = append(named, []string{name, target.Value})
			}
		}
	}
	for _, label := range expect.Labels {
		word := plans.Label(label.Value)
		if !slices.Contains(coarseWords, word) {
			step := labelStep(plans.KindLabel, word, label.Namespace, []string{"e", event.ID})
			if _, err := notices.Label(t.Context(), moderator, step, at); !errors.Is(err, notices.ErrLabel) {
				t.Errorf("Label of the word %q = %v; the operator's labels are coarse, so want %v", word, err,
					notices.ErrLabel)
			}
			continue
		}
		if !has(event, "L", label.Namespace) || !has(event, "l", label.Value, label.Namespace) {
			continue
		}
		for _, target := range named {
			if !withdraws(labelStep(plans.KindUnlabel, word, label.Namespace, target)) {
				t.Errorf("Unlabel doesn't withdraw the event for %s in %s on %q, which the kit reads it as", word,
					label.Namespace, target)
			}
		}
	}
	if len(expect.Labels) != 1 {
		return
	}
	only := expect.Labels[0]
	asTheOperatorWrites := slices.Contains(coarseWords, plans.Label(only.Value)) && orEmpty(expect.Comment) == "" &&
		len(expect.Tags) == 0 && len(named) == len(expect.Targets) && len(event.Tags) == 2+len(named) &&
		has(event, "L", only.Namespace) && has(event, "l", only.Value, only.Namespace)
	if !asTheOperatorWrites {
		return
	}
	step := labelStep(plans.KindLabel, plans.Label(only.Value), only.Namespace, named...)
	written, err := notices.Label(t.Context(), moderator, step, at)
	if err != nil {
		t.Fatalf("Label(%+v): %v", step, err)
	}
	if !reflect.DeepEqual(sortedTags(written.Tags), sortedTags(event.Tags)) || written.Kind != event.Kind ||
		written.Content != event.Content || written.Verify() != nil {
		t.Errorf("Label wrote kind %d with the tags %q and the comment %q; the kit reads kind %d with %q and %q as "+
			"the same label", written.Kind, written.Tags, written.Content, event.Kind, event.Tags, event.Content)
	}
}
