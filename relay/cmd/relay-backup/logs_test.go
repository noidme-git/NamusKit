package main

import (
	"context"
	"crypto/ecdh"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// TestTheLogHoldsNoKeyAddressCellOrWordOfASession runs the program through a session that reaches each line it logs:
// a backup made, and one whose export gives a line that isn't an event; a backup opened with the wrong key, and with
// the right one; a restore that stops at a state file that differs from the backup's copy; a dry run; and a restore.
// The events carry keys, cells and words, the state files keys, and the key files the backup key's halves; the log
// holds none of them, but counts, file names and fixed words.
func TestTheLogHoldsNoKeyAddressCellOrWordOfASession(t *testing.T) {
	never := &testkit.Never{}
	signers := map[string]nostrtest.Signer{}
	for _, name := range []string{"alice", "bob", "carol", "dave"} {
		signers[name] = nostrtest.NewSigner(name)
		never.Key(name+"'s key", signers[name].PublicKey())
	}
	dir := t.TempDir()
	state, backups := filepath.Join(dir, "state"), filepath.Join(dir, "backups")
	for _, folder := range []string{state, backups} {
		if err := os.Mkdir(folder, 0o700); err != nil {
			t.Fatal(err)
		}
	}
	keyFile := func(file, name string) string {
		key, err := ecdh.X25519().GenerateKey(rand.Reader)
		if err != nil {
			t.Fatal(err)
		}
		never.Key(name+"'s private half", hex.EncodeToString(key.Bytes()))
		never.Key(name+"'s public half", hex.EncodeToString(key.PublicKey().Bytes()))
		writeFile(t, filepath.Join(dir, file+".pub"), hex.EncodeToString(key.PublicKey().Bytes())+"\n")
		return writeFile(t, filepath.Join(dir, file), hex.EncodeToString(key.Bytes())+"\n")
	}
	private, wrong := keyFile("backup-key", "the backup key"), keyFile("another-key", "another key")

	line := func(name, signer string, kind nostr.Kind, tags [][]string, content string) (nostr.Event, string) {
		e, err := signers[signer].Sign(context.Background(), nostr.Event{CreatedAt: 1_766_000_000, Kind: kind,
			Tags: tags, Content: content})
		if err != nil {
			t.Fatal(err)
		}
		never.Event(name, e.ID, e.Sig, e.PubKey, e.Tags, e.Content)
		raw, err := json.Marshal(e)
		if err != nil {
			t.Fatal(err)
		}
		return e, string(raw)
	}
	_, bench := line("alice's listing", "alice", 30402, [][]string{{"d", "bench"}, {"title", "Weathered oak bench"},
		{"g", "u4pruydqqvj"}, {"p", signers["bob"].PublicKey()}}, "teak armrests, collect at the harbour")
	removed, lamp := line("bob's listing, taken down", "bob", 30402, [][]string{{"d", "lamp"},
		{"g", "gcpvj0e"}}, "brass reading lamp")
	_, deletion := line("alice's deletion", "alice", 5, [][]string{{"e", removed.ID}}, "")
	_, note := line("carol's note, of a kind not backed up", "carol", 1, [][]string{{"g", "u4pruyd"}},
		"lighthouse picnic")
	broken := `{"id":"` + signers["dave"].PublicKey() + `","content":"juniper elderflower"`
	never.Text("the broken line's words", "juniper elderflower")

	bansPath := writeFile(t, filepath.Join(state, "bans"), "")
	if err := banfile.NewWriter(bansPath, nil).Append(bans.Entry{Subject: bans.Event, Value: removed.ID,
		Why: "takedown", Ticket: "T-1", At: time.Unix(1_766_100_000, 0)}); err != nil {
		t.Fatal(err)
	}
	moderators := writeFile(t, filepath.Join(state, "moderators"), signers["alice"].PublicKey()+"\n")
	instanceFile := writeFile(t, filepath.Join(dir, "instance.json"), `{"v":1,"name":"sample",
 "host":{"provider":"example-cloud","region":"region-1","size":"small"},
 "hostnames":["relay.example.org"],
 "modules":[{"module":"policy","data":"/var/lib/policy","profile":"profiles/policy.json"}],
 "backup":{"target":"`+backups+`","key":"#secret:backup-key","kinds":[30402],"files":["`+bansPath+`","`+
		moderators+`"]},
 "secrets":{"backup-key":"`+private+`.pub"}}`)
	strfry, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	exports := writeFile(t, filepath.Join(dir, "events"), bench+"\n"+lamp+"\n"+deletion+"\n"+note+"\n")
	brokenExports := writeFile(t, filepath.Join(dir, "broken-events"), bench+"\n"+broken+"\n")
	t.Setenv(fakeImported, filepath.Join(dir, "imported"))
	at := time.Date(2026, 12, 24, 2, 0, 0, 0, time.UTC)
	sealed, archive := filepath.Join(backups, "20261224T020000Z.backup"), filepath.Join(dir, "archive.tar")
	restore := func(last ...string) []string {
		return append([]string{"restore", "-instance", instanceFile, "-strfry", strfry, "-archive", archive,
			"-bans", bansPath}, last...)
	}

	var log strings.Builder
	for _, step := range []struct {
		name    string
		exports string             // the file the fake strfry exports, where it does
		before  func(t *testing.T) // what the step changes before it runs, if anything
		args    []string
		status  int
		says    string // a part of what the step logs
	}{
		{"a backup", exports, nil, []string{"make", "-instance", instanceFile, "-strfry", strfry, "-work", dir}, 0,
			"backup 20261224T020000Z.backup: 3 events, 1 left out of kinds not asked for, 2 state files, "},
		{"a backup whose export gives a line that isn't an event", brokenExports, nil, []string{"make", "-instance",
			instanceFile, "-strfry", strfry, "-work", dir}, 1, "a line that isn't an event"},
		{"a backup opened with the wrong key", "", nil, []string{"open", "-key", wrong, "-in", sealed, "-out",
			archive}, 1, "a backup that doesn't open with this key under this name"},
		{"a backup opened", "", nil, []string{"open", "-key", private, "-in", sealed, "-out", archive}, 0, ""},
		{"a restore that finds a state file that differs from the backup's copy", "", func(t *testing.T) {
			writeFile(t, moderators, signers["carol"].PublicKey()+"\n")
		}, restore("-dry-run"), 1, "isn't the backup's copy"},
		{"a dry run, once the machine is lost", "", func(t *testing.T) {
			for _, path := range []string{bansPath, moderators} {
				if err := os.Remove(path); err != nil {
					t.Fatal(err)
				}
			}
		}, restore("-dry-run"), 0, "restore, a dry run: 2 events to import, 1 to leave out that "},
		{"a restore", "", nil, restore("-approved", "notes/restores.md:3"), 0,
			"restore: 2 events imported, 1 left out that "},
	} {
		if step.exports != "" {
			t.Setenv(fakeEvents, step.exports)
		}
		if step.before != nil {
			step.before(t)
		}
		status, stdout, stderr := command(at, step.args...)
		if status != step.status || !strings.Contains(stderr, step.says) {
			t.Fatalf("%s: status %d and the log %q, want %d and a log that says %q", step.name, status, stderr,
				step.status, step.says)
		}
		log.WriteString(stdout + stderr)
	}
	never.Check(t, log.String())
}
