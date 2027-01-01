package main

import (
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// rewrite gives the file at path text, and a modification time a second after the one it had, so a look at it sees
// the change whatever its size.
func rewrite(t *testing.T, path, text string) {
	t.Helper()
	before, err := os.Stat(path)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(text), 0o600); err != nil {
		t.Fatal(err)
	}
	at := before.ModTime().Add(time.Second)
	if err := os.Chtimes(path, at, at); err != nil {
		t.Fatal(err)
	}
}

// Rules the reload tests' profiles name.
const (
	// notesOnly takes text notes (kind 1) alone.
	notesOnly = `{"rule": "kinds", "options": {"accept": [1]}}`
	// reactionsOnly takes reactions (kind 7) alone.
	reactionsOnly = `{"rule": "kinds", "options": {"accept": [7]}}`
	// labelsOnly takes labels (kind 1985) alone.
	labelsOnly = `{"rule": "kinds", "options": {"accept": [1985]}}`
	// moderatorsLabel takes a label only from a key in the list file "moderators" beside the profile.
	moderatorsLabel = `{"rule": "authors", "options": {"authors": [{"kinds": [1985], "allow": "@moderators"}]}}`
	// oneSlot lets a key keep one live listing in each category.
	oneSlot = `{"rule": "quota", "options": {"kinds": [30402], "activePerCategory": 1}}`
	// inCatalogue takes a listing only in a leaf of the catalogue in force, with its parents.
	inCatalogue = `{"rule": "catalogue", "options": {"kinds": [30402]}}`
)

// jigsawsCatalogue is the catalogue's next edition, in which the saws are no leaf, as jigsaws are among them.
const jigsawsCatalogue = `{"v": 1, "version": 4, "namespace": "shop", "attributes": [],
	"categories": [{"id": "tools"}, {"id": "saws", "parent": "tools"}, {"id": "jigsaws", "parent": "saws"}]}`

func TestTheProgramLoadsItsRulesAgainWhenAFileTheyreMadeFromChanges(t *testing.T) {
	alice, bob := nostrtest.NewSigner("alice").PublicKey(), nostrtest.NewSigner("bob").PublicKey()
	hello := note(t, "alice", clockAt(10, 0, 0), "hello")
	again := note(t, "alice", clockAt(10, 0, 1), "hello again")
	bobsLabel := signedEvent(t, "bob", 1985, clockAt(10, 0, 0), [][]string{{"L", "shop"}}, "")
	bobsNext := signedEvent(t, "bob", 1985, clockAt(10, 0, 1), [][]string{{"L", "shop"}}, "")
	alicesLabel := signedEvent(t, "alice", 1985, clockAt(10, 0, 1), [][]string{{"L", "shop"}}, "")
	saw := sawListing(t, "alice", clockAt(10, 0, 0), "saw")
	plane := sawListing(t, "alice", clockAt(10, 0, 0), "plane")
	for _, each := range []struct {
		name          string
		files         map[string]string // the profile, "profile.json", and the files beside it
		withCatalogue bool              // whether --catalogue names "catalogue.json"
		before        []exchange
		changes       map[string]string // the files given new text
		after         []exchange        // a second or more after the program started, so a look is due
	}{
		{
			name:    "the profile",
			files:   map[string]string{"profile.json": profileJSON("", notesOnly)},
			before:  []exchange{{"a note", newRequest(t, hello, clockAt(10, 0, 0), homeAddress), accepted(hello)}},
			changes: map[string]string{"profile.json": profileJSON("", reactionsOnly)},
			after: []exchange{{"a note, once the profile takes reactions alone", newRequest(t, again,
				clockAt(10, 0, 1), homeAddress), refused(again, "blocked: kind 1 is not accepted by this relay")}},
		},
		{
			name: "a list file the profile names",
			files: map[string]string{"profile.json": profileJSON("", labelsOnly, moderatorsLabel),
				"moderators": alice + "\n" + bob + "\n"},
			before: []exchange{{"a moderator's label", newRequest(t, bobsLabel, clockAt(10, 0, 0), homeAddress),
				accepted(bobsLabel)}},
			changes: map[string]string{"moderators": alice + "\n"},
			after: []exchange{
				{"the label of a key taken off the list", newRequest(t, bobsNext, clockAt(10, 0, 1), homeAddress),
					refused(bobsNext, "restricted: only some authors may write this kind")},
				{"the label of a key still on it", newRequest(t, alicesLabel, clockAt(10, 0, 1), homeAddress),
					accepted(alicesLabel)},
			},
		},
		{
			name: "the catalogue in force",
			files: map[string]string{"profile.json": profileJSON("", kindsRule, oneSlot),
				"catalogue.json": catalogueJSON(3)},
			withCatalogue: true,
			before: []exchange{
				{"a key's first listing in the saws", newRequest(t, saw, clockAt(10, 0, 0), homeAddress),
					accepted(saw)},
				{"its second", newRequest(t, plane, clockAt(10, 0, 0), homeAddress),
					refused(plane, "blocked: too many live items in this category")},
			},
			changes: map[string]string{"catalogue.json": jigsawsCatalogue},
			after: []exchange{{"its second, once the saws are no leaf, so it takes no slot", newRequest(t, plane,
				clockAt(10, 0, 1), homeAddress), accepted(plane)}},
		},
	} {
		t.Run(each.name, func(t *testing.T) {
			folder := testkit.TempDir(t, each.files)
			args := []string{"--profile", filepath.Join(folder, "profile.json"), "--state", t.TempDir()}
			if each.withCatalogue {
				args = append(args, "--catalogue", filepath.Join(folder, "catalogue.json"))
			}
			p := startPolicy(t, args...)
			talk(t, p, each.before)
			for name, text := range each.changes {
				rewrite(t, filepath.Join(folder, name), text)
			}
			talk(t, p, each.after)
			endQuietly(t, p)
		})
	}
}

