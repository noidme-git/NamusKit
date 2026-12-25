package rights_test

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/httpauth"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/rights"
)

// exportURL is the URL a person's app asks for an export at.
const exportURL = "https://relay.example.org" + rights.ExportPath

// exportWorld is a relayWorld with the operator's labels and bans about alice and bob, and one more report about
// alice, made at the clock's time, a minute into the day she asked to vanish on, whose reporter left a way back.
type exportWorld struct {
	*relayWorld
	aliceLabels []nostr.Event
	contact     cases.SealedRef
	lateReport  cases.Case
}

func newExportWorld(t *testing.T) *exportWorld {
	t.Helper()
	w := &exportWorld{relayWorld: newRelayWorld(t)}
	alice, bob := keyOf("alice"), keyOf("bob")
	label := func(about string, ago int64) nostr.Event {
		return signed(t, "operator", nostr.Event{CreatedAt: vanishedAt().Unix() - ago, Kind: 1985,
			Tags: [][]string{{"L", "moderation"}, {"l", "spam", "moderation"}, {"p", about}}})
	}
	w.aliceLabels = []nostr.Event{label(alice, 20), label(alice, 10)}
	w.labels[alice] = w.aliceLabels
	w.labels[bob] = []nostr.Event{label(bob, 30)}
	// The reporter's way back, Online material as intake keeps it; it even reads as an export does.
	w.contact = w.material.keep(t, "contact", `{"v":1,"from":"`+alice+`","expires":`+
		strconv.FormatInt(vanishedAt().Add(1000*time.Hour).Unix(), 10)+`,"parts":["e30="]}`)
	w.lateReport = w.cases.put(t, cases.Case{ID: "report-11", Kind: cases.Report, Reason: "harassment",
		Subject: cases.Subject{Type: cases.SubjectKey, Value: alice}, Reporter: w.contact,
		Evidence: []cases.SealedRef{"screenshot-2"}})
	w.relay.ban(t,
		bans.Entry{Subject: bans.Address, Value: "30402:" + alice + ":bike", Why: "fraud", Ticket: ticket("report-9")},
		bans.Entry{Subject: bans.Event, Value: w.note.ID, Why: "spam", Ticket: ticket("report-3")},
		bans.Entry{Subject: bans.Device, Value: firstDevice, Why: "ban-evasion", Ticket: "by-hand-1"},
		bans.Entry{Subject: bans.Key, Value: alice, Why: "order.court", Ticket: ticket("order-1")},
		bans.Entry{Subject: bans.Key, Value: bob, Why: "spam", Ticket: ticket("report-5")},
		bans.Entry{Subject: bans.Network, Value: "203.0.113.0/24", Why: "abuse", Ticket: "by-hand-2"},
	)
	return w
}

func TestAnExportLeavesTheReportersOut(t *testing.T) {
	w := newExportWorld(t)
	document := w.exportFor(t, "alice")
	for _, hidden := range []string{"contact-7", string(w.contact), "screenshot-2", "report-9", "report-11",
		"rights/earlier"} {
		if bytes.Contains(document, []byte(hidden)) {
			t.Errorf("the export holds %q; want no reporter, no evidence and no case's raw ID", hidden)
		}
	}
	shown := decodeExport(t, document)
	if tickets := ticketsOf(shown); !slices.Contains(tickets, ticket("report-9")) ||
		!slices.Contains(tickets, ticket("report-11")) {
		t.Errorf("the export's cases are %v; want the reports about alice, by their ticket numbers", tickets)
	}
}

