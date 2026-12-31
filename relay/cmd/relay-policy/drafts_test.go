package main

import (
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/spool"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// watchScreen is a text screen with made-up words only: long numbers, as "contact", and one watched word.
const watchScreen = `{"v": 1, "detectors": [
  {"id": "number", "type": "digits", "class": "contact"},
  {"id": "words", "type": "words", "class": "watched", "lists": ["words.en"]}],
 "lists": {"words.en": ["quibbet"]}}`

// contentRule reads notes' content with watchScreen, refusing the long numbers it finds and flagging the watched
// word, on the clock class "standard".
const contentRule = `{"rule": "content", "options": {"screen": "@lists/screen.json",
	"fields": [{"kinds": [1], "content": true}],
	"on": [{"classes": ["contact"], "action": "reject", "words": "contact details aren't allowed"},
	  {"classes": ["watched"], "action": "flag", "clock": "standard"}]}}`

// contentFlags writes a profile of the kinds and content rules, with the screen beside it, in a folder of its own,
// and gives the flags that name it, a new state folder and the drafts folder drafts.
func contentFlags(t *testing.T, drafts string) []string {
	t.Helper()
	profile := profileJSON(`"reasons": {"ruleRefs": true},`, kindsRule, contentRule)
	hookProfile(t, []byte(profile))
	folder := testkit.TempDir(t, map[string]string{
		"profile.json":      profile,
		"lists/screen.json": watchScreen,
	})
	return []string{"--profile", filepath.Join(folder, "profile.json"), "--state", t.TempDir(), "--drafts", drafts}
}

// TestTheProgramWritesAFlaggedEventsDraftsToItsSpool: a note the content rule flags is accepted, and its draft is in
// the drafts folder, a spool (package spool), for the moderation worker: about the note, for the rule and class that
// found the word and the field it's in, on the entry's clock class, from the policy, at the time the plugin decided,
// naming the note's author. The draft's file holds none of the note's text. A note the rule refuses for a number, and
// one it finds nothing in, add none.
func TestTheProgramWritesAFlaggedEventsDraftsToItsSpool(t *testing.T) {
	drafts := filepath.Join(t.TempDir(), "drafts")
	p := startPolicy(t, contentFlags(t, drafts)...)
	const text = "a quibbet, boxed, from flim's shed"
	flagged := note(t, "alice", clockAt(10, 0, 0), text)
	withNumber := note(t, "alice", clockAt(10, 1, 0), "a quibbet: call 1234 5678")
	plain := note(t, "alice", clockAt(10, 2, 0), "a lamp")
	talk(t, p, []exchange{
		{"a flagged note", newRequest(t, flagged, clockAt(10, 0, 0), homeAddress), accepted(flagged)},
		{"one with a number too", newRequest(t, withNumber, clockAt(10, 1, 0), homeAddress),
			refused(withNumber, "invalid: contact details aren't allowed [content.contact@content]")},
		{"one with nothing found", newRequest(t, plain, clockAt(10, 2, 0), homeAddress), accepted(plain)},
	})
	endQuietly(t, p)

	kept, err := spool.Open(drafts)
	if err != nil {
		t.Fatal(err)
	}
	defer kept.Close()
	entries, err := kept.List()
	if err != nil {
		t.Fatal(err)
	}
	want := contract.TicketDraft{Subject: contract.Ref{Type: contract.RefEvent, Value: flagged.ID},
		ReasonID: "content.watched", Field: "content", Class: "standard", Source: "policy", At: clockAt(10, 0, 0),
		Refs: []contract.Ref{{Type: contract.RefKey, Value: nostrtest.NewSigner("alice").PublicKey()}}}
	if len(entries) != 1 || entries[0].Err != nil || !reflect.DeepEqual(entries[0].Draft, want) {
		t.Fatalf("the spool holds %+v, want one draft %+v", entries, want)
	}
	file, err := os.ReadFile(filepath.Join(drafts, entries[0].Name+".json"))
	if err != nil {
		t.Fatal(err)
	}
	for _, part := range []string{text, "quibbet", "boxed", "flim"} {
		if strings.Contains(string(file), part) {
			t.Errorf("the draft's file %s holds the note's text %q", file, part)
		}
	}
}

// TestADraftThePluginCantWriteIsCountedAndLogged: when the drafts folder takes no file, a flagged note is still
// accepted, and the draft that can't be written is logged, without the folder's path or the note's text, and counted
// as an error in the hour's line.
func TestADraftThePluginCantWriteIsCountedAndLogged(t *testing.T) {
	drafts := filepath.Join(t.TempDir(), "drafts")
	p := startPolicy(t, contentFlags(t, drafts)...)
	first := note(t, "alice", clockAt(10, 0, 0), "a lamp, the first")
	talk(t, p, []exchange{{"a note, once the spool is open", newRequest(t, first, clockAt(10, 0, 0), homeAddress),
		accepted(first)}})
	if err := os.Chmod(drafts, 0o500); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.Chmod(drafts, 0o700) })
	flagged := note(t, "alice", clockAt(10, 30, 0), "a quibbet in a folder that takes no file")
	next := note(t, "alice", clockAt(11, 0, 0), "the first of the second hour")
	talk(t, p, []exchange{
		{"a flagged note", newRequest(t, flagged, clockAt(10, 30, 0), homeAddress), accepted(flagged)},
		{"11:00, which ends the first hour", newRequest(t, next, clockAt(11, 0, 0), homeAddress), accepted(next)},
	})
	log, status := p.end()
	want := "relay-policy: a ticket draft wasn't kept: openat: permission denied\n" +
		"relay-policy seconds=3600 accepted=2 held=0 refused.kinds=0 refused.content=0 refused.other_rules=0" +
		" errors=1\n"
	if status != 0 || log != want {
		t.Errorf("the program ended with status %d and the log\n%s\nwant 0 and\n%s", status, log, want)
	}
	if strings.Contains(log, drafts) || strings.Contains(log, "quibbet") {
		t.Errorf("the log %q names the folder or the note's text", log)
	}
}

// TestAProfileThatFlagsNeedsADraftsFolder: without --drafts, the plugin takes no drafts, so a profile whose content
// rule flags doesn't build, and the plugin doesn't start; a drafts folder others may write to is refused too, by its
// flag, without its path.
func TestAProfileThatFlagsNeedsADraftsFolder(t *testing.T) {
	open := t.TempDir()
	if err := os.Chmod(open, 0o777); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.Chmod(open, 0o700) })
	withoutDrafts := contentFlags(t, "")
	withoutDrafts = withoutDrafts[:len(withoutDrafts)-2]
	for _, each := range []struct {
		name string
		args []string
		log  string
	}{
		{"no drafts folder", withoutDrafts,
			"relay-policy: --profile: $.rules[1].options.on[1].action: a flag, in a program that takes no ticket drafts\n"},
		{"a drafts folder others may write to", contentFlags(t, open),
			"relay-policy: --drafts: a folder others than its owner may write to\n"},
	} {
		t.Run(each.name, func(t *testing.T) {
			log, status := startPolicy(t, each.args...).end()
			if status != 1 || log != each.log {
				t.Errorf("the program ended with status %d and the log %q, want 1 and %q", status, log, each.log)
			}
		})
	}
}
