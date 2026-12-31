package content_test

import (
	"cmp"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"reflect"
	"regexp"
	"slices"
	"strings"
	"testing"
	"unicode/utf16"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/content"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// checkByOptions holds d, the decision about in of a chain that runs one content rule made from options, and the
// drafts it opened, to what Options' doc says they may be, apart from the code: accepted, when no entry of fields
// reads events of the kind; and otherwise accepted, held as unscreened, refused as metadata it can't read, or refused
// or held for a class an entry of on names, by its action, in its words, at a field both the kind's entry and it read.
// Only an accepted event has drafts, each one the spool takes, for a class an entry flags and at a field it reads, on
// its clock.
func checkByOptions(t *testing.T, options content.Options, in policy.Input, d chain.Decision,
	drafts []contract.TicketDraft) {
	t.Helper()
	id := cmp.Or(options.ID, "content")
	reads := slices.IndexFunc(options.Fields, func(each content.KindFields) bool {
		return slices.Contains(each.Kinds, in.Event.Kind)
	})
	answers, flags := map[string]bool{"accept": true}, map[string]bool{}
	if reads >= 0 {
		read := options.Fields[reads]
		fields := slices.Concat(read.Tags, read.Metadata)
		if read.Content {
			fields = append(fields, "content")
		}
		answers["hold restricted: held for review [hold."+id+".unscreened]"] = true
		answers["reject invalid: this text isn't allowed ["+id+".metadata@content]"] = len(read.Metadata) > 0
		for _, entry := range options.On {
			for _, class := range entry.Classes {
				answers["hold restricted: held for review [hold."+id+"."+class+"]"] = entry.Action == content.Hold
				for _, field := range fields {
					if len(entry.Fields) > 0 && !slices.Contains(entry.Fields, field) {
						continue
					}
					at := id + "." + class + "@" + field
					words := cmp.Or(entry.Words, "this text isn't allowed")
					answers["reject invalid: "+words+" ["+at+"]"] = entry.Action == content.Reject
					answers["shadowReject invalid: "+words+" ["+at+"]"] = entry.Action == content.Shadow
					flags[at+" "+entry.Clock] = entry.Action == content.Flag
				}
			}
		}
	}
	if !answers[answer(d)] {
		t.Errorf("answered %q, which its options don't give for kind %d", answer(d), in.Event.Kind)
	}
	for _, draft := range drafts {
		isAsked := flags[draft.ReasonID+"@"+draft.Field+" "+draft.Class]
		if d.Action != policy.Accept || !isAsked || draft.Subject.Value != in.Event.ID || draft.Validate() != nil {
			t.Errorf("answered %q and opened the draft %+v, which the spool refuses with %v; its options say %v", answer(d),
				draft, draft.Validate(), isAsked)
		}
	}
}

// checkTaken checks that options, which a rule was made from, are such as Options', KindFields' and ClassAction's docs
// take, apart from the code: some fields, each entry of some kinds a relay takes, no kind twice, and reading its
// events' content, tags or metadata, not content and metadata both, no field twice, each a field a reason names; and
// some actions, each for some classes, no class twice, each a name a reason gives and none of the rule's own, words
// that a client reads as they're meant on a reject alone, a clock a draft names on a flag and no other, and only
// fields the rule reads.
func checkTaken(t *testing.T, options content.Options) {
	t.Helper()
	field, name := regexp.MustCompile(`^[0-9a-z_-]+$`), regexp.MustCompile(`^[0-9a-z.-]+$`)
	isTaken := len(options.Fields) > 0 && len(options.On) > 0
	kinds, everyField, classes := map[nostr.Kind]bool{}, map[string]bool{}, map[string]bool{}
	for _, entry := range options.Fields {
		isTaken = isTaken && len(entry.Kinds) > 0 && !(entry.Content && len(entry.Metadata) > 0)
		for _, kind := range entry.Kinds {
			isTaken = isTaken && kind >= 0 && kind <= 65535 && !kinds[kind]
			kinds[kind] = true
		}
		read := map[string]bool{}
		if entry.Content {
			read["content"], everyField["content"] = true, true
		}
		for _, each := range slices.Concat(entry.Tags, entry.Metadata) {
			isTaken = isTaken && field.MatchString(each) && !read[each]
			read[each], everyField[each] = true, true
		}
		isTaken = isTaken && len(read) > 0
	}
	for _, entry := range options.On {
		isTaken = isTaken && len(entry.Classes) > 0 && (entry.Words == "" || entry.Action == content.Reject) &&
			(entry.Action == content.Flag) == name.MatchString(entry.Clock) && (entry.Clock == "" ||
			entry.Action == content.Flag)
		for _, class := range entry.Classes {
			isTaken = isTaken && name.MatchString(class) && !classes[class] && class != "metadata" && class != "unscreened"
			classes[class] = true
		}
		for _, each := range entry.Fields {
			isTaken = isTaken && everyField[each]
		}
		reason := nostr.Reason{Code: nostr.CodeInvalid, Words: cmp.Or(entry.Words, "refused"), Rule: "content.a", Field: "b"}
		read, err := nostr.ParseReason(reason.String())
		isTaken = isTaken && err == nil && read == reason
	}
	if !isTaken {
		t.Errorf("made a rule from options its doc refuses: %+v", options)
	}
}

// probes are a note, a listing and a profile with each text the unit tests' screen finds something in, in every field
// their rules read, and with one it finds nothing in; and a profile whose metadata isn't JSON.
func probes() []policy.Input {
	inputs := []policy.Input{alice.Input(metadata("not JSON"), noon)}
	for _, text := range []string{"call 1234 5678", "see https://example.com/zorb", "support", "a zorblat", "a quibbet",
		"a snorf", "a glimmet", "a lamp"} {
		for _, event := range []nostr.Event{note(text), listing("a", text, text, []string{"summary", text}),
			metadata(fmt.Sprintf(`{"name": %q, "display_name": %q, "about": %q}`, text, text, text))} {
			inputs = append(inputs, alice.Input(event, noon))
		}
	}
	return inputs
}

// FuzzOptions builds the rule with any options, with the keys testkit.PlantKeys plants in them, beside the unit
// tests' lists, and holds Register's constructor to its doc: a refusal within strict's bounds that repeats no key
// (testkit.CheckRefusal), each part of it under the options when they're one JSON value, the same each time, and no
// chain with it, nor without one; and a rule it makes is made from options the doc takes (checkTaken), with no key in
// them, and answers the probes only as they say (checkByOptions). Its seeds hold the options the unit table refuses,
// the standard ones, and options with one fault each where the table's have several, so that none hides another.
func FuzzOptions(f *testing.F) {
	one := func(fields, on string) []byte {
		return []byte(`{"screen": "@lists/screen.json", "fields": [` + fields + `], "on": [` + on + `]}`)
	}
	const notes, contact = `{"kinds": [1], "content": true}`, `{"classes": ["contact"], "action": "reject"}`
	testkit.CheckSeeds(f, f.Name(), []byte(standard),
		one(`{"content": true}`, contact),
		one(notes+`, {"kinds": [2]}`, contact),
		one(`{"kinds": [1, 70000], "content": true}`, contact),
		one(notes+`, {"kinds": [3, 1], "content": true}`, contact),
		one(notes, contact+`, {"action": "hold"}`),
		one(notes, `{"classes": ["Contact"], "action": "reject"}`),
		one(notes, contact+`, {"classes": ["contact"], "action": "hold"}`),
		one(notes, `{"classes": ["listed"], "action": "hold", "words": "held"}`),
		one(notes, `{"classes": ["contact"], "action": "reject", "words": "two\nlines"}`),
		one(notes, `{"classes": ["watched"], "action": "flag"}`),
		one(notes, `{"classes": ["contact"], "action": "reject", "clock": "standard"}`),
		one(notes, `{"classes": ["watched"], "action": "flag", "clock": "Soon"}`),
	)
	inputs := probes()
	f.Fuzz(func(t *testing.T, given []byte) {
		planted := testkit.PlantKeys(given)
		var box inbox
		c, err := build(optionFiles(), box.open, rule(string(planted)))
		testkit.CheckRefusal(t, err)
		if _, again := build(optionFiles(), box.open, rule(string(planted))); !reflect.DeepEqual(err, again) {
			t.Errorf("refused with %v, then with %v", err, again)
		}
		if (err == nil) != (c != nil) {
			t.Errorf("built %v, refused %v", c, err)
		}
		if !testkit.ReadJSON(planted).IsOneValue {
			return // it may close the rule's entry and open others
		}
		if err != nil {
			refusals, _ := errors.AsType[strict.Errors](err)
			for _, refusal := range refusals {
				if !strings.HasPrefix(refusal.Path, at("")) {
					t.Errorf("refused %s, outside the options", refusal)
				}
			}
			return
		}
		var options content.Options
		if err := json.Unmarshal(planted, &options); err != nil {
			t.Fatalf("encoding/json refuses options the rule took: %v", err)
		}
		if testkit.ReadJSON(planted).HoldsKey() {
			t.Error("made a rule from options with a key written in them")
		}
		checkTaken(t, options)
		for _, in := range inputs {
			box.drafts = nil
			d := decide(c, &policytest.Facts{}, in)
			checkByOptions(t, options, in, d, box.drafts)
		}
	})
}

// firstValue is the value a reader that keeps the first of a key given twice reads: encoding/json, as it reads each
// into the same place, keeps the last of them everywhere else.
type firstValue struct {
	value   any
	isGiven bool
}

// UnmarshalJSON reads the first value it's given, and passes over the rest.
func (f *firstValue) UnmarshalJSON(data []byte) error {
	if f.isGiven {
		return nil
	}
	f.isGiven = true
	return json.Unmarshal(data, &f.value)
}

// fromUTF16 is what text's bytes read as in UTF-16, in order.
func fromUTF16(text string, order binary.ByteOrder) string {
	var units []uint16
	for rest := []byte(text); len(rest) > 1; rest = rest[2:] {
		units = append(units, order.Uint16(rest))
	}
	return string(utf16.Decode(units))
}

// namesShown are the names a profile's readers may show from its metadata, whichever way each reads it: as it is, past
// a byte order mark, or as UTF-16; its first JSON value, whatever comes after; its keys exactly as they're written, or
// in any case; and the last value of a key given twice, or the first.
func namesShown(document string) []string {
	var names []string
	show := func(values ...any) {
		for _, value := range values {
			if name, isText := value.(string); isText {
				names = append(names, name)
			}
		}
	}
	for _, text := range []string{document, strings.TrimPrefix(document, "\ufeff"),
		fromUTF16(document, binary.LittleEndian), fromUTF16(document, binary.BigEndian)} {
		reads := func(value any) bool { return json.NewDecoder(strings.NewReader(text)).Decode(value) == nil }
		var exact map[string]any
		var last struct {
			Name        any `json:"name"`
			DisplayName any `json:"display_name"`
		}
		var first struct {
			Name        firstValue `json:"name"`
			DisplayName firstValue `json:"display_name"`
		}
		if reads(&exact) && reads(&last) && reads(&first) {
			show(exact["name"], exact["display_name"], last.Name, last.DisplayName, first.Name.value,
				first.DisplayName.value)
		}
	}
	return names
}

// isLongText reports whether a field the standard rule reads of event, a note's content or a listing's content, title
// or summary, is plain text of more than most characters: ASCII letters, digits, marks and spaces, each one character
// however a reader counts them.
func isLongText(event nostr.Event, most int) bool {
	var fields []string
	switch event.Kind {
	case 1:
		fields = []string{event.Content}
	case 30402:
		fields = slices.Concat([]string{event.Content}, event.TagValues("title"), event.TagValues("summary"))
	}
	return slices.ContainsFunc(fields, func(field string) bool {
		return len(field) > most && !strings.ContainsFunc(field, func(r rune) bool { return r < ' ' || r > '~' })
	})
}

// FuzzDecide decides any event a relay may hand the standard rule, and holds the rule to its docs, apart from the code:
// it answers, and opens drafts, only as its options say (checkByOptions), the same each time; it refuses a profile's
// metadata exactly when encoding/json doesn't read its content as one JSON object; no reader shows a reserved name for
// a profile it accepts (namesShown), unless an operator wrote it; nothing it found in one event is left for the next;
// and under a screen that reads 40 characters of a field, it never accepts an event with plain text it didn't read
// whole (isLongText). Its seeds hold every event the unit tests decide.
func FuzzDecide(f *testing.F) {
	testkit.CheckSeeds(f, f.Name())
	var options content.Options
	if err := json.Unmarshal([]byte(standard), &options); err != nil {
		f.Fatal(err)
	}
	next := alice.Input(note("a lamp"), noon)
	entry, lists := short()
	f.Fuzz(func(t *testing.T, raw []byte) {
		event, err := nostr.ParseEvent(raw)
		if err != nil {
			return
		}
		in := policy.Input{Event: event, Raw: raw, Received: noon, Now: noon}
		var box, again inbox
		c := chainOf(t, box.open, rule(standard))
		d := decide(c, &policytest.Facts{}, in)
		drafts := box.drafts
		checkByOptions(t, options, in, d, drafts)
		second := decide(chainOf(t, again.open, rule(standard)), &policytest.Facts{}, in)
		if !reflect.DeepEqual(d, second) || !reflect.DeepEqual(drafts, again.drafts) {
			t.Errorf("answered %q with %d drafts, then %q with %d", answer(d), len(drafts), answer(second),
				len(again.drafts))
		}
		box.drafts = nil
		if after := answer(decide(c, &policytest.Facts{}, next)); after != "accept" || len(box.drafts) > 0 {
			t.Errorf("a clean event after it got %q and opened %d drafts", after, len(box.drafts))
		}
		shorter, err := build(lists, again.open, entry)
		if err != nil {
			t.Fatalf("building the profile of the short screen: %v", err)
		}
		if got := decide(shorter, &policytest.Facts{}, in); got.Action == policy.Accept && isLongText(event, 40) {
			t.Errorf("accepted an event with more plain text than the screen reads: %s", raw)
		}
		if event.Kind != 0 {
			return
		}
		isObject := json.Valid([]byte(event.Content)) && strings.HasPrefix(strings.TrimLeft(event.Content, " \t\r\n"), "{")
		if (answer(d) == "reject "+refusedMetadata) == isObject {
			t.Errorf("answered %q for metadata that is one JSON object: %v", answer(d), isObject)
		}
		if d.Action != policy.Accept || event.PubKey == operator.Signer.PublicKey() {
			return
		}
		for _, name := range namesShown(event.Content) {
			if shown := strings.ToLower(strings.Join(strings.Fields(name), " ")); shown == "support" || shown == "help desk" {
				t.Errorf("accepted a profile a reader shows as %q", name)
			}
		}
	})
}