func TestAnOlderCatalogueNeverReplacesANewerOneWhileTheProgramRuns(t *testing.T) {
	jigsaw := func(d string) nostr.Event {
		return sawListing(t, "alice", clockAt(10, 0, 0), d, []string{"t", "jigsaws"})
	}
	firstJigsaw, secondJigsaw, thirdJigsaw := jigsaw("first"), jigsaw("second"), jigsaw("third")
	bobsJigsaw := sawListing(t, "bob", clockAt(10, 0, 1), "first", []string{"t", "jigsaws"})
	rules := profileJSON("", kindsRule, inCatalogue, oneSlot)
	saw := sawListing(t, "alice", clockAt(10, 0, 0), "saw")
	plane := sawListing(t, "alice", clockAt(10, 0, 0), "plane")
	broken := profileJSON("", `{"rule": "nonesuch", "options": {}}`)
	type step struct {
		changes   map[string]string // the files given new text before it
		exchanges []exchange        // each at least a second after the last step's, so a look is due
	}
	for _, each := range []struct {
		name      string
		catalogue string // the catalogue's text as the program starts
		steps     []step
		log       string
	}{
		{
			name:      "an older edition, sent again or restored",
			catalogue: jigsawsCatalogue,
			steps: []step{
				{exchanges: []exchange{
					{"a key's first listing in the jigsaws", newRequest(t, firstJigsaw, clockAt(10, 0, 0),
						homeAddress), accepted(firstJigsaw)},
					{"its second", newRequest(t, secondJigsaw, clockAt(10, 0, 0), homeAddress),
						refused(secondJigsaw, "blocked: too many live items in this category")},
				}},
				{changes: map[string]string{"catalogue.json": catalogueJSON(3)}, exchanges: []exchange{
					{"its second, once the edition before, which has no jigsaws, is written back", newRequest(t,
						secondJigsaw, clockAt(10, 0, 1), homeAddress),
						refused(secondJigsaw, "blocked: too many live items in this category")},
					{"another key's first in the jigsaws, which the catalogue rule still takes", newRequest(t,
						bobsJigsaw, clockAt(10, 0, 1), otherAddress), accepted(bobsJigsaw)},
				}},
				{exchanges: []exchange{
					{"its third, at the next look", newRequest(t, thirdJigsaw, clockAt(10, 0, 2), homeAddress),
						refused(thirdJigsaw, "blocked: too many live items in this category")},
				}},
			},
			log: "reload profile.json: kept the last good copy: --catalogue: $.version: " +
				"a version older than the one in force\n",
		},
		{
			name:      "a newer edition a broken profile kept from force",
			catalogue: catalogueJSON(3),
			steps: []step{
				{exchanges: []exchange{
					{"a key's first listing in the saws", newRequest(t, saw, clockAt(10, 0, 0), homeAddress),
						accepted(saw)},
					{"its second", newRequest(t, plane, clockAt(10, 0, 0), homeAddress),
						refused(plane, "blocked: too many live items in this category")},
				}},
				{changes: map[string]string{"catalogue.json": jigsawsCatalogue, "profile.json": broken},
					exchanges: []exchange{
						{"its second, once the profile is broken", newRequest(t, plane, clockAt(10, 0, 1), homeAddress),
							refused(plane, "blocked: too many live items in this category")},
					}},
				{changes: map[string]string{"catalogue.json": catalogueJSON(3), "profile.json": rules},
					exchanges: []exchange{
						{"its second, once the profile is mended and the edition in force written back", newRequest(t,
							plane, clockAt(10, 0, 2), homeAddress),
							refused(plane, "blocked: too many live items in this category")},
					}},
			},
			log: "reload profile.json: kept the last good copy: --profile: $.rules[0].rule: " +
				"a rule no package registered\n",
		},
	} {
		t.Run(each.name, func(t *testing.T) {
			folder := testkit.TempDir(t, map[string]string{"profile.json": rules, "catalogue.json": each.catalogue})
			p := startPolicy(t, "--profile", filepath.Join(folder, "profile.json"), "--state", t.TempDir(),
				"--catalogue", filepath.Join(folder, "catalogue.json"))
			for _, step := range each.steps {
				for name, text := range step.changes {
					rewrite(t, filepath.Join(folder, name), text)
				}
				talk(t, p, step.exchanges)
			}
			if log, status := p.end(); status != 0 || log != each.log {
				t.Errorf("the program ended with status %d and the log\n%s\nwant 0 and\n%s", status, log, each.log)
			}
		})
	}
}

