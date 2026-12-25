package main

import (
	"path/filepath"
	"syscall"
	"testing"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

func TestAHangupBuildsTheRulesAndReadsTheBanFileAgainAtOnce(t *testing.T) {
	folder := testkit.TempDir(t, map[string]string{
		"profile.json": profileJSON("", notesOnly, bansRule),
		"bans.jsonl":   "",
	})
	profile, banFile := filepath.Join(folder, "profile.json"), filepath.Join(folder, "bans.jsonl")
	p := runPolicy(t, "--profile", profile, "--state", t.TempDir(), "--bans", banFile)
	hello := note(t, "alice", clockAt(10, 0, 0), "hello")
	talk(t, p, []exchange{{"a note", newRequest(t, hello, clockAt(10, 0, 0), homeAddress), accepted(hello)}})

	rewrite(t, profile, profileJSON("", reactionsOnly, bansRule))
	banned, err := bans.Parse(nil).Append(bans.Entry{Subject: bans.Key, Value: nostrtest.NewSigner("alice").PublicKey(),
		Why: "spam", Ticket: "T-1", At: clockAt(9, 0, 0)})
	if err != nil {
		t.Fatal(err)
	}
	rewrite(t, banFile, string(banned))
	again := note(t, "alice", clockAt(10, 0, 0), "hello again")
	reaction := signedEvent(t, "alice", 7, clockAt(10, 0, 0), nil, "+")
	talk(t, p, []exchange{
		{"a note in the same second, before any look is due", newRequest(t, again, clockAt(10, 0, 0), homeAddress),
			accepted(again)},
		{"a reaction in it, which the old rules refuse", newRequest(t, reaction, clockAt(10, 0, 0), homeAddress),
			refused(reaction, "blocked: kind 7 is not accepted by this relay")},
	})

	p.signal(syscall.SIGHUP)
	alicesReaction := signedEvent(t, "alice", 7, clockAt(10, 0, 0), nil, "++")
	bobsReaction := signedEvent(t, "bob", 7, clockAt(10, 0, 0), nil, "+")
	talk(t, p, []exchange{
		{"a banned key's reaction after the hangup, in the same second", newRequest(t, alicesReaction,
			clockAt(10, 0, 0), homeAddress), refused(alicesReaction, "blocked: banned by the relay's moderators")},
		{"another key's", newRequest(t, bobsReaction, clockAt(10, 0, 0), homeAddress), accepted(bobsReaction)},
	})
	log, status := p.end()
	if want := "reload profile.json: loaded again\nreload bans.jsonl: loaded again\n"; status != 0 || log != want {
		t.Errorf("the program ended with status %d and the log %q, want 0 and %q", status, log, want)
	}
}

func TestAHangupDoesntEndTheProgram(t *testing.T) {
	p := startPolicy(t, policyFlags(t, profileJSON("", notesOnly))...)
	hello := note(t, "alice", clockAt(10, 0, 0), "hello")
	talk(t, p, []exchange{{"a note, once the program has started", newRequest(t, hello, clockAt(10, 0, 0),
		homeAddress), accepted(hello)}})
	p.signal(syscall.SIGHUP)
	endQuietly(t, p)
}
