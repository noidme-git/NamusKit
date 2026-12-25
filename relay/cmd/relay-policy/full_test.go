package main

import (
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

func TestTheProgramRefusesWhatWouldGrowItsFactsOnceTheyreFull(t *testing.T) {
	inTheArea := [][]string{{"g", "u4pruyd"}}
	first := note(t, "alice", clockAt(10, 0, 0), "hello")
	second := note(t, "bob", clockAt(10, 0, 0), "hello from another key")
	firstHeld := signedEvent(t, "alice", 1, clockAt(10, 0, 0), inTheArea, "in the held area")
	secondHeld := signedEvent(t, "bob", 1, clockAt(10, 0, 0), inTheArea, "in the held area too")
	request := func(event nostr.Event) string { return newRequest(t, event, clockAt(10, 0, 0), homeAddress) }
	held := refused(firstHeld, "restricted: held for review [hold.area]")
	tests := []struct {
		name      string
		flag      string
		exchanges []exchange
		// log is what the program logs as its facts fill, without its last newline.
		log string
	}{
		{"facts", "--max-facts", []exchange{
			{"the first note, which makes the facts full", request(first), accepted(first)},
			{"a note the chain accepts", request(second), failure(second.ID)},
			{"a note the chain holds", request(secondHeld), failure(secondHeld.ID)},
		}, "relay-policy: the facts are full for the events the chain accepts: refusing them\n" +
			"relay-policy: the facts are full for the events the chain holds: refusing them"},
		{"held bytes", "--max-held-bytes", []exchange{
			{"the first held note, which makes the held bytes full", request(firstHeld), held},
			{"the same note again, which adds nothing", request(firstHeld), held},
			{"another note the chain holds", request(secondHeld), failure(secondHeld.ID)},
			{"a note the chain accepts", request(first), accepted(first)},
		}, "relay-policy: the facts are full for the events the chain holds: refusing them"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			p := runPolicy(t, append(policyFlags(t, profileJSON("", kindsRule, holdRule)), test.flag, "1")...)
			talk(t, p, test.exchanges)
			log, status := p.end()
			if status != 0 || log != test.log+"\n" {
				t.Errorf("the program ended with status %d and the log %q, want 0 and %q", status, log, test.log+"\n")
			}
		})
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
