package main

import (
	"bytes"
	"context"
	"crypto/ecdh"
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/bans"
)

// The fake strfry: this test binary, run again with fakeEvents set, prints that file's lines for a scan, and writes
// what an import reads to the file fakeImported names.
const (
	fakeEvents   = "RELAY_BACKUP_TEST_FAKE_EVENTS"
	fakeImported = "RELAY_BACKUP_TEST_FAKE_IMPORTED"
)

func TestMain(m *testing.M) {
	if events := os.Getenv(fakeEvents); events != "" {
		switch {
		case slices.Contains(os.Args[1:], "scan"):
			data, err := os.ReadFile(events)
			if err != nil {
				os.Exit(3)
			}
			os.Stdout.Write(data)
		case slices.Contains(os.Args[1:], "import"):
			data, err := io.ReadAll(os.Stdin)
			if err != nil || os.WriteFile(os.Getenv(fakeImported), data, 0o600) != nil {
				os.Exit(3)
			}
		default:
			os.Exit(2)
		}
		os.Exit(0)
	}
	os.Exit(m.Run())
}

// event is an event's line of a kind, its ID and author made from n.
func event(kind, n int, tags string) string {
	return fmt.Sprintf(`{"id":"%064x","pubkey":"%064x","created_at":%d,"kind":%d,"tags":%s,"content":"plinth","sig":"%0128x"}`,
		n, 1000+n, 1_766_000_000+n, kind, tags, n)
}

// writeFile writes text to a file only its owner may read, and returns its path.
func writeFile(t *testing.T, path, text string) string {
	t.Helper()
	if err := os.WriteFile(path, []byte(text), 0o600); err != nil {
		t.Fatal(err)
	}
	return path
}

// command runs the program with args, on a clock at at, and gives its exit status and what it wrote.
func command(at time.Time, args ...string) (int, string, string) {
	var stdout, stderr bytes.Buffer
	status := run(context.Background(), args, &stdout, &stderr, func() time.Time { return at })
	return status, stdout.String(), stderr.String()
}

