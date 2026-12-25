package facts_test

import (
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/reload"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

func TestTheBanListFollowsItsFile(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	path := filepath.Join(t.TempDir(), "bans")
	if err := os.WriteFile(path, []byte("\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	reader, err := banfile.OpenReader(path, reload.Options{Now: clock.Now})
	if err != nil {
		t.Fatalf("OpenReader: %v", err)
	}
	o := options(t.TempDir(), clock)
	o.Bans = reader
	store := open(t, o)
	banned := func() bool {
		_, found := store.Bans().Match(bans.Key, bob.Signer.PublicKey(), clock.Now())
		return found
	}
	if banned() {
		t.Fatal("bob is banned before any ban")
	}
	ban := bans.Entry{Subject: bans.Key, Value: bob.Signer.PublicKey(), Why: "spam.repeat", Ticket: "T-1", At: noon}
	if err := banfile.NewWriter(path, nil).Append(ban); err != nil {
		t.Fatalf("Append: %v", err)
	}
	if banned() {
		t.Error("bob is banned before the reader's next look at the file")
	}
	clock.Advance(time.Second)
	if !banned() {
		t.Error("bob isn't banned once the reader looked at the file again")
	}
}