func TestAnExportHoldsWhatTheOperatorHoldsAboutTheKey(t *testing.T) {
	w := newExportWorld(t)
	alice := keyOf("alice")
	shown := decodeExport(t, w.exportFor(t, "alice"))
	if shown.V != 1 || shown.Key != alice || shown.Made != w.clock.Now().Unix() {
		t.Errorf("the export is v %d, about %s, made at %d; want v 1, about alice, made now, %d", shown.V, shown.Key,
			shown.Made, w.clock.Now().Unix())
	}
	want := []string{ticket("report-9"), ticket("report-3"), ticket("rights/earlier"), ticket("report-11")}
	if got := ticketsOf(shown); !slices.Equal(got, want) {
		t.Errorf("the export's cases are %v; want %v: those about alice in the order they opened, but the order, "+
			"which an authority may keep from her, and the report about bob", got, want)
	}
	if len(shown.Cases) == len(want) {
		late, day := shown.Cases[3], vanishedAt().Unix()
		if late.Kind != "report" || late.Subject != "key" || late.Value != alice || late.Reason != "harassment" ||
			late.State != "received" || len(late.Trail) != 1 || late.Trail[0].State != "received" ||
			late.Trail[0].At != day {
			t.Errorf("the late report shows as %+v; want a received report about alice, for harassment, received "+
				"on the day it came, %d, not at its minute", late, day)
		}
	}

	var labels []string
	for _, raw := range shown.Labels {
		event, err := nostr.ParseEvent(raw)
		if err != nil {
			t.Fatalf("a label in the export isn't an event: %v", err)
		}
		labels = append(labels, event.ID)
	}
	if want := []string{w.aliceLabels[0].ID, w.aliceLabels[1].ID}; !slices.Equal(labels, want) {
		t.Errorf("the export's labels are %v; want alice's, %v", labels, want)
	}

	var bansShown []string
	for _, entry := range shown.Bans {
		bansShown = append(bansShown, entry.Subject+" "+entry.Value+" "+entry.Ticket)
		if entry.At != vanishedAt().Unix() {
			t.Errorf("the ban of %s shows as made at %d; want the day it was, %d", entry.Value, entry.At,
				vanishedAt().Unix())
		}
	}
	wantBans := []string{"address 30402:" + alice + ":bike " + ticket("report-9"), "event " + w.note.ID + " " +
		ticket("report-3"), "device " + firstDevice + " by-hand-1"}
	if !slices.Equal(bansShown, wantBans) {
		t.Errorf("the export's bans are %v; want %v: those on her cases' tickets and those of her addresses and "+
			"devices, but the ban an order made, bob's, and a network's", bansShown, wantBans)
	}

	registration := shown.Registration
	if !slices.Equal(registration.Devices, []string{firstDevice, secondDevice}) ||
		registration.First != vanishedAt().Add(-42*24*time.Hour).Unix() ||
		registration.Last != vanishedAt().Add(-24*time.Hour).Unix() {
		t.Errorf("the export's registration is %+v; want her two devices, and the days the relay first and last "+
			"saw her", registration)
	}
}

func TestAnExportIsSealedFromTheOperatorAndAnotherKeyCantOpenIt(t *testing.T) {
	w := newExportWorld(t)
	ctx, operator := context.Background(), w.operator.PublicKey()
	link, err := w.ask(t, "alice")
	if err != nil {
		t.Fatalf("Export: %v", err)
	}
	served, err := w.rights.Download(ctx, link.Path())
	if err != nil {
		t.Fatalf("Download: %v", err)
	}
	from, parts := partsOf(t, served)
	if from != operator {
		t.Errorf("the export names %s as its sealer; want the operator's key", from)
	}
	for _, part := range parts {
		if _, err := testMailbox("alice").OpenSealed(ctx, part, operator); err != nil {
			t.Errorf("alice can't open a part of her export as sealed from the operator's key: %v", err)
		}
		if _, err := testMailbox("bob").OpenSealed(ctx, part, operator); err == nil {
			t.Errorf("bob opened a part of alice's export")
		}
	}
}

