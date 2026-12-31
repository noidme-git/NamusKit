package main

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/staff"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// vanishRequestFile is a request to vanish, signed, in a file of its own, as it reached the operator.
func vanishRequestFile(t *testing.T) (string, nostr.Event) {
	t.Helper()
	request, err := nostrtest.NewSigner("vanisher").Sign(t.Context(), nostr.Event{CreatedAt: 1800000000, Kind: 62,
		Tags: [][]string{{"relay", "ALL_RELAYS"}}, Content: "Goodbye"})
	if err != nil {
		t.Fatal(err)
	}
	raw, err := json.Marshal(request)
	if err != nil {
		t.Fatal(err)
	}
	file := filepath.Join(t.TempDir(), "vanish.json")
	if err := os.WriteFile(file, append(raw, '\n'), 0o600); err != nil {
		t.Fatal(err)
	}
	return file, request
}

// TestEachCommandReachesTheWorker: each command gives the worker's desk its order through the staff channel, for the
// member the worker's end says the session is for, with the values its command line gives, over a session the
// configured ssh command opens; and says what was done.
func TestEachCommandReachesTheWorker(t *testing.T) {
	ticket := number.String()
	requestFile, request := vanishRequestFile(t)
	out := filepath.Join(t.TempDir(), "ref-2.json")
	desk := &fakeDesk{
		queue: []staff.Queued{{Ticket: number, Kind: cases.Report, State: cases.Held, Subject: cases.SubjectAddress,
			Reason: "scam", Class: "standard", Opened: 1800000000, Promise: cases.Resolution, Due: 1801296000,
			Queue: "market"}},
		view:     staff.CaseView{Ticket: number, Kind: cases.Report, Trail: []staff.TrailStep{{State: cases.Held}}},
		ticket:   vanished,
		evidence: staff.Evidence{Ref: "ref-2", Material: []byte("an event, as it was")},
	}
	tests := []struct {
		name string
		args []string
		call string
		says string
	}{
		{"the queue", []string{"queue", "-state", "held", "-class", "standard", "-queue", "", "-queue", "market"},
			`queue staff:7f3a state=held class=standard queues=["" "market"]`,
			"ticket state kind subject reason class queue opened due\n" +
				ticket + " held report address scam standard market 2027-01-15T08:00:00Z resolution " +
				"2027-01-30T08:00:00Z"},
		{"a case", []string{"show", ticket}, "show staff:7f3a " + ticket, "ticket " + ticket + "\nkind report"},
		{"an approval", []string{"approve", ticket}, "approve staff:7f3a " + ticket, ticket + ": approved"},
		{"an approval of a ticket as a person types it", []string{"approve", strings.ToLower(ticket)},
			"approve staff:7f3a " + ticket, ticket + ": approved"},
		{"a rejection", []string{"reject", ticket, "spam.repeat"}, "reject staff:7f3a " + ticket + " why=spam.repeat",
			ticket + ": rejected for spam.repeat"},
		{"a takedown", []string{"takedown", ticket, "scam"},
			"takedown staff:7f3a " + ticket + " why=scam banAuthor=false", ticket + ": taken down for scam"},
		{"a takedown that bans its author", []string{"takedown", "-ban-author", ticket, "scam"},
			"takedown staff:7f3a " + ticket + " why=scam banAuthor=true",
			ticket + ": taken down for scam, and its author's key banned"},
		{"a ban", []string{"ban", ticket, "network", "2001:db8::/48", "scam"},
			"ban staff:7f3a " + ticket + " why=scam network=2001:db8::/48", ticket + ": the network banned for scam"},
		{"a vanishing", []string{"vanish", requestFile}, "vanish staff:7f3a kind=62 id=" + request.ID,
			vanished.String() + ": the request to vanish is carried out"},
		{"a move", []string{"ticket", "-to", "reviewing", ticket},
			"ticket staff:7f3a " + ticket + ` to=reviewing queue=""`, ticket + ": moved to reviewing"},
		{"a referral", []string{"ticket", "-queue", "market", ticket},
			"ticket staff:7f3a " + ticket + ` to= queue="market"`, ticket + ": referred to market"},
		{"a referral to the general queue", []string{"ticket", "-queue", "", ticket},
			"ticket staff:7f3a " + ticket + ` to= queue=""`, ticket + ": referred to the general queue"},
		{"evidence", []string{"evidence", "open", "-out", out, ticket, "ref-2"},
			"evidence staff:7f3a " + ticket + " ref=ref-2", ticket + ": evidence ref-2 written to " + out},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			desk.calls = nil
			f := newFixture(t, desk)
			got := f.run(t, test.args...)
			if got.status != 0 || got.stderr != "" {
				t.Fatalf("exited %d, saying %q; want 0 and nothing on standard error", got.status, got.stderr)
			}
			if !slices.Equal(desk.calls, []string{test.call}) {
				t.Errorf("the desk was called %q, want %q", desk.calls, test.call)
			}
			if !strings.Contains(normalized(got.stdout), normalized(test.says)) {
				t.Errorf("said %q, want %q", got.stdout, test.says)
			}
			if len(f.worker.dialed) != 1 || !slices.Equal(f.worker.dialed[0], sshCommand) {
				t.Errorf("opened sessions by %q, want one by %q", f.worker.dialed, sshCommand)
			}
		})
	}
	if material, err := os.ReadFile(out); err != nil || string(material) != "an event, as it was" {
		t.Errorf("the evidence's file holds %q (%v), want the material", material, err)
	}
}

