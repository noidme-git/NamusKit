package main

import (
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/policy/facts"
)

// TestTheMailboxTemplateTakesGiftWrapsPastItsFactsBound: under the private mailbox's template, each gift wrap comes
// from a key made for it, which the facts first see as it comes. Past --max-facts they forget the keys they first saw
// longest ago, and the relay goes on taking every wrap: from a new key, from a key they keep, and days later. The
// counts of the hours before the last wrap give five accepted and no error.
func TestTheMailboxTemplateTakesGiftWrapsPastItsFactsBound(t *testing.T) {
	bob := nostrtest.NewSigner("bob").PublicKey()
	wrap := func(seed string, made time.Time) nostr.Event {
		return signedEvent(t, seed, 1059, made, [][]string{{"p", bob}}, "sealed")
	}
	now, later := clockAt(10, 0, 0), clockAt(10, 0, 0).Add(48*time.Hour)
	first, second, third := wrap("wrap one", now), wrap("wrap two", now), wrap("wrap three", now)
	fourth, again, days := wrap("wrap four", now), wrap("wrap four", now.Add(time.Second)), wrap("wrap five", later)
	p := runPolicy(t, append(mailboxFlags(t), "--max-facts", "3")...)
	talk(t, p, []exchange{
		{"a wrap from a key made for it", newRequest(t, first, now, homeAddress), accepted(first)},
		{"another", newRequest(t, second, now, homeAddress), accepted(second)},
		{"a third, which brings the facts to their bound", newRequest(t, third, now, homeAddress), accepted(third)},
		{"a wrap from a new key, past the bound", newRequest(t, fourth, now, homeAddress), accepted(fourth)},
		{"a wrap from a key the facts keep", newRequest(t, again, now.Add(time.Second), homeAddress), accepted(again)},
		{"a wrap from a new key two days later", newRequest(t, days, later, homeAddress), accepted(days)},
	})
	want := "relay-policy seconds=172800 accepted=5 held=0 refused.kinds=0 refused.dates=0 refused.tags=0 " +
		"refused.expiry=0 refused.size=0 refused.deletion=0 refused.rate=0 refused.other_rules=0 errors=0\n"
	if log, status := p.end(); status != 0 || log != want {
		t.Errorf("the program ended with status %d and the log %q, want 0 and %q", status, log, want)
	}
}

// TestTheProgramImportsAnApprovedEventWhateverItsBounds: an event a moderator approved passes its holds as the relay
// imports it through the plugin, and the plugin takes it past --max-facts and with its held events full, as it adds no
// fact.
func TestTheProgramImportsAnApprovedEventWhateverItsBounds(t *testing.T) {
	flags := policyFlags(t, profileJSON("", kindsRule, holdRule))
	state := flags[len(flags)-1]
	inTheArea := signedEvent(t, "alice", 1, clockAt(10, 0, 0), [][]string{{"g", "u4pruyd"}}, "in the held area")
	request := newRequest(t, inTheArea, clockAt(10, 0, 0), homeAddress)
	first := runPolicy(t, flags...)
	talk(t, first, []exchange{{"an event the profile holds", request,
		refused(inTheArea, "restricted: held for review [hold.area]")}})
	endQuietly(t, first)

	store, err := facts.Open(facts.Options{Dir: state})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := store.Approve(inTheArea.ID); err != nil {
		t.Fatalf("Approve: %v", err)
	}
	if err := store.Close(); err != nil {
		t.Fatal(err)
	}

	again := runPolicy(t, append(flags, "--max-facts", "1", "--max-held-bytes", "1")...)
	talk(t, again, []exchange{{"the approved event, as the relay imports it", request, accepted(inTheArea)}})
	endQuietly(t, again)
}

func TestTheProgramRefusesWhatItWouldHoldOnceItsHeldEventsAreFull(t *testing.T) {
	inTheArea := [][]string{{"g", "u4pruyd"}}
	first := note(t, "alice", clockAt(10, 0, 0), "hello")
	firstHeld := signedEvent(t, "alice", 1, clockAt(10, 0, 0), inTheArea, "in the held area")
	secondHeld := signedEvent(t, "bob", 1, clockAt(10, 0, 0), inTheArea, "in the held area too")
	request := func(event nostr.Event) string { return newRequest(t, event, clockAt(10, 0, 0), homeAddress) }
	held := refused(firstHeld, "restricted: held for review [hold.area]")
	p := runPolicy(t, append(policyFlags(t, profileJSON("", kindsRule, holdRule)), "--max-held-bytes", "1")...)
	talk(t, p, []exchange{
		{"the first held note, which makes the held bytes full", request(firstHeld), held},
		{"the same note again, which adds nothing", request(firstHeld), held},
		{"another note the chain holds", request(secondHeld), failure(secondHeld.ID)},
		{"a note the chain accepts", request(first), accepted(first)},
	})
	want := "relay-policy: the facts are full for the events the chain holds: refusing them\n"
	if log, status := p.end(); status != 0 || log != want {
		t.Errorf("the program ended with status %d and the log %q, want 0 and %q", status, log, want)
	}
}

func TestTheProgramRefusesBoundsBelowOne(t *testing.T) {
	for _, flag := range []string{"--max-facts", "--max-held-bytes"} {
		for _, value := range []string{"0", "-1", "many"} {
			t.Run(flag+" "+value, func(t *testing.T) {
				log, status := runPolicy(t, append(policyFlags(t, profileJSON("", kindsRule)), flag, value)...).end()
				if status != 2 || !strings.HasPrefix(log, usage+"\n") {
					t.Errorf("the program ended with status %d and the log %q, want 2 and the usage", status, log)
				}
			})
		}
	}
}
