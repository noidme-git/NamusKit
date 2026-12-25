package main

import (
	"net/netip"
	"path/filepath"
	"strings"
	"syscall"
	"testing"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// sessionKinds takes text notes (kind 1), labels (kind 1985) and listings (kind 30402).
const sessionKinds = `{"rule": "kinds", "options": {"accept": [1, 1985, 30402]}}`

// carried adds to never what event carries: its ID, its signature, its author, its tags' values and its content.
func carried(never *testkit.Never, name string, event nostr.Event) {
	never.Key(name+"'s ID", event.ID)
	never.Key(name+"'s signature", event.Sig)
	never.Key(name+"'s author", event.PubKey)
	never.Tags(name+"'s tags", event.Tags)
	never.Text(name+"'s content", event.Content)
}

// TestTheLogHoldsNoKeyAddressCellOrWordOfASession runs the program through a session that reaches every line it
// logs: each rule's refusal, a hold, the facts filling, a line it can't read, a request of another type and one too
// long, a list file the profile names that breaks and is mended, a ban file with a line that isn't an entry, and the
// hour's counts. The requests carry keys, addresses, cells and words, and the files keys and words; the log holds
// none of them, nor a file's path, but counts, rule IDs, file names, JSON paths and fixed words.
func TestTheLogHoldsNoKeyAddressCellOrWordOfASession(t *testing.T) {
	key := func(seed string) string { return nostrtest.NewSigner(seed).PublicKey() }
	never := &testkit.Never{}
	for _, seed := range []string{"alice", "bob", "carol", "dave", "erin", "frank", "grace", "henry"} {
		never.Key(seed+"'s key", key(seed))
	}
	for _, address := range []string{homeAddress, neighbourAddress, otherAddress, shopAddress, cafeAddress} {
		never.Address("a client's address", netip.MustParseAddr(address))
	}

	ban := bans.Entry{Subject: bans.Key, Value: key("erin"), Why: "fraud", Ticket: "T-77", At: clockAt(9, 0, 0)}
	banned, err := bans.Parse(nil).Append(ban)
	if err != nil {
		t.Fatal(err)
	}
	folder := testkit.TempDir(t, map[string]string{
		"profile.json": profileJSON("", sessionKinds, datesRule, bansRule, moderatorsLabel, networkQuotaRule,
			holdRule),
		"moderators": key("carol") + "\n",
		"bans.jsonl": string(banned),
	})
	profile, moderators := filepath.Join(folder, "profile.json"), filepath.Join(folder, "moderators")
	banFile, state := filepath.Join(folder, "bans.jsonl"), t.TempDir()
	p := runPolicy(t, "--profile", profile, "--state", state, "--bans", banFile, "--max-held-bytes", "1")

	event := func(name, seed string, kind nostr.Kind, second int, tags [][]string, content string) nostr.Event {
		e := signedEvent(t, seed, kind, clockAt(10, 0, second), tags, content)
		carried(never, name, e)
		return e
	}
	quokka := event("a note", "alice", 1, 0, nil, "quokka plinth")
	theodolite := event("a listing", "bob", 30402, 0, [][]string{{"d", "theodolite"},
		{"title", "Vintage theodolite"}, {"g", "u4pruydqqvj"}, {"p", key("dave")}}, "brass walnut tripod")
	sextant := event("a second new key's listing", "frank", 30402, 1, [][]string{{"d", "sextant"},
		{"title", "Antique sextant"}}, "polished sextant")
	flag := event("a moderator's label", "carol", 1985, 1, [][]string{{"L", "shop"}, {"l", "flagged", "shop"},
		{"e", theodolite.ID}}, "")
	notModerator := event("another key's label", "dave", 1985, 1, [][]string{{"L", "shop"},
		{"e", quokka.ID}}, "")
	fromBanned := event("a banned key's note", "erin", 1, 1, nil, "counterfeit wristwatches")
	stale := signedEvent(t, "alice", 1, clockAt(8, 0, 0), nil, "stale crumpets")
	carried(never, "an old note", stale)
	reaction := event("a reaction", "alice", 7, 1, [][]string{{"e", quokka.ID}, {"p", key("alice")}}, "+")
	held := event("a note in the held area", "carol", 1, 2, [][]string{{"g", "u4pruyd"}}, "lighthouse rendezvous")
	unheld := event("a note held as the facts are full", "grace", 1, 2, [][]string{{"g", "u4pruydqqvj"}},
		"gramophone bargain")
	unreadable := `{"type":"new","event":{"pubkey":"` + key("alice") + `","content":"juniper elderflower"`
	never.Text("the unreadable line's words", "juniper elderflower")
	otherType := strings.Replace(newRequest(t, quokka, clockAt(10, 0, 2), homeAddress), `"type":"new"`,
		`"type":"lookup"`, 1)
	tooLong := `{"type":"new","event":{"pubkey":"` + key("henry") + `","content":"` +
		strings.Repeat("zeppelin ", maxLine/len("zeppelin ")+1) + `"}}`
	never.Text("the long line's words", "zeppelin")
	talk(t, p, []exchange{
		{"a note", newRequest(t, quokka, clockAt(10, 0, 0), homeAddress), accepted(quokka)},
		{"a new key's listing", newRequest(t, theodolite, clockAt(10, 0, 0), neighbourAddress), accepted(theodolite)},
		{"a second new key's listing from the /64", newRequest(t, sextant, clockAt(10, 0, 1), homeAddress),
			refused(sextant, tooManyNewKeys)},
		{"a moderator's label", newRequest(t, flag, clockAt(10, 0, 1), otherAddress), accepted(flag)},
		{"another key's label", newRequest(t, notModerator, clockAt(10, 0, 1), otherAddress),
			refused(notModerator, "restricted: only some authors may write this kind")},
		{"a banned key's note", newRequest(t, fromBanned, clockAt(10, 0, 1), shopAddress),
			refused(fromBanned, "blocked: banned by the relay's moderators")},
		{"an old note", newRequest(t, stale, clockAt(10, 0, 1), homeAddress),
			refused(stale, "invalid: dated too far in the past")},
		{"a reaction", newRequest(t, reaction, clockAt(10, 0, 1), homeAddress),
			refused(reaction, "blocked: kind 7 is not accepted by this relay")},
		{"a note in the held area", newRequest(t, held, clockAt(10, 0, 2), shopAddress),
			refused(held, "restricted: held for review [hold.area]")},
		{"a note held once the facts are full", newRequest(t, unheld, clockAt(10, 0, 2), cafeAddress),
			failure(unheld.ID)},
		{"a line the program can't read", unreadable, failure("")},
		{"a request of another type", otherType, failure(quokka.ID)},
		{"a line too long", tooLong, failure("")},
	})

	rewrite(t, moderators, strings.ToUpper(key("carol"))+" walrus\n")
	never.Text("the list file's broken line", "walrus")
	rewrite(t, banFile, string(banned)+"junk "+key("erin")+" quarantine\n")
	never.Text("the ban file's broken line", "quarantine")
	p.signal(syscall.SIGHUP)
	kippers := event("a note as the list breaks", "alice", 1, 3, nil, "kippers")
	talk(t, p, []exchange{{"a note, which the rules built before answer", newRequest(t, kippers, clockAt(10, 0, 3),
		homeAddress), accepted(kippers)}})
	rewrite(t, moderators, key("carol")+"\n")
	p.signal(syscall.SIGHUP)
	teacakes := event("a note as the list is mended", "alice", 1, 4, nil, "teacakes")
	scones := signedEvent(t, "alice", 1, clockAt(11, 0, 0), nil, "scones")
	carried(never, "the hour's last note", scones)
	talk(t, p, []exchange{
		{"a note, once the list is mended", newRequest(t, teacakes, clockAt(10, 0, 4), homeAddress),
			accepted(teacakes)},
		{"a note that ends the hour", newRequest(t, scones, clockAt(11, 0, 0), homeAddress), accepted(scones)},
	})

	log, status := p.end()
	if status != 0 {
		t.Errorf("the program ended with status %d, want 0; it logged:\n%s", status, log)
	}
	// The lines the session reaches, so a log that held nothing at all can't pass for a log that holds nothing
	// private.
	for _, want := range []string{
		"relay-policy: the facts are full for the events the chain holds: refusing them\n",
		"reload profile.json: kept the last good copy: --profile: $.rules[3].",
		"banfile bans.jsonl: skipped 1 line",
		"reload bans.jsonl: loaded again\n",
		"reload profile.json: loaded again\n",
		"relay-policy seconds=3600 accepted=5 held=1 ",
	} {
		if !strings.Contains(log, want) {
			t.Errorf("the log holds no %q:\n%s", want, log)
		}
	}
	never.Check(t, log)
	for _, path := range []string{folder, state} {
		if strings.Contains(log, path) {
			t.Errorf("the log names a file's path, %s:\n%s", path, log)
		}
	}
}