func TestABackupMadeOpenedAndRestoredBringsBackNoRemovedListing(t *testing.T) {
	dir := t.TempDir()
	state, backups := filepath.Join(dir, "state"), filepath.Join(dir, "backups")
	for _, folder := range []string{state, backups} {
		if err := os.Mkdir(folder, 0o700); err != nil {
			t.Fatal(err)
		}
	}
	key, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	public := writeFile(t, filepath.Join(dir, "backup-key.pub"), hex.EncodeToString(key.PublicKey().Bytes())+"\n")
	private := writeFile(t, filepath.Join(dir, "backup-key"), hex.EncodeToString(key.Bytes())+"\n")

	kept, removed := event(30402, 1, `[["d","bench"]]`), event(30402, 2, `[["d","lamp"]]`)
	deletion := event(5, 3, `[["k","30402"]]`)
	bansPath := writeFile(t, filepath.Join(state, "bans"), "")
	if err := banfile.NewWriter(bansPath, nil).Append(bans.Entry{Subject: bans.Event, Value: fmt.Sprintf("%064x", 2),
		Why: "takedown", Ticket: "T-1", At: time.Unix(1_766_100_000, 0)}); err != nil {
		t.Fatal(err)
	}
	instanceFile := writeFile(t, filepath.Join(dir, "instance.json"), `{"v":1,"name":"sample",
 "host":{"provider":"example-cloud","region":"region-1","size":"small"},
 "hostnames":["relay.example.org"],
 "modules":[{"module":"policy","data":"/var/lib/policy","profile":"profiles/policy.json"}],
 "backup":{"target":"`+backups+`","key":"#secret:backup-key","kinds":[30402],"files":["`+bansPath+`"]},
 "secrets":{"backup-key":"`+public+`"}}`)
	strfry, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	t.Setenv(fakeEvents, writeFile(t, filepath.Join(dir, "events"), kept+"\n"+removed+"\n"+deletion+"\n"))
	imported := filepath.Join(dir, "imported")
	t.Setenv(fakeImported, imported)
	at := time.Date(2026, 12, 24, 2, 0, 0, 0, time.UTC)

	status, _, stderr := command(at, "make", "-instance", instanceFile, "-strfry", strfry, "-work", dir)
	if status != 0 {
		t.Fatalf("make: status %d, %s", status, stderr)
	}
	sealed := filepath.Join(backups, "20261224T020000Z.backup")
	if _, err := os.Stat(sealed); err != nil {
		t.Fatalf("make put no backup in the target folder: %v", err)
	}
	if strings.Contains(stderr, "plinth") {
		t.Errorf("make's log holds an event's contents")
	}

	archive := filepath.Join(dir, "archive.tar")
	status, _, stderr = command(at, "open", "-key", private, "-in", sealed, "-out", archive)
	if status != 0 {
		t.Fatalf("open: status %d, %s", status, stderr)
	}

	if err := os.Remove(bansPath); err != nil { // the machine is lost
		t.Fatal(err)
	}
	status, _, stderr = command(at, "restore", "-instance", instanceFile, "-strfry", strfry, "-archive", archive,
		"-bans", bansPath, "-dry-run")
	if status != 0 || !strings.Contains(stderr, "dry run") {
		t.Fatalf("restore's dry run: status %d, %s", status, stderr)
	}
	if _, err := os.Stat(imported); err == nil {
		t.Errorf("restore's dry run imported events")
	}
	if _, err := os.Stat(bansPath); err == nil {
		t.Errorf("restore's dry run put the ban list back")
	}
	status, _, stderr = command(at, "restore", "-instance", instanceFile, "-strfry", strfry, "-archive", archive,
		"-bans", bansPath, "-approved", "notes/restores.md:3")
	if status != 0 {
		t.Fatalf("restore: status %d, %s", status, stderr)
	}
	if !strings.Contains(stderr, "approved notes/restores.md:3") {
		t.Errorf("restore didn't log its approval: %s", stderr)
	}
	got, err := os.ReadFile(imported)
	if err != nil {
		t.Fatal(err)
	}
	if want := kept + "\n" + deletion + "\n"; string(got) != want {
		t.Errorf("imported\n%s\nwant\n%s", got, want)
	}
	if _, err := os.Stat(bansPath); err != nil {
		t.Errorf("the ban list didn't come back: %v", err)
	}
}

func TestTheCommandRefusesWhatItCantRun(t *testing.T) {
	dir := t.TempDir()
	noBackup := writeFile(t, filepath.Join(dir, "instance.json"), `{"v":1,"name":"sample",
 "host":{"provider":"example-cloud","region":"region-1","size":"small"},
 "hostnames":["relay.example.org"],
 "modules":[{"module":"policy","data":"/var/lib/policy","profile":"profiles/policy.json"}],
 "secrets":{}}`)
	at := time.Date(2026, 12, 24, 2, 0, 0, 0, time.UTC)
	for _, test := range []struct {
		name string
		args []string
		says string
	}{
		{"no command", nil, "usage"},
		{"an unknown command", []string{"wipe"}, "usage"},
		{"make with no instance", []string{"make", "-strfry", "/usr/bin/strfry", "-work", dir}, "-instance"},
		{"an instance with no backup", []string{"make", "-instance", noBackup, "-strfry", "/usr/bin/strfry",
			"-work", dir}, "no backup"},
		{"open with no key", []string{"open", "-in", "a", "-out", "b"}, "-key"},
		{"restore with no ban list", []string{"restore", "-instance", noBackup, "-strfry", "/usr/bin/strfry",
			"-archive", "a", "-dry-run"}, "-bans"},
		{"restore with no approval", []string{"restore", "-instance", noBackup, "-strfry", "/usr/bin/strfry",
			"-archive", "a", "-bans", "/var/lib/relay/bans"}, "--approved"},
		{"restore with a reference that isn't one", []string{"restore", "-instance", noBackup, "-strfry",
			"/usr/bin/strfry", "-archive", "a", "-bans", "/var/lib/relay/bans", "-approved", "soon"},
			"not an approval reference"},
	} {
		status, _, stderr := command(at, test.args...)
		if status != 2 || !strings.Contains(stderr, test.says) {
			t.Errorf("%s: status %d, %q; want 2, saying %q", test.name, status, stderr, test.says)
		}
	}
}