func TestALargeExportIsSealedInPartsOfWholeCharacters(t *testing.T) {
	// A long label puts the end of every part inside its words, whatever comes before them. Parts of 65535 bytes, a
	// multiple of 3, all end at one place in a three-byte character, which the Devanagari rows move a byte at a time,
	// so the parts end inside a character in two of the three; and they end at each place in a four-byte one in turn.
	// 210,000 bytes of three-byte characters, and 264,000 of a four-byte one, a Brahmi letter.
	devanagari, brahmi := strings.Repeat("लेबल", 17_500), strings.Repeat("\U00011013", 66_000)
	tests := []struct {
		name   string
		labels []string // the words of each label about alice
	}{
		{"400 labels in ASCII", slices.Repeat([]string{strings.Repeat("a long label's words ", 15)}, 400)},
		{"a long label in Devanagari", []string{devanagari}},
		{"a long label in Devanagari, a byte later", []string{"a" + devanagari}},
		{"a long label in Devanagari, two bytes later", []string{"ab" + devanagari}},
		{"a long label of four-byte characters", []string{brahmi}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			w := newExportWorld(t)
			alice := keyOf("alice")
			var labels []nostr.Event
			for n, words := range test.labels {
				labels = append(labels, nostr.Event{ID: fmt.Sprintf("%064x", n), PubKey: w.operator.PublicKey(),
					CreatedAt: vanishedAt().Unix(), Kind: 1985, Tags: [][]string{{"p", alice}}, Content: words,
					Sig: strings.Repeat("0", 128)})
			}
			w.labels[alice] = labels
			link, err := w.ask(t, "alice")
			if err != nil {
				t.Fatalf("Export: %v", err)
			}
			served, err := w.rights.Download(context.Background(), link.Path())
			if err != nil {
				t.Fatalf("Download: %v", err)
			}
			_, parts := partsOf(t, served)
			if len(parts) < 2 {
				t.Fatalf("the export is in %d part; want it split", len(parts))
			}
			var document []byte
			for n, part := range parts {
				data, err := testMailbox("alice").OpenSealed(context.Background(), part, w.operator.PublicKey())
				if err != nil {
					t.Fatal(err)
				}
				switch {
				case len(data) > 65535:
					t.Errorf("part %d holds %d bytes; want 65535 at most, the most a NIP-44 payload seals", n,
						len(data))
				case !utf8.Valid(data):
					t.Errorf("part %d isn't UTF-8 on its own; want each part text, as NIP-44 seals text", n)
				case n < len(parts)-1 && len(data) < 65535-3:
					t.Errorf("part %d holds %d bytes; want it cut short only by a character that would cross "+
						"its end, 3 bytes at most", n, len(data))
				}
				document = append(document, data...)
			}
			shown := decodeExport(t, document)
			if len(shown.Labels) != len(labels) {
				t.Fatalf("the parts joined hold %d labels; want %d", len(shown.Labels), len(labels))
			}
			for n, raw := range shown.Labels {
				if event, err := nostr.ParseEvent(raw); err != nil || event.Content != labels[n].Content {
					t.Errorf("label %d joined again doesn't hold its words as they were (%v)", n, err)
				}
			}
		})
	}
}

func TestAnExportsLinkWorksForSevenDays(t *testing.T) {
	w := newExportWorld(t)
	link, err := w.ask(t, "alice")
	if err != nil {
		t.Fatalf("Export: %v", err)
	}
	if want := w.clock.Now().Add(7 * 24 * time.Hour); !link.Expires.Equal(want) {
		t.Errorf("the link expires at %v; want 7 days on, %v", link.Expires, want)
	}
	w.clock.Advance(7*24*time.Hour - time.Second)
	if _, err := w.rights.Download(context.Background(), link.Path()); err != nil {
		t.Errorf("Download a second before the link expires: %v; want the export", err)
	}
	w.clock.Advance(time.Second)
	if _, err := w.rights.Download(context.Background(), link.Path()); !errors.Is(err, rights.ErrExpired) {
		t.Errorf("Download once the link expired: %v; want ErrExpired", err)
	}
	for _, read := range w.material.readsOf() {
		if read.about != link.Ticket {
			t.Errorf("the sealed store read %s for case %v; want every read for the export's case, %v", read.ref,
				read.about, link.Ticket)
		}
	}
}

