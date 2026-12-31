package main

import (
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/policy/rules"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// publicListingsTemplate is the profile the kit gives for a relay that keeps public listings, beside the plugin that
// reads it, with the list files it names in the lists folder beside it.
const publicListingsTemplate = "../../templates/policy/public-listings.json"

// listingsCatalogue is the catalogue the public-listings tests run with: tools; saws among them, whose listings give
// a price and a spec of their teeth; and found things, whose listings give no price. It names no price bands, so a
// price's labels name the kits' standard ones.
const listingsCatalogue = `{"v": 1, "version": 1, "namespace": "shop",
	"attributes": [{"name": "teeth", "type": "int", "min": 1, "max": 120}], "categories": [
	{"id": "tools"}, {"id": "saws", "parent": "tools", "price": "required",
	"attributes": [{"name": "teeth", "required": true}]}, {"id": "found", "price": "none"}]}`

// listingsNow is when the public-listings tests' events are made and decided.
var listingsNow = clockAt(10, 0, 0)

// unix is t as a tag writes a date: its seconds since 1970 began, in decimal.
func unix(t time.Time) string {
	return strconv.FormatInt(t.Unix(), 10)
}

// sawTags are the tags of a listing at the d identifier that every rule of the template takes: a title, the date it
// was first published, an expiration two weeks on, the cells of one place at lengths 3 to 6, the saws and their
// parent as its topics, a price in the test currency, and the spec of its teeth, as the kits write an attribute.
func sawTags(identifier string) [][]string {
	return [][]string{{"d", identifier}, {"title", "Hand saw"}, {"published_at", unix(listingsNow)},
		{"expiration", unix(listingsNow.Add(14 * 24 * time.Hour))}, {"g", "u4p"}, {"g", "u4pr"}, {"g", "u4pru"},
		{"g", "u4pruy"}, {"t", "saws"}, {"t", "tools"}, {"price", "100", "XTS"}, {"spec", "teeth", "24"}}
}

// replaced are tags without those named name, and with more after them.
func replaced(tags [][]string, name string, more ...[]string) [][]string {
	kept := slices.DeleteFunc(slices.Clone(tags), func(tag []string) bool { return tag[0] == name })
	return append(kept, more...)
}

// listingsChain builds the public-listings template as the plugin builds it, through its registry, with the tests'
// catalogue in force and tray for the drafts its rules open.
func listingsChain(t *testing.T, tray *draftTray) *chain.Chain {
	t.Helper()
	inForce, err := catalogue.Parse([]byte(listingsCatalogue), 0)
	if err != nil {
		t.Fatal(err)
	}
	loaded, err := profile.Load(os.DirFS(filepath.Dir(publicListingsTemplate)), filepath.Base(publicListingsTemplate))
	if err != nil {
		t.Fatal(err)
	}
	built, err := profile.Build(loaded, profile.Deps{Rules: rules.Registry(inForce, tray.open)})
	if err != nil {
		t.Fatalf("the template doesn't build: %v", err)
	}
	return built
}

// decideListing is the chain's decision about event, signed by the key seed names and sent from a network of its
// own, at listingsNow, as answerTo gives it, with the input the chain decided. The seeds of FuzzPublicListings hold
// the event.
func decideListing(t *testing.T, c *chain.Chain, f *policytest.Facts, seed string, event nostr.Event) (string, policy.Input) {
	t.Helper()
	in := policytest.NewSender(seed).Input(event, listingsNow)
	hookListing(t, in.Raw)
	return answerTo(c, f, in), in
}

// answerTo is the chain's decision about in, which the chain then records in f, as the plugin does; as a relay's
// reply reads it: "accept", or the reason it refused or held the event with.
func answerTo(c *chain.Chain, f *policytest.Facts, in policy.Input) string {
	d := c.Decide(in, f)
	c.Commit(in, d, f)
	if d.Action == policy.Accept {
		return "accept"
	}
	return d.Verdict.String()
}

// TestThePublicListingsTemplate: the template builds with the plugin's registry, its rules in the order it gives
// them, and answers as its notes say. A listing needs a d of at most 57 letters, digits, "_" and "-", a title, a
// published date and an expiration from one to thirty days on; its cells at lengths 3 to 6, one place's; photos only
// on the relay's blob server; a leaf of the catalogue and its parents as its topics, a spec of each attribute its
// category requires, and labels only in the catalogue's namespace, a price's naming only bands its price or its range
// reaches, as the kits label a price; and a price in an accepted currency where its category needs one, a range's
// upper amount from the price up, and none where it takes none. Its text is screened to the last byte the size
// rule lets through: contact details are refused, a number of eight digits or more among them, however many findings
// the rule passes over come first, and a reserved name is a profile's concern alone; a listing the screen can't read
// whole waits for review, as a new key's first listing does. A profile may not give contact details, nor a reserved
// name as any of its names, NIP-24's deprecated ones too, which only the operators' keys may, and a link in its about
// passes unflagged; metadata that isn't one whole JSON object is refused. A deletion needs its k; labels come only
// from moderators and documents only from operators, whose lists ship empty; other kinds are refused. No refusal or
// hold opens a draft.
func TestThePublicListingsTemplate(t *testing.T) {
	const held = "restricted: held for review [hold.new-key]"
	listingOf := func(tags [][]string, content string) nostr.Event {
		return nostr.Event{CreatedAt: listingsNow.Unix(), Kind: 30402, Tags: tags, Content: content}
	}
	of := func(kind nostr.Kind, content string, tags ...[]string) nostr.Event {
		if tags == nil {
			tags = [][]string{}
		}
		return nostr.Event{CreatedAt: listingsNow.Unix(), Kind: kind, Tags: tags, Content: content}
	}
	photo := "https://blobs.example.org/" + strings.Repeat("ab", 32) + ".jpg"
	cases := []struct {
		name  string
		event nostr.Event
		want  string
	}{
		{"a listing every rule takes, from a new key", listingOf(sawTags("saw-1"), "A sharp hand saw."), held},
		{"one with a photo on the blob server", listingOf(append(sawTags("saw-1"), []string{"image", photo}),
			"A sharp hand saw."), held},
		{"one with a phone number in its description", listingOf(sawTags("saw-1"), "Call 98765 43210 after six."),
			"invalid: contact details aren't allowed [content.contact@content]"},
		{"one with eight digits of one", listingOf(sawTags("saw-1"), "Call 9876 5432 after six."),
			"invalid: contact details aren't allowed [content.contact@content]"},
		// The eight-digit run is a default to review, as the template's notes say: it reads a date or a list of sizes
		// as a phone number too, until a relay narrows it in its own screen.
		{"one with a date, which the default run reads as a phone number", listingOf(sawTags("saw-1"),
			"Bought on 2024-11-03, used twice."), "invalid: contact details aren't allowed [content.contact@content]"},
		{"one with a list of sizes, which it reads as one too", listingOf(sawTags("saw-1"),
			"Sizes 32 34 36 38 in stock."), "invalid: contact details aren't allowed [content.contact@content]"},
		{"one whose phone number comes after 20,000 letters", listingOf(sawTags("saw-1"),
			strings.Repeat("s", 20_000)+" Call 98765 43210 after six."),
			"invalid: contact details aren't allowed [content.contact@content]"},
		{"one whose phone number ends 32 KiB of description", listingOf(sawTags("saw-1"),
			strings.Repeat("s", 32_768-len(" Call 98765 43210 after six."))+" Call 98765 43210 after six."),
			"invalid: contact details aren't allowed [content.contact@content]"},
		{"one with an email address in its summary", listingOf(append(sawTags("saw-1"),
			[]string{"summary", "write to zorb@example.com"}), "A sharp hand saw."),
			"invalid: contact details aren't allowed [content.contact@summary]"},
		{"one with a reserved name in its title, which isn't a profile's", listingOf(replaced(sawTags("saw-1"), "title",
			[]string{"title", "Support saw"}), "A sharp hand saw."), held},
		{"one with no title", listingOf(replaced(sawTags("saw-1"), "title"), "A sharp hand saw."),
			"invalid: a required tag is missing [tags.missing@title]"},
		{"one whose d is longer than 57", listingOf(sawTags(strings.Repeat("s", 58)), "A sharp hand saw."),
			"invalid: a tag's value is malformed [tags.malformed@d]"},
		{"one with no expiration", listingOf(replaced(sawTags("saw-1"), "expiration"), "A sharp hand saw."),
			"invalid: an expiration is required [expiry.missing@expiration]"},
		{"one that expires within a day", listingOf(replaced(sawTags("saw-1"), "expiration",
			[]string{"expiration", unix(listingsNow.Add(23 * time.Hour))}), "A sharp hand saw."),
			"invalid: expires too soon [expiry.soon@expiration]"},
		{"one that expires in thirty days and a second", listingOf(replaced(sawTags("saw-1"), "expiration",
			[]string{"expiration", unix(listingsNow.Add(30*24*time.Hour + time.Second))}), "A sharp hand saw."),
			"invalid: expires too far ahead [expiry.ahead@expiration]"},
		{"one dated three days and a second back", nostr.Event{CreatedAt: listingsNow.Add(-72*time.Hour - time.Second).
			Unix(), Kind: 30402, Tags: sawTags("saw-1"), Content: "A sharp hand saw."},
			"invalid: dated too far in the past [dates.past]"},
		{"one with no cell at length 6", listingOf(replaced(sawTags("saw-1"), "g", []string{"g", "u4p"},
			[]string{"g", "u4pr"}, []string{"g", "u4pru"}), "A sharp hand saw."),
			"invalid: an area tag is missing at one length [geochain.missing@g]"},
		{"one with a photo on another server", listingOf(append(sawTags("saw-1"),
			[]string{"image", "https://photos.example.com/" + strings.Repeat("ab", 32) + ".jpg"}), "A sharp hand saw."),
			"invalid: a photo isn't on an accepted photo server [mediaurls.host@image]"},
		{"one whose topics leave out the leaf's parent", listingOf(replaced(sawTags("saw-1"), "t", []string{"t", "saws"}),
			"A sharp hand saw."), "invalid: not one category and its parents [catalogue.category@t]"},
		{"one with no price, in a category that needs one", listingOf(replaced(sawTags("saw-1"), "price"),
			"A sharp hand saw."), "invalid: a price is required in this category [price.missing@price]"},
		{"one with a price in another currency", listingOf(replaced(sawTags("saw-1"), "price",
			[]string{"price", "100", "XAU"}), "A sharp hand saw."),
			"invalid: a price's currency isn't accepted [price.currency@price]"},
		{"a found thing, with no price", listingOf(replaced(replaced(sawTags("key-1"), "price"), "t",
			[]string{"t", "found"}), "A key ring, found by the park."), held},
		{"one with a price", listingOf(replaced(sawTags("key-1"), "t", []string{"t", "found"}),
			"A key ring, found by the park."), "invalid: this category takes no price [price.unwanted@price]"},
		{"a saw with the label of its price's band, as the kits write it", listingOf(append(sawTags("saw-1"),
			[]string{"L", "shop"}, []string{"l", "price:XTS:100", "shop"}), "A sharp hand saw."), held},
		{"one with a range and the labels of its bands", listingOf(append(sawTags("saw-1"),
			[]string{"price_max", "300"}, []string{"L", "shop"}, []string{"l", "price:XTS:100", "shop"},
			[]string{"l", "price:XTS:200", "shop"}), "A sharp hand saw."), held},
		{"one labelled with a band its price doesn't reach", listingOf(append(sawTags("saw-1"), []string{"L", "shop"},
			[]string{"l", "price:XTS:500", "shop"}), "A sharp hand saw."),
			"invalid: a label the category doesn't take [catalogue.label@l]"},
		{"one with a label outside the catalogue's namespace", listingOf(append(sawTags("saw-1"),
			[]string{"L", "other"}, []string{"l", "price:XTS:100", "other"}), "A sharp hand saw."),
			"invalid: a label the category doesn't take [catalogue.label@l]"},
		{"one with no spec of its teeth, which saws require", listingOf(replaced(sawTags("saw-1"), "spec"),
			"A sharp hand saw."), "invalid: a required attribute is missing [catalogue.required@spec]"},
		{"or with its teeth as a label alone", listingOf(replaced(sawTags("saw-1"), "spec", []string{"L", "shop"},
			[]string{"l", "teeth:24", "shop"}), "A sharp hand saw."),
			"invalid: a required attribute is missing [catalogue.required@spec]"},
		{"one whose range's upper amount is below its price", listingOf(append(sawTags("saw-1"),
			[]string{"price_max", "50"}), "A sharp hand saw."),
			"invalid: a price's upper amount isn't an amount from the price up [price.range@price_max]"},
		{"a listing with 32 KiB of description and a byte", listingOf(sawTags("saw-1"), strings.Repeat("s", 32769)),
			"invalid: content too large [size.content@content]"},
		{"one that names staff a hundred times, then gives a phone number", listingOf(sawTags("saw-1"),
			strings.Repeat("staff ", 100)+"Call 98765 43210 after six."),
			"invalid: contact details aren't allowed [content.contact@content]"},
		{"one with a hundred and one links, more than the screen gives", listingOf(sawTags("saw-1"),
			strings.Repeat("See https://shop.example.com/saw too. ", 101)),
			"restricted: held for review [hold.content.unscreened]"},

		{"a profile", of(0, `{"name": "bob", "about": "I sell old tools"}`), "accept"},
		{"one named as a reserved name", of(0, `{"name": "Support"}`),
			"invalid: this name is kept for the relay's operators [content.reserved-name@name]"},
		{"or displaying one after a name of a hundred domains", of(0, `{"name": "`+strings.Repeat("q.com ", 100)+
			`", "display_name": "Support"}`),
			"invalid: this name is kept for the relay's operators [content.reserved-name@display_name]"},
		{"one that gives it under NIP-24's deprecated displayName", of(0, `{"name": "bob", "displayName": "Staff"}`),
			"invalid: this name is kept for the relay's operators [content.reserved-name@displayname]"},
		{"or its deprecated username", of(0, `{"username": "admin"}`),
			"invalid: this name is kept for the relay's operators [content.reserved-name@username]"},
		{"one with a phone number in its about", of(0, `{"name": "bob", "about": "call 98765 43210"}`),
			"invalid: contact details aren't allowed [content.contact@about]"},
		{"one with a link in its about", of(0, `{"name": "bob", "about": "see https://example.com/bob"}`), "accept"},
		{"one whose metadata starts with a byte order mark, which some readers skip", of(0,
			"\ufeff"+`{"name": "Support"}`), "invalid: this text isn't allowed [content.metadata@content]"},
		{"a deletion of a listing, with its k", of(5, "", []string{"e", strings.Repeat("cd", 32)},
			[]string{"k", "30402"}), "accept"},
		{"one with no k", of(5, "", []string{"e", strings.Repeat("cd", 32)}),
			"invalid: a deletion needs a k tag [deletion.missing@k]"},
		{"a request to vanish", of(62, "", []string{"relay", "wss://relay.example.org"}), "accept"},
		{"a label from a key that isn't a moderator's", of(1985, "", []string{"L", "shop"}, []string{"l", "spam", "shop"}),
			"restricted: only some authors may write this kind [authors.allow]"},
		{"a document from a key that isn't an operator's", of(30078, "{}", []string{"d", "catalogue"}),
			"restricted: only some authors may write this kind [authors.allow]"},
		{"a block list", of(10000, "", []string{"p", strings.Repeat("ef", 32)}), "accept"},
		{"a note", of(1, "hello"), "blocked: kind 1 is not accepted by this relay [kinds]"},
	}
	wantRules := []string{"kinds", "bans", "dates", "size", "tags", "expiry", "deletion", "authors", "geochain",
		"mediaurls", "catalogue", "price", "content", "quota", "hold", "rate"}
	if got := listingsChain(t, &draftTray{}).RuleIDs(); !slices.Equal(got, wantRules) {
		t.Errorf("the template's rules are %v, want %v", got, wantRules)
	}
	for _, each := range cases {
		t.Run(each.name, func(t *testing.T) {
			tray := &draftTray{}
			c := listingsChain(t, tray)
			f := &policytest.Facts{Now: func() time.Time { return listingsNow }}
			if got, _ := decideListing(t, c, f, "bob", each.event); got != each.want {
				t.Errorf("got %q, want %q", got, each.want)
			}
			if drafts := tray.take(); len(drafts) != 0 {
				t.Errorf("opened drafts %+v, want none", drafts)
			}
		})
	}
}

// TestThePublicListingsTemplateFlagsALinkOnceAKeysFirstListingIsApproved: a key's first listing waits for review;
// once a moderator approves it and the relay imports it, the key's listings are held no more, and one with a link to
// another site is accepted, with a draft for a moderator: about the listing, for the link and the field it's in, on
// the clock class review, naming the key and the listing's address. The listing may be edited once that day; the next
// edit waits for the next day.
func TestThePublicListingsTemplateFlagsALinkOnceAKeysFirstListingIsApproved(t *testing.T) {
	tray := &draftTray{}
	c := listingsChain(t, tray)
	f := &policytest.Facts{Now: func() time.Time { return listingsNow }}
	listing := func(identifier, content string, made time.Time) nostr.Event {
		return nostr.Event{CreatedAt: made.Unix(), Kind: 30402, Tags: sawTags(identifier), Content: content}
	}
	first, in := decideListing(t, c, f, "carol", listing("saw-1", "A sharp hand saw.", listingsNow))
	if first != "restricted: held for review [hold.new-key]" {
		t.Fatalf("the first listing: got %q, want it held", first)
	}
	held := f.Holds[in.Event.ID]
	held.Approved = true
	f.Holds[in.Event.ID] = held
	imported, _ := decideListing(t, c, f, "carol", listing("saw-1", "A sharp hand saw.", listingsNow))
	if imported != "accept" {
		t.Fatalf("the approved listing, imported: got %q, want it accepted", imported)
	}

	withLink := listing("saw-2", "A saw like the one at https://shop.example.com/saw", listingsNow)
	got, in := decideListing(t, c, f, "carol", withLink)
	if got != "accept" {
		t.Fatalf("a listing with a link: got %q, want it accepted", got)
	}
	key := policytest.NewSender("carol").Signer.PublicKey()
	want := []contract.TicketDraft{{Subject: contract.Ref{Type: contract.RefEvent, Value: in.Event.ID},
		ReasonID: "content.link", Field: "content", Class: "review", Source: "policy", At: listingsNow,
		Refs: []contract.Ref{{Type: contract.RefKey, Value: key}, {Type: contract.RefAddress,
			Value: "30402:" + key + ":saw-2"}}}}
	if drafts := tray.take(); !reflect.DeepEqual(drafts, want) {
		t.Errorf("got drafts %+v, want %+v", drafts, want)
	}

	edit := listing("saw-2", "A saw, now with a case.", listingsNow.Add(time.Second))
	if got, _ := decideListing(t, c, f, "carol", edit); got != "accept" {
		t.Errorf("the day's one edit: got %q, want it accepted", got)
	}
	again := listing("saw-2", "A saw, with a case and a guard.", listingsNow.Add(2*time.Second))
	wantRefusal := "rate-limited: too many edits to this item today [quota.edits retry=50400]"
	if got, _ := decideListing(t, c, f, "carol", again); got != wantRefusal {
		t.Errorf("a second edit that day: got %q, want %q", got, wantRefusal)
	}
}

// TestThePluginRunsThePublicListingsTemplate: the plugin, run as a relay runs it with the template, the catalogue in
// force and a drafts folder, refuses a listing with a phone number in its description, and holds a new key's first
// listing for review.
func TestThePluginRunsThePublicListingsTemplate(t *testing.T) {
	folder := testkit.TempDir(t, map[string]string{"catalogue.json": listingsCatalogue})
	p := startPolicy(t, "--profile", publicListingsTemplate, "--state", t.TempDir(), "--catalogue",
		filepath.Join(folder, "catalogue.json"), "--drafts", filepath.Join(t.TempDir(), "drafts"))
	withNumber := signedEvent(t, "alice", 30402, listingsNow, sawTags("saw-1"), "Call 98765 43210 after six.")
	first := signedEvent(t, "bob", 30402, listingsNow, sawTags("saw-1"), "A sharp hand saw.")
	talk(t, p, []exchange{
		{"a listing with a phone number", newRequest(t, withNumber, listingsNow, homeAddress),
			refused(withNumber, "invalid: contact details aren't allowed [content.contact@content]")},
		{"a new key's first listing", newRequest(t, first, listingsNow, otherAddress),
			refused(first, "restricted: held for review [hold.new-key]")},
	})
	endQuietly(t, p)
}
