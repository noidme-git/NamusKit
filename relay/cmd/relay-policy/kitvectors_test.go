package main

import (
	"encoding/json"
	"fmt"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// blockList is the kind of a person's block list, NIP-51's mute list: the one kind of list the public-listings
// template keeps.
const blockList nostr.Kind = 10000

// listsInput is a list as the kit's lists area gives one: the event its owner signed.
type listsInput struct {
	Event json.RawMessage `json:"event"`
}

// listsExpect is what the kit reads of a list: a set's identifier, its first d tag's value, and its public items,
// which a relay keeps as they came and doesn't read.
type listsExpect struct {
	Identifier  string          `json:"identifier"`
	PublicItems json.RawMessage `json:"publicItems"`
}

// The public-listings template keeps each block list in the kit's lists area, whatever public items it holds, as the
// kit writes them and reads other clients', and with private items sealed in its content; and refuses the area's
// other lists, sets of people, by their kind, which the template doesn't take. Each list is the event its owner
// signed, which verifies, at the address the kit names it by: its kind and key, and a set's first d tag. It's decided
// at its own date, from a network of its own, and opens no draft. The kit has written the area, so a run without it
// fails.
func TestListsVectors(t *testing.T) {
	source := policy.Source{Type: policy.SourceIPv4, Network: "network:lists"}
	vectors.Require(t, "lists").Run(t, func(t *testing.T, c vectors.Case) {
		var input listsInput
		var expect listsExpect
		c.Decode(t, &input, &expect)
		list, err := nostr.ParseEvent(input.Event)
		if err != nil {
			t.Fatalf("its event doesn't read: %v", err)
		}
		if err := list.Verify(); err != nil {
			t.Fatalf("its event doesn't verify: %v", err)
		}
		if address, _ := list.Address(); address.Identifier != expect.Identifier {
			t.Errorf("the relay files it under the identifier %q; the kit reads %q", address.Identifier,
				expect.Identifier)
		}
		want := "accept"
		if list.Kind != blockList {
			want = "blocked: kind " + strconv.Itoa(int(list.Kind)) + " is not accepted by this relay [kinds]"
		}
		at := time.Unix(list.CreatedAt, 0).UTC()
		tray := &draftTray{}
		in := policy.Input{Event: list, Raw: input.Event, Source: source, Received: at, Now: at}
		if got := answerTo(listingsChain(t, tray), &policytest.Facts{Now: func() time.Time { return at }}, in); got != want {
			t.Errorf("the template answered %q to a list of kind %d; want %q", got, list.Kind, want)
		}
		if drafts := tray.take(); len(drafts) != 0 {
			t.Errorf("opened drafts %+v, want none", drafts)
		}
	})
}

// listingReasonInput is a relay's answer to a listing, as the kit's listing-reasons area gives one.
type listingReasonInput struct {
	Message string `json:"message"`
}

// listingReasonExpect is what the kit makes of an answer: the listing's state once the relay has it; or the kit's
// error, with an invalid listing's problems, the parts of the listing at fault and their codes, and a rate limit's
// wait in whole seconds.
type listingReasonExpect struct {
	State      string   `json:"state"`
	Error      string   `json:"error"`
	Fields     []string `json:"fields"`
	Codes      []string `json:"codes"`
	RetryAfter int      `json:"retryAfter"`
}

// kitParts are the parts of a listing the kit reads a relay's refusal as about, by the field the refusal names, as
// the kit's listing-reasons area gives them: an invalid answer that names a field is of an invalid listing, with a
// problem in each part that field carries, and in none for a field no person fills in. Every other case of the area
// is checked against what the relay means by its answer (relayMeaning), so each of the area's cases counts. It fails
// the test when the kit reads an answer as the relay doesn't mean it, and when two of the area's cases read one field
// two ways.
func kitParts(t *testing.T) map[string][]string {
	t.Helper()
	parts := map[string][]string{}
	for _, c := range vectors.Require(t, "listing-reasons").Cases {
		var input listingReasonInput
		var expect listingReasonExpect
		c.Decode(t, &input, &expect)
		reason, err := nostr.ParseReason(input.Message)
		if err != nil || reason.Code != nostr.CodeInvalid || reason.Field == "" {
			if meaning, reads := relayMeaning(reason, err); !reads(expect) {
				t.Errorf("the kit's area reads %q, %q, as %+v; the relay means %s", c.Name, input.Message, expect,
					meaning)
			}
			continue
		}
		if expect.State != "" || expect.Error != "invalid" || expect.RetryAfter != 0 {
			t.Errorf("the kit's area reads %q, %q, as %+v; the relay means an invalid listing, with a problem at @%s",
				c.Name, input.Message, expect, reason.Field)
			continue
		}
		read := append([]string{}, expect.Fields...)
		if known, given := parts[reason.Field]; given && !slices.Equal(known, read) {
			t.Fatalf("the kit's area reads @%s as %q, and as %q in %q", reason.Field, known, read, c.Name)
		}
		parts[reason.Field] = read
	}
	return parts
}

// relayMeaning is what the relay means by an answer to a listing that names no field at fault, by its code as NIP-01
// and package nostr give each, and by its rule, in the terms of the kit's listing-reasons area: its words, and
// whether a case's expect reads the answer so.
//
//   - text that isn't a reason, which no relay that follows NIP-01 writes: an error, with no part at fault and no wait;
//   - duplicate: the relay has the event, so the listing is live;
//   - a hold, as policy.HoldFor writes one, and the template's hold rule sends: the listing is in review;
//   - a refusal by the quota rule, whatever its code: a limit on the sender's listings is reached;
//   - rate-limited: a wait, of the reason's retry in whole seconds, or none;
//   - auth-required: a login first;
//   - error: a relay that failed, which refused nothing;
//   - any other refusal: the listing isn't taken, with no part at fault and no wait: not allowed, or invalid. A
//     mute is one: NIP-01 gives it with OK false, for an ephemeral event no one was listening to.
func relayMeaning(reason nostr.Reason, err error) (string, func(listingReasonExpect) bool) {
	none := func(e listingReasonExpect) bool { return len(e.Fields) == 0 && len(e.Codes) == 0 && e.RetryAfter == 0 }
	state := func(state string) func(listingReasonExpect) bool {
		return func(e listingReasonExpect) bool { return e.State == state && e.Error == "" && none(e) }
	}
	failure := func(errors ...string) func(listingReasonExpect) bool {
		return func(e listingReasonExpect) bool { return e.State == "" && slices.Contains(errors, e.Error) && none(e) }
	}
	switch {
	case err != nil:
		return "no reason: an error, with no part at fault and no wait", func(e listingReasonExpect) bool {
			return e.State == "" && e.Error != "" && none(e)
		}
	case reason.Code == nostr.CodeDuplicate:
		return "an event it has: live", state("live")
	case policy.Verdict{Action: policy.Hold, Reason: reason}.Validate() == nil:
		return "a hold for review: inReview", state("inReview")
	case reason.Rule == "quota" || strings.HasPrefix(reason.Rule, "quota."):
		return "a quota's limit: limitReached", failure("limitReached")
	case reason.Code == nostr.CodeRateLimited:
		wait := int(reason.Retry / time.Second)
		return fmt.Sprintf("a wait of %d seconds: rateLimited", wait), func(e listingReasonExpect) bool {
			return e.State == "" && e.Error == "rateLimited" && len(e.Fields) == 0 && len(e.Codes) == 0 &&
				e.RetryAfter == wait
		}
	case reason.Code == nostr.CodeCredentialRequired:
		return "a login first: unauthorized", failure("unauthorized")
	case reason.Code == nostr.CodeError:
		return "a relay that failed: networkUnavailable", failure("networkUnavailable")
	default:
		return "a listing it doesn't take, with no part at fault: notAllowed, or invalid", failure("notAllowed",
			"invalid")
	}
}

// Each refusal of a listing by the public-listings template names a field the kit reads as the part of the listing
// the refusal is about, as the kit's listing-reasons area reads fields: the title, for a title missing, too long or
// with a phone number in it; the details, for a description or a summary too long or with contact details in it; the
// locality, for a place's name too long or with them, or its cells; the price, for a price, a range's upper amount or
// a label of its bands the rules don't take; and the photos and the category, for the rules that read them. A key
// that isn't one and a missing expiry name fields the kit reads as no part, since the kit fills them in itself, as
// does a required attribute's missing spec, which the kit reads as no part yet. Each listing comes from a new key at
// listingsNow, and is refused by the rule its row names. The kit has written the area, so a run without it fails.
func TestListingReasonsVectors(t *testing.T) {
	parts := kitParts(t)
	const details = "A sharp hand saw."
	listingOf := func(tags [][]string, content string) nostr.Event {
		return nostr.Event{CreatedAt: listingsNow.Unix(), Kind: 30402, Tags: tags, Content: content}
	}
	tooLong := strings.Repeat("s", 1025) // a byte more than the template lets each of a listing's tags' values take
	photo := func(name string) string { return "https://blobs.example.org/" + name + ".jpg" }
	var photos [][]string
	for index := range 11 {
		photos = append(photos, []string{"image", photo(fmt.Sprintf("%064x", index))})
	}
	rows := []struct {
		name  string
		event nostr.Event
		by    string // the rule that refuses it
		part  string // the part of the listing its refusal is about, as the kit names it; empty for none
	}{
		{"no title", listingOf(replaced(sawTags("saw-1"), "title"), details), "tags", "title"},
		{"a title a byte too long", listingOf(replaced(sawTags("saw-1"), "title", []string{"title", tooLong}),
			details), "size", "title"},
		{"a phone number in the title", listingOf(replaced(sawTags("saw-1"), "title",
			[]string{"title", "Saw, call 98765 43210"}), details), "content", "title"},
		{"a description a byte longer than 32 KiB", listingOf(sawTags("saw-1"), strings.Repeat("s", 32_769)), "size",
			"details"},
		{"a phone number in the description", listingOf(sawTags("saw-1"), "Call 98765 43210 after six."), "content",
			"details"},
		{"a summary a byte too long", listingOf(append(sawTags("saw-1"), []string{"summary", tooLong}), details),
			"size", "details"},
		{"an email address in the summary", listingOf(append(sawTags("saw-1"),
			[]string{"summary", "write to zorb@example.com"}), details), "content", "details"},
		{"a place's name a byte too long", listingOf(append(sawTags("saw-1"), []string{"location", tooLong}),
			details), "size", "locality"},
		{"a phone number in the place's name", listingOf(append(sawTags("saw-1"),
			[]string{"location", "call 98765 43210"}), details), "content", "locality"},
		{"no cell at length 6", listingOf(replaced(sawTags("saw-1"), "g", []string{"g", "u4p"}, []string{"g", "u4pr"},
			[]string{"g", "u4pru"}), details), "geochain", "locality"},
		{"a photo on another server", listingOf(append(sawTags("saw-1"),
			[]string{"image", "https://photos.example.com/" + strings.Repeat("ab", 32) + ".jpg"}), details),
			"mediaurls", "photos"},
		{"a photo of an imeta that isn't named by its hash", listingOf(append(sawTags("saw-1"),
			[]string{"imeta", "url " + photo("saw")}), details), "mediaurls", "photos"},
		{"eleven photos", listingOf(append(sawTags("saw-1"), photos...), details), "mediaurls", "photos"},
		{"topics that leave out the leaf's parent", listingOf(replaced(sawTags("saw-1"), "t", []string{"t", "saws"}),
			details), "catalogue", "category"},
		{"no price, in a category that needs one", listingOf(replaced(sawTags("saw-1"), "price"), details), "price",
			"price"},
		{"a price in another currency", listingOf(replaced(sawTags("saw-1"), "price",
			[]string{"price", "100", "XAU"}), details), "price", "price"},
		{"a price, in a category that takes none", listingOf(replaced(sawTags("key-1"), "t", []string{"t", "found"}),
			"A key ring, found by the park."), "price", "price"},
		{"a malformed price", listingOf(replaced(sawTags("saw-1"), "price", []string{"price", "1e3", "XTS"}), details),
			"price", "price"},
		{"a range's upper amount below its price", listingOf(append(sawTags("saw-1"), []string{"price_max", "50"}),
			details), "price", "price"},
		{"a band its price doesn't reach", listingOf(append(sawTags("saw-1"), []string{"L", "shop"},
			[]string{"l", "price:XTS:500", "shop"}), details), "catalogue", "price"},
		{"a band's label outside the catalogue's namespace", listingOf(append(sawTags("saw-1"), []string{"L", "other"},
			[]string{"l", "price:XTS:100", "other"}), details), "catalogue", "price"},
		{"no spec of a required attribute", listingOf(replaced(sawTags("saw-1"), "spec"), details), "catalogue", ""},
		{"a key longer than 57", listingOf(sawTags(strings.Repeat("s", 58)), details), "tags", ""},
		{"no expiration", listingOf(replaced(sawTags("saw-1"), "expiration"), details), "expiry", ""},
	}
	for _, row := range rows {
		t.Run(row.name, func(t *testing.T) {
			in := policytest.NewSender("bob").Input(row.event, listingsNow)
			d := listingsChain(t, &draftTray{}).Decide(in, &policytest.Facts{Now: func() time.Time { return listingsNow }})
			if d.Action != policy.Reject || d.By != row.by {
				t.Fatalf("the template answered %s %q, by %q; want a refusal by %s", d.Action, d.Verdict, d.By, row.by)
			}
			want := []string{}
			if row.part != "" {
				want = []string{row.part}
			}
			field := d.Reason.Field
			read, known := parts[field]
			switch {
			case field == "":
				t.Errorf("%q names no field, so the kit finds no part of the listing at fault; want one it reads as %q",
					d.Verdict, want)
			case !known:
				t.Errorf("%q names the field %q, which the kit's area doesn't read; want one it reads as %q", d.Verdict,
					field, want)
			case !slices.Equal(read, want):
				t.Errorf("%q names the field %q, which the kit reads as %q; want one it reads as %q", d.Verdict, field,
					read, want)
			}
		})
	}
}