func TestAnExportAskedForAgainWhileItLastsIsTheSameOne(t *testing.T) {
	w := newExportWorld(t)
	first, err := w.ask(t, "alice")
	if err != nil {
		t.Fatalf("Export: %v", err)
	}
	w.clock.Advance(time.Hour)
	again, err := w.ask(t, "alice")
	if err != nil || again.Ticket != first.Ticket || again.Ref != first.Ref || !again.Expires.Equal(first.Expires) {
		t.Errorf("Export again = %+v, %v; want the same link, %+v", again, err, first)
	}
	if exports := len(w.material.ofKind(rights.ExportMaterial)); exports != 1 {
		t.Errorf("exports kept: %d; want 1", exports)
	}
	if c := w.cases.get(first.Ticket); c.Kind != cases.Rights || c.Reason != rights.ReasonExport ||
		c.State() != cases.Decided || c.Subject != (cases.Subject{Type: cases.SubjectKey, Value: keyOf("alice")}) {
		t.Errorf("the export's case is %+v; want a rights case about alice, decided", c)
	}
	if c := w.cases.get(first.Ticket); c.Class != rights.Class || !c.Due.Resolve.Equal(c.Opened().Add(30*day)) {
		t.Errorf("the export's case runs on class %q, due to be resolved %v; want the rights class, due 30 days "+
			"after it opened", c.Class, c.Due.Resolve)
	}
	w.clock.Advance(7 * 24 * time.Hour)
	later, err := w.ask(t, "alice")
	if err != nil || later.Ticket == first.Ticket || later.Ref == first.Ref {
		t.Errorf("Export once the first expired = %+v, %v; want a new one", later, err)
	}
}

func TestANewExportIsMadeWhenTheLastIsKeptDamaged(t *testing.T) {
	w := newExportWorld(t)
	first, err := w.ask(t, "alice")
	if err != nil {
		t.Fatalf("Export: %v", err)
	}
	w.material.spoil(first.Ref)
	if _, err := w.rights.Download(context.Background(), first.Path()); !errors.Is(err, rights.ErrDamaged) {
		t.Errorf("Download of a damaged export: %v; want ErrDamaged", err)
	}
	w.clock.Advance(time.Second) // a request made again, with a credential of its own
	again, err := w.ask(t, "alice")
	if err != nil || again.Ref == first.Ref {
		t.Errorf("Export once the last was damaged = %+v, %v; want a new one, so no fault keeps a person's "+
			"export from them", again, err)
	}
}

func TestAnExportIsMadeOnlyForACredentialTheKeySignedForIt(t *testing.T) {
	now := vanishedAt().Add(time.Minute)
	tests := []struct {
		name   string
		header string
		want   error
	}{
		{"no credential", "", httpauth.NoCredential},
		{"a credential for another URL", credentialFor(t, "alice", "https://relay.example.org/other", now),
			httpauth.WrongURL},
		{"a credential made an hour ago", credentialFor(t, "alice", exportURL, now.Add(-time.Hour)),
			httpauth.OutsideWindow},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			w := newExportWorld(t)
			casesBefore := len(w.cases.order)
			_, err := w.rights.Export(context.Background(), test.header,
				httpauth.Request{Method: "GET", URL: exportURL})
			if !errors.Is(err, rights.ErrCredential) || !errors.Is(err, test.want) {
				t.Errorf("Export: %v; want ErrCredential, for %v", err, test.want)
			}
			if len(w.cases.order) != casesBefore || len(w.material.ofKind(rights.ExportMaterial)) != 0 {
				t.Errorf("a refused credential opened a case or kept an export")
			}
		})
	}
}

func TestDownloadServesNothingButAnExport(t *testing.T) {
	w := newExportWorld(t)
	link, err := w.ask(t, "alice")
	if err != nil {
		t.Fatalf("Export: %v", err)
	}
	vanishing, err := w.rights.Vanish(context.Background(), vanishRequest(t, thisRelay))
	if err != nil {
		t.Fatalf("Vanish: %v", err)
	}
	record := w.cases.get(vanishing).Evidence[0]
	path := func(parts ...string) string { return strings.Join(append([]string{rights.ExportPath}, parts...), "/") }
	tests := []struct {
		name string
		path string
	}{
		{"no path", ""},
		{"the export's path alone", rights.ExportPath},
		{"a ticket and no reference", path(link.Ticket.String())},
		{"the reporter's way back, on the export's ticket", path(link.Ticket.String(), string(w.contact))},
		{"the reporter's way back, on the report's ticket", path(ticket("report-11"), string(w.contact))},
		{"a vanishing's record, on its ticket", path(vanishing.String(), string(record))},
		{"a reference to nothing, on the export's ticket", path(link.Ticket.String(), "ref-404")},
		{"the export's link with more after it", link.Path() + "/more"},
		{"a ticket that isn't one", path("not-a-ticket", string(link.Ref))},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if served, err := w.rights.Download(context.Background(), test.path); !errors.Is(err, rights.ErrNoExport) {
				t.Errorf("Download(%q) = %q, %v; want ErrNoExport", test.path, served, err)
			}
		})
	}
}

