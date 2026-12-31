package main

import (
	"encoding/hex"
	"net/netip"
	"path/filepath"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/staff"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// TestWhatTheCommandsWriteNamesNoOne: a member's session of every command but show -show, the one that names its
// case, and of the refusals of the protocol and of the worker, writes nothing to standard output or standard error
// that names a person or what they posted: no key, listing, event, network, device or blob of a case or an order,
// nothing of a request to vanish or of the evidence opened, and neither the member's key nor the evidence key.
func TestWhatTheCommandsWriteNamesNoOne(t *testing.T) {
	ticket := number.String()
	requestFile, request := vanishRequestFile(t)
	listing := nostr.Address{Kind: 30402, PubKey: seller, Identifier: "quokka-lantern"}.String()
	event := strings.Repeat("9c", 32)
	const (
		network  = "2001:db8:3:4::/64"
		material = "zanzibar quokka"
	)
	desk := &fakeDesk{
		queue: []staff.Queued{{Ticket: number, Kind: cases.Report, State: cases.Held, Subject: cases.SubjectAddress,
			Reason: "scam", Class: "standard", Opened: 1800000000, Promise: cases.Resolution, Due: 1801296000,
			Queue: "market"}},
		view:     sellersCase(),
		ticket:   vanished,
		evidence: staff.Evidence{Ref: "ref-1", Material: []byte(material)},
	}
	f := newFixture(t, desk)
	var written strings.Builder
	session := [][]string{
		{"queue"},
		{"show", ticket},
		{"approve", ticket},
		{"reject", ticket, "spam.repeat"},
		{"takedown", "-ban-author", ticket, "scam"},
		{"ban", ticket, "key", buyer, "scam"},
		{"ban", ticket, "network", network, "scam"},
		{"ban", ticket, "address", listing, "scam"},
		{"ban", ticket, "event", event, "scam"},
		{"ban", ticket, "hash", blob, "scam"},
		{"ban", ticket, "device", device, "scam"},
		{"vanish", requestFile},
		{"ticket", "-to", "reviewing", ticket},
		{"evidence", "open", "-out", filepath.Join(t.TempDir(), "piece"), ticket, "ref-1"},
		{"ban", ticket, "key", buyer},                            // no reason: the protocol refuses it
		{"ban", ticket, "held", event, "scam"},                   // a ban only the worker's plans give: refused
		{"ban", ticket, "network", "2001:db8:3:4::9/64", "scam"}, // host bits, which only the worker checks
	}
	for _, args := range session {
		got := f.run(t, args...)
		written.WriteString(got.stdout + got.stderr)
	}
	desk.err = strict.Problem("a case decided already: nothing changes it")
	for _, args := range session[2:] {
		got := f.run(t, args...)
		written.WriteString(got.stdout + got.stderr)
	}
	for _, said := range []string{ticket + ": approved", ticket + ": the network banned for scam",
		"modctl: ban: $.why: " + string(staff.NoValue), "modctl: approve: a case decided already"} {
		if !strings.Contains(normalized(written.String()), said) {
			t.Errorf("the session didn't say %q, so it didn't run as the test means:\n%s", said, written.String())
		}
	}

	never := &testkit.Never{}
	for name, value := range map[string]string{"the seller's key": seller, "the buyer's key": buyer,
		"the device": device, "the blob": blob, "the event": event,
		"the member's key":               hex.EncodeToString(nostrtest.SecretKey(memberSeed)),
		"the member's public key":        nostrtest.NewSigner(memberSeed).PublicKey(),
		"the evidence key":               hex.EncodeToString(evidenceKey(t).Bytes()),
		"the evidence key's public half": hex.EncodeToString(evidenceKey(t).PublicKey().Bytes())} {
		never.Key(name, value)
	}
	never.Text("the listing", listing)
	never.Address("the network", netip.MustParsePrefix(network).Addr())
	never.Event("the request to vanish", request.ID, request.Sig, request.PubKey, request.Tags, request.Content)
	never.Text("the evidence", material)
	never.Check(t, written.String())
}
