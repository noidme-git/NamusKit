package main

import (
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/testkit"
)

func TestALineTheProgramCantReadIsRefusedAndTheNextIsAnswered(t *testing.T) {
	p := startPolicy(t, policyFlags(t, profileJSON("", kindsRule, datesRule))...)
	hello := note(t, "alice", clockAt(10, 0, 0), "hello")
	unsigned := hello
	unsigned.Sig = "not a signature"
	// A request exactly as long as the longest line the program reads, with its content as long as that takes.
	short := newRequest(t, note(t, "alice", clockAt(10, 0, 0), ""), clockAt(10, 0, 0), homeAddress)
	longest := note(t, "alice", clockAt(10, 0, 0), strings.Repeat("x", maxLine-len(short)))
	for _, bad := range []exchange{
		{"not JSON", "a line of text", failure("")},
		{"an empty line", "", failure("")},
		{"JSON that isn't a request", `{"type":"new"}`, failure("")},
		{"a request whose event isn't signed, which names the event", newRequest(t, unsigned, clockAt(10, 0, 0),
			homeAddress), failure(hello.ID)},
		{"a request from a client whose address isn't one", strings.Replace(newRequest(t, hello, clockAt(10, 0, 0),
			homeAddress), homeAddress, "2001:db8::zz", 1), failure(hello.ID)},
		{"a line a byte longer than the program reads, which it refuses unread", `{"event":{"id":"` + hello.ID +
			`"},"padding":"` + strings.Repeat("x", maxLine) + `"}`, failure("")},
	} {
		// FuzzServe's seeds hold each line and the request after it, but for the line longer than the program reads,
		// whose megabyte the seeds don't keep.
		if len(bad.line) <= maxLine {
			testkit.CheckSeeds(t, "FuzzServe",
				[]byte(bad.line+"\n"+newRequest(t, hello, clockAt(10, 0, 0), homeAddress)+"\n"))
		}
		talk(t, p, []exchange{bad, {"a request after " + bad.name, newRequest(t, hello, clockAt(10, 0, 0), homeAddress),
			accepted(hello)}})
	}
	talk(t, p, []exchange{{"a request as long as the longest line the program reads",
		newRequest(t, longest, clockAt(10, 0, 0), homeAddress), accepted(longest)}})
	endQuietly(t, p)
}

func TestARequestOfAnotherTypeIsRefusedUnlessTheProfileLeavesItUnanswered(t *testing.T) {
	hello := note(t, "alice", clockAt(10, 0, 0), "hello")
	after := note(t, "alice", clockAt(10, 0, 0), "the request after")
	// A request of a type the program has no rule for, about hello.
	other := strings.Replace(newRequest(t, hello, clockAt(10, 0, 0), homeAddress), `"type":"new"`, `"type":"lookup"`,
		1)
	testkit.CheckSeeds(t, "FuzzServe", []byte(other+"\n"+newRequest(t, after, clockAt(10, 0, 0), homeAddress)+"\n"))
	for _, each := range []struct {
		name, header string
		want         string // the reply to other, or "" for none
	}{
		{"a profile that leaves otherTypes out", "", failure(hello.ID)},
		{`a profile whose otherTypes is "reject"`, `"otherTypes": "reject",`, failure(hello.ID)},
		{`a profile whose otherTypes is "silent"`, `"otherTypes": "silent",`, ""},
	} {
		t.Run(each.name, func(t *testing.T) {
			p := startPolicy(t, policyFlags(t, profileJSON(each.header, kindsRule))...)
			p.send(other)
			if each.want != "" {
				if got := p.next(); got != each.want {
					t.Errorf("the reply to a request of another type:\n got %s\nwant %s", got, each.want)
				}
			}
			talk(t, p, []exchange{{"the request after it", newRequest(t, after, clockAt(10, 0, 0), homeAddress),
				accepted(after)}})
			endQuietly(t, p)
		})
	}
}