// exported is an export as a person's app reads it.
type exported struct {
	V     int
	Key   string
	Made  int64
	Cases []struct {
		Ticket, Kind, Subject, Value, Reason, Class, State string
		Due                                                struct{ Acknowledge, Resolve int64 }
		Trail                                              []struct {
			State string
			At    int64
		}
	}
	Labels []json.RawMessage
	Bans   []struct {
		Subject, Value, Why, Ticket string
		Lift                        bool
		At, Until                   int64
	}
	Registration struct {
		Devices     []string
		First, Last int64
	}
}

// decodeExport reads document as an export, refusing any field an export doesn't give.
func decodeExport(t *testing.T, document []byte) exported {
	t.Helper()
	decoder := json.NewDecoder(bytes.NewReader(document))
	decoder.DisallowUnknownFields()
	var shown exported
	if err := decoder.Decode(&shown); err != nil {
		t.Fatalf("the export doesn't read as one: %v\n%s", err, document)
	}
	return shown
}

// ticketsOf is the ticket numbers of an export's cases, in its order.
func ticketsOf(shown exported) []string {
	var tickets []string
	for _, c := range shown.Cases {
		tickets = append(tickets, c.Ticket)
	}
	return tickets
}

// ask asks for an export as seed's holder, with a credential signed now for exportURL.
func (w *world) ask(t *testing.T, seed string) (rights.Link, error) {
	t.Helper()
	return w.rights.Export(context.Background(), credentialFor(t, seed, exportURL, w.clock.Now()),
		httpauth.Request{Method: "GET", URL: exportURL})
}

// exportFor asks for an export as seed's holder, downloads it and opens it: the document, as JSON.
func (w *world) exportFor(t *testing.T, seed string) []byte {
	t.Helper()
	link, err := w.ask(t, seed)
	if err != nil {
		t.Fatalf("Export: %v", err)
	}
	served, err := w.rights.Download(context.Background(), link.Path())
	if err != nil {
		t.Fatalf("Download: %v", err)
	}
	_, parts := partsOf(t, served)
	var document []byte
	for _, part := range parts {
		data, err := testMailbox(seed).OpenSealed(context.Background(), part, w.operator.PublicKey())
		if err != nil {
			t.Fatalf("%s can't open a part of the export: %v", seed, err)
		}
		document = append(document, data...)
	}
	return document
}

// partsOf reads an export as Download serves it: the key it's sealed from, and its sealed parts, in order.
func partsOf(t *testing.T, served []byte) (string, []string) {
	t.Helper()
	var kept struct {
		V       int
		From    string
		Expires int64
		Parts   []string
	}
	decoder := json.NewDecoder(bytes.NewReader(served))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&kept); err != nil || kept.V != 1 || len(kept.Parts) == 0 {
		t.Fatalf("the export served is %s (%v); want {v, from, expires, parts}", served, err)
	}
	return kept.From, kept.Parts
}

// credentialFor is an Authorization header with the credential (NIP-98) seed's holder signed at for a GET of url.
func credentialFor(t *testing.T, seed, url string, at time.Time) string {
	t.Helper()
	event := signed(t, seed, nostr.Event{CreatedAt: at.Unix(), Kind: 27235,
		Tags: [][]string{{"u", url}, {"method", "GET"}}})
	raw, err := json.Marshal(event)
	if err != nil {
		t.Fatal(err)
	}
	return "Nostr " + base64.StdEncoding.EncodeToString(raw)
}