// TestAQueueWithMoreSaysSo: a queue the worker cut at its most says there are more cases than it gives.
func TestAQueueWithMoreSaysSo(t *testing.T) {
	desk := &fakeDesk{}
	for index := range staff.MostQueued + 1 {
		desk.queue = append(desk.queue, staff.Queued{Ticket: cases.TicketNumberOf(strconv.Itoa(index)),
			Kind: cases.Report, State: cases.Acknowledged, Opened: 1800000000})
	}
	got := newFixture(t, desk).run(t, "queue")
	if got.status != 0 || !strings.Contains(got.stdout, "more cases await a decision than these") {
		t.Errorf("exited %d, saying %q; want 0, saying there are more", got.status, got.stdout)
	}
	empty := newFixture(t, &fakeDesk{}).run(t, "queue")
	if empty.status != 0 || normalized(empty.stdout) != "no case awaits a decision" {
		t.Errorf("for no case, exited %d, saying %q; want 0, saying so", empty.status, empty.stdout)
	}
}

// TestAnOrderThatRemovesNeedsAReason: a rejection, a takedown or a ban with no reason is refused as the protocol
// refuses it, at its path, before the member's holder signs anything: no session opens, and the command exits 2. A
// reason the protocol doesn't take is refused the same way.
func TestAnOrderThatRemovesNeedsAReason(t *testing.T) {
	ticket := number.String()
	tests := []struct {
		name  string
		args  []string
		error string
	}{
		{"a rejection with no reason", []string{"reject", ticket}, "reject: $.why: " + string(staff.NoValue)},
		{"a takedown with no reason", []string{"takedown", ticket}, "takedown: $.why: " + string(staff.NoValue)},
		{"a takedown that bans its author, with no reason", []string{"takedown", "-ban-author", ticket},
			"takedown: $.why: " + string(staff.NoValue)},
		{"a ban with no reason", []string{"ban", ticket, "key", key}, "ban: $.why: " + string(staff.NoValue)},
		{"a takedown for a reason that isn't one", []string{"takedown", ticket, "Scam!"},
			"takedown: $.why: " + string(staff.NotAReason)},
		{"a ban the worker's plans give", []string{"ban", ticket, "held", key, "scam"},
			"ban: $.ban.type: " + string(staff.NotABan)},
		{"a move to held", []string{"ticket", "-to", "held", ticket}, "ticket: $.to: " + string(staff.NotAMove)},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t, &fakeDesk{})
			f.holder.FailWith(errors.New("the test's holder signs nothing here"))
			got := f.run(t, test.args...)
			if got.status != 2 || !strings.Contains(got.stderr, "modctl: "+test.error) {
				t.Errorf("exited %d, saying %q; want 2, saying %q", got.status, got.stderr, test.error)
			}
			if len(f.worker.dialed) != 0 || got.stdout != "" {
				t.Errorf("opened %d sessions and said %q, want none and nothing", len(f.worker.dialed), got.stdout)
			}
		})
	}
}