// TestABanCountsFromTheNextEvent: an event banned while the program runs is refused from the very next request, not
// within a second of the ban: a moderator's takedown bans what it removes, then deletes it, and a copy sent again
// between two looks at the ban file would be stored with nothing left to delete it. It runs on the computer's own
// clock, which the looks are timed on in use.
func TestABanCountsFromTheNextEvent(t *testing.T) {
	folder := testkit.TempDir(t, map[string]string{"bans.jsonl": ""})
	banFile := filepath.Join(folder, "bans.jsonl")
	p := startPolicy(t, append(policyFlags(t, profileJSON("", notesOnly, bansRule)), "--bans", banFile,
		"--test-clock", "")...)
	now := time.Now()
	hello := note(t, "alice", now, "hello")
	talk(t, p, []exchange{{"a note", newRequest(t, hello, now, homeAddress), accepted(hello)}})
	if err := banfile.NewWriter(banFile, nil).Append(bans.Entry{Subject: bans.Event, Value: hello.ID, Why: "spam",
		Ticket: "T-1", At: now}); err != nil {
		t.Fatal(err)
	}
	talk(t, p, []exchange{{"the note sent again, once it's banned", newRequest(t, hello, now, homeAddress),
		refused(hello, "blocked: banned by the relay's moderators")}})
	endQuietly(t, p)
}

func TestABrokenProfileLeavesTheOldRulesAnswering(t *testing.T) {
	folder := testkit.TempDir(t, map[string]string{"profile.json": profileJSON("", notesOnly)})
	profile := filepath.Join(folder, "profile.json")
	p := startPolicy(t, "--profile", profile, "--state", t.TempDir())
	hello := note(t, "alice", clockAt(10, 0, 0), "hello")
	talk(t, p, []exchange{{"a note", newRequest(t, hello, clockAt(10, 0, 0), homeAddress), accepted(hello)}})

	rewrite(t, profile, profileJSON("", `{"rule": "nonesuch", "options": {}}`))
	again := note(t, "alice", clockAt(10, 0, 1), "hello again")
	reaction := signedEvent(t, "alice", 7, clockAt(10, 0, 1), nil, "+")
	talk(t, p, []exchange{
		{"a note, once the profile is broken", newRequest(t, again, clockAt(10, 0, 1), homeAddress), accepted(again)},
		{"a reaction, which the old rules refuse", newRequest(t, reaction, clockAt(10, 0, 1), homeAddress),
			refused(reaction, "blocked: kind 7 is not accepted by this relay")},
	})

	rewrite(t, profile, profileJSON("", reactionsOnly))
	mended := note(t, "alice", clockAt(10, 0, 2), "hello once more")
	another := signedEvent(t, "alice", 7, clockAt(10, 0, 2), nil, "++")
	talk(t, p, []exchange{
		{"a reaction, once the profile is mended", newRequest(t, another, clockAt(10, 0, 2), homeAddress),
			accepted(another)},
		{"a note, which the mended profile refuses", newRequest(t, mended, clockAt(10, 0, 2), homeAddress),
			refused(mended, "blocked: kind 1 is not accepted by this relay")},
	})

	log, status := p.end()
	want := "reload profile.json: kept the last good copy: --profile: $.rules[0].rule: a rule no package registered\n"
	if status != 0 || log != want {
		t.Errorf("the program ended with status %d and the log\n%s\nwant 0 and\n%s", status, log, want)
	}
}

func TestTheRefusalsOfARuleABuildAddsCountWithOtherRules(t *testing.T) {
	folder := testkit.TempDir(t, map[string]string{"profile.json": profileJSON("", notesOnly)})
	profile := filepath.Join(folder, "profile.json")
	p := startPolicy(t, "--profile", profile, "--state", t.TempDir())
	hello := note(t, "alice", clockAt(10, 0, 0), "hello")
	talk(t, p, []exchange{{"a note", newRequest(t, hello, clockAt(10, 0, 0), homeAddress), accepted(hello)}})
	rewrite(t, profile, profileJSON("", notesOnly, datesRule))
	old := note(t, "alice", clockAt(8, 0, 0), "made two hours before")
	next := note(t, "alice", clockAt(11, 0, 0), "the first of the second hour")
	talk(t, p, []exchange{
		{"a note the new dates rule refuses", newRequest(t, old, clockAt(10, 0, 1), homeAddress),
			refused(old, "invalid: dated too far in the past")},
		{"a note that ends the first hour", newRequest(t, next, clockAt(11, 0, 0), homeAddress), accepted(next)},
	})
	log, status := p.end()
	want := "relay-policy seconds=3600 accepted=1 held=0 refused.kinds=0 refused.other_rules=1 errors=0\n"
	if status != 0 || log != want {
		t.Errorf("the program ended with status %d and the log\n%s\nwant 0 and\n%s", status, log, want)
	}
}