// TestAWorkersRefusalFailsTheCommand: the worker's refusal fails the command in the worker's words, and exits 1.
func TestAWorkersRefusalFailsTheCommand(t *testing.T) {
	const held strict.Problem = "a case held for review: approve or reject decides it"
	f := newFixture(t, &fakeDesk{err: held})
	got := f.run(t, "ticket", "-to", "closed", number.String())
	if got.status != 1 || !strings.Contains(got.stderr, "modctl: ticket: "+string(held)) || got.stdout != "" {
		t.Errorf("exited %d, saying %q and %q; want 1, saying the refusal alone", got.status, got.stdout,
			got.stderr)
	}
}

// TestEachOrderIsSignedByTheMembersHolder: what the worker is sent is the member's requests, each an event of the
// staff channel's kind signed by the key the member's holder holds, made from the key file the configuration names.
// A holder that can't sign gives its error, and opens no session.
func TestEachOrderIsSignedByTheMembersHolder(t *testing.T) {
	f := newFixture(t, &fakeDesk{})
	if got := f.run(t, "approve", number.String()); got.status != 0 {
		t.Fatalf("exited %d, saying %q; want 0", got.status, got.stderr)
	}
	sent := strings.Split(strings.TrimSuffix(f.worker.sent(), "\n"), "\n")
	if len(sent) != 1 {
		t.Fatalf("sent %d lines, want one", len(sent))
	}
	event, err := nostr.ParseEvent([]byte(sent[0]))
	if err != nil || event.Kind != staff.RequestKind || event.PubKey != f.holder.PublicKey() || event.Verify() != nil {
		t.Errorf("sent %+v (%v), want an event of kind %d the member's holder signed", event, err, staff.RequestKind)
	}
	if !slices.Equal(f.given, []string{memberKeyFile()}) {
		t.Errorf("the holder was made from %d keys, want one: the member's key file's", len(f.given))
	}

	failing := newFixture(t, &fakeDesk{})
	failure := errors.New("the member's key is on a device that isn't plugged in")
	failing.holder.FailWith(failure)
	got := failing.run(t, "approve", number.String())
	if got.status != 1 || !strings.Contains(got.stderr, "modctl: approve: "+failure.Error()) {
		t.Errorf("with a holder that can't sign, exited %d, saying %q; want 1, saying why", got.status, got.stderr)
	}
	if len(failing.worker.dialed) != 0 {
		t.Errorf("with a holder that can't sign, opened %d sessions, want none", len(failing.worker.dialed))
	}
}

// TestTheMembersKeyIsReadAsASecret: the member's key file is read as package keyfile reads a secret, so one that
// others may read is refused before any session opens; and the holder the command makes from it signs as its key.
func TestTheMembersKeyIsReadAsASecret(t *testing.T) {
	f := newFixture(t, &fakeDesk{})
	if err := os.Chmod(filepath.Join(filepath.Dir(f.config), "member.key"), 0o644); err != nil {
		t.Fatal(err)
	}
	got := f.run(t, "approve", number.String())
	if got.status != 1 || !strings.Contains(got.stderr, string(keyfile.ErrMode)) {
		t.Errorf("with a key file others may read, exited %d, saying %q; want 1, saying so", got.status, got.stderr)
	}
	if len(f.given) != 0 || len(f.worker.dialed) != 0 {
		t.Errorf("made %d holders and opened %d sessions, want neither", len(f.given), len(f.worker.dialed))
	}

	key, err := keyfile.LoadFile(filepath.Join(filepath.Dir(newFixture(t, &fakeDesk{}).config), "member.key"))
	if err != nil {
		t.Fatal(err)
	}
	holder, err := localHolder(key)
	if err != nil || holder.PublicKey() != nostrtest.NewSigner(memberSeed).PublicKey() {
		t.Fatalf("localHolder = %v; want the holder of the member's key", err)
	}
	event, err := holder.Sign(t.Context(), nostr.Event{CreatedAt: now().Unix(), Kind: staff.RequestKind})
	if err != nil || event.Verify() != nil {
		t.Errorf("the holder signed %+v (%v), want an event that verifies", event, err)
	}
}
