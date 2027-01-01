package harness

import (
	"crypto/ecdh"
	"net/http"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
)

// The end of a listing's life, end to end: how each way a listing is removed reaches every part that serves it, and
// that none brings it back. Each flow runs as those of listings_flow_test.go do, on the fake here and on strfry in
// listings_e2e_test.go.

func TestATakedownRemovesAListingEverywhereOnTheFake(t *testing.T) {
	aTakedownRemovesAListingEverywhere(t, StartFake)
}

func TestASellersDeletionRemovesEveryVersionOnTheFake(t *testing.T) {
	aSellersDeletionRemovesEveryVersion(t, StartFake)
}

func TestARestoreBringsBackNoRemovedListingOnTheFake(t *testing.T) {
	aRestoreBringsBackNoRemovedListing(t, StartFake)
}

// aTakedownRemovesAListingEverywhere: a listing that links to another site is taken, and flagged, by the
// public-listings template as it ships, which opens a case for the moderators. A moderator finds the case with modctl,
// and takes the listing down for a reason: the relay serves it no more, a search finds it no more, neither it nor a new
// version of it comes back, its seller is told why, privately, and the operator's public label says only that it was
// removed.
//
// The takedown leaves the listing's photo: the worker works out no photos for a takedown yet, and reaches no blob
// server. So the moderator bans the photo with modctl, by its hash, for the same case, which takes it out of service and
// keeps it out; and the flow gives the blob server the worker's order to delete it, on its control socket.
func aTakedownRemovesAListingEverywhere(t *testing.T, start relayStarter) {
	const banned = "blocked: banned by the relay's moderators [bans."
	relay := start(t, moderated(t, marketOptions(t, "hold")))
	search, blobs := startSearch(t, relay), startBlobServer(t, relay)
	seller := nostrtest.NewSigner("market-seller")
	if answer := relay.Publish(t, signedBy(t, seller, 0, `{"name":"Asha"}`)); !answer.Accepted {
		t.Fatalf("a seller's profile: %+v, want it accepted", answer)
	}
	photo := jpegPhoto(t, 1)
	saw := signedListing(t, seller, "saw-1", "Hand saw", "A sharp saw, more at https://saws.example.com/one.",
		[]string{"image", blobs.take(t, seller, photo)})
	if answer := relay.Publish(t, saw); !answer.Accepted {
		t.Fatalf("a listing that links to another site: %+v, want it accepted", answer)
	}
	awaitOnly(t, search, saw)

	desk := startDesk(t, relay, search)
	ticket := desk.awaitTicket(t)
	if shown := desk.modctl(t, "show", "-show", ticket); !strings.Contains(shown, saw.ID) {
		t.Fatalf("the case is about another event than the listing:\n%s", shown)
	}
	desk.modctl(t, "takedown", ticket, removalReason)

	servesOnly(t, relay)
	if found := finds(t, search, "saw"); len(found) != 0 {
		t.Errorf("a search finds the listing taken down: %+v", found)
	}
	for what, listing := range map[string]nostr.Event{"the listing": saw,
		"a new version": laterVersion(t, seller, saw, "A sharp saw.")} {
		if answer := relay.Publish(t, listing); answer.Accepted || !strings.HasPrefix(answer.Text, banned) {
			t.Errorf("%s sent after the takedown: %+v, want it refused as banned", what, answer)
		}
	}

	labels := relay.Read(t, nostr.Filter{Kinds: []nostr.Kind{1985}}).Events
	if want := [][]string{{"L", labelNamespace}, {"l", "removed", labelNamespace}, {"e", saw.ID},
		{"a", addressOf(t, saw)}}; len(labels) != 1 || labels[0].PubKey != desk.operator || labels[0].Content != "" ||
		!reflect.DeepEqual(labels[0].Tags, want) {
		t.Errorf("the operator's labels are %+v, want one that says only %q", labels, want)
	}
	notice := desk.noticeTo(t, relay, "market-seller")
	for _, tag := range [][]string{{"ticket", ticket}, {"outcome", "removed"},
		{"reason", removalReason, removalTitle}} {
		if !slices.ContainsFunc(notice.Tags, func(got []string) bool { return slices.Equal(got, tag) }) {
			t.Errorf("the seller's notice says %+v, want %q among it", notice.Tags, tag)
		}
	}

	desk.modctl(t, "ban", ticket, "hash", hashOf(photo), removalReason)
	status := 0
	for began := time.Now(); status != http.StatusNotFound && time.Since(began) < answerWithin; time.Sleep(retryAfter) {
		status = blobs.get(t, photo).status // the server reads the ban list again within a second
	}
	if status != http.StatusNotFound {
		t.Errorf("the banned photo is served with %d, want 404", status)
	}
	if refused := blobs.upload(t, seller, photo); refused.status != http.StatusForbidden ||
		!strings.Contains(refused.reason, "[blob.banned") {
		t.Errorf("the banned photo sent again: %d (%s), want it refused as banned", refused.status, refused.reason)
	}
	if err := control.NewClient(blobs.control).DeleteBlob(t.Context(), hashOf(photo)); err != nil {
		t.Errorf("the order to delete the photo: %v", err)
	}
	if left := blobs.owned(t, seller); left != 0 {
		t.Errorf("the blob server holds %d photos of the seller's once theirs was deleted, want none", left)
	}
}

// aSellersDeletionRemovesEveryVersion: a seller deletes a listing they edited, by its address (NIP-09), as the
// public-listings template takes one: the relay serves no version, a search finds none, and neither version comes back
// when it's sent again, while the seller's other listing stays and a stranger's deletion of it is refused.
func aSellersDeletionRemovesEveryVersion(t *testing.T, start relayStarter) {
	const deleted = "deleted: user requested deletion"
	relay := start(t, marketOptions(t, "hold"))
	search := startSearch(t, relay)
	seller, stranger := nostrtest.NewSigner("market-seller"), nostrtest.NewSigner("market-stranger")
	first := signedListing(t, seller, "saw-1", "Hand saw", "A sharp saw.")
	edit := laterVersion(t, seller, first, "A sharp saw, barely used.")
	other := signedListing(t, seller, "saw-2", "Bow saw", "A bow saw.")
	for what, listing := range map[string]nostr.Event{"another listing": other, "a listing": first} {
		if answer := relay.Publish(t, listing); !answer.Accepted {
			t.Fatalf("%s: %+v, want it accepted", what, answer)
		}
	}
	if answer := relay.Publish(t, edit); !answer.Accepted {
		t.Fatalf("the listing's edit: %+v, want it accepted", answer)
	}
	awaitOnly(t, search, edit, other)

	if answer := relay.Publish(t, deletionOf(t, stranger, edit)); answer.Accepted {
		t.Errorf("a stranger's deletion of the listing: %+v, want it refused", answer)
	}
	if answer := relay.Publish(t, deletionOf(t, seller, edit)); !answer.Accepted {
		t.Fatalf("the seller's deletion: %+v, want it accepted", answer)
	}
	awaitOnly(t, search, other)
	servesOnly(t, relay, other)
	for what, version := range map[string]nostr.Event{"the first version": first, "the edit": edit} {
		if answer := relay.Publish(t, version); answer.Accepted || answer.Text != deleted {
			t.Errorf("%s sent again: %+v, want %q", what, answer, deleted)
		}
	}
	servesOnly(t, relay, other)
}

// aRestoreBringsBackNoRemovedListing: a relay is backed up with relay-backup, then loses its events, its ban list and
// its write policy's facts, and is restored from the backup, checked against the ban list kept elsewhere since. The
// listing no one removed comes back, as its seller signed it, and a search finds it; the one its seller deleted before
// the backup, and the one a moderator took down after it, which the backup holds, don't, and neither does when it's
// sent again.
func aRestoreBringsBackNoRemovedListing(t *testing.T, start relayStarter) {
	relay := start(t, moderated(t, marketOptions(t, "hold")))
	seller, another := nostrtest.NewSigner("market-seller"), nostrtest.NewSigner("market-other-seller")
	kept := signedListing(t, seller, "saw-1", "Hand saw", "A sharp saw.")
	withdrawn := signedListing(t, seller, "saw-2", "Bow saw", "A bow saw.")
	takenDown := signedListing(t, another, "saw-3", "Jig saw", "A jig saw, more at https://saws.example.com/one.")
	for what, event := range map[string]nostr.Event{"a listing": kept, "a listing its seller withdraws": withdrawn,
		"a listing to take down": takenDown} {
		if answer := relay.Publish(t, event); !answer.Accepted {
			t.Fatalf("%s: %+v, want it accepted", what, answer)
		}
	}
	if answer := relay.Publish(t, deletionOf(t, seller, withdrawn)); !answer.Accepted {
		t.Fatalf("the seller's deletion: %+v, want it accepted", answer)
	}

	backups := newBackups(t, relay)
	backups.make(t)
	t.Run("a takedown after the backup", func(t *testing.T) { // the services beside the relay stop as it ends
		desk := startDesk(t, relay, startSearch(t, relay))
		desk.modctl(t, "takedown", desk.awaitTicket(t), removalReason)
	})
	servesOnly(t, relay, kept)
	newerBans := readPath(t, relay.BanList())

	relay.WhileStopped(t, func() {
		wipe(t, relay.Database())
		wipe(t, relay.Facts())
		if err := os.Remove(relay.BanList()); err != nil {
			t.Fatal(err)
		}
	})
	servesOnly(t, relay)
	if log := backups.restore(t, newerBans); !strings.Contains(log, " 1 left out ") {
		t.Errorf("the restore says %q, want the listing taken down among what the backup held, and left out", log)
	}
	if err := writeFile(relay.BanList(), newerBans, 0o600); err != nil { // as relay-backup's doc has an operator do
		t.Fatal(err)
	}

	servesOnly(t, relay, kept)
	for what, sent := range map[string]struct {
		listing nostr.Event
		refusal string
	}{"the listing its seller deleted": {withdrawn, "deleted: user requested deletion"},
		"the listing taken down": {takenDown, "blocked: banned by the relay's moderators [bans."}} {
		if answer := relay.Publish(t, sent.listing); answer.Accepted || !strings.HasPrefix(answer.Text, sent.refusal) {
			t.Errorf("%s sent after the restore: %+v, want %q", what, answer, sent.refusal)
		}
	}
	awaitOnly(t, startSearch(t, relay), kept)
}

// backups is relay-backup run beside a relay, as its operator runs it: its program, and the folder that holds its
// instance file, its keys, the strfry program it runs and the backups it makes.
type backups struct {
	program, folder string
}

// newBackups sets relay-backup up beside relay: it backs up the kinds the kit's sample instance does, and the relay's
// ban list, to a folder, sealed to a key of the test's own.
func newBackups(t *testing.T, relay *Relay) backups {
	t.Helper()
	b := backups{program: built(t, "relay-backup"), folder: t.TempDir()}
	key, err := ecdh.X25519().NewPrivateKey(digestOf("market-backup"))
	if err != nil {
		t.Fatal(err)
	}
	if err := os.Mkdir(b.at("made"), 0o700); err != nil {
		t.Fatal(err)
	}
	// relay-backup runs strfry as one program, and here strfry is a command of several words.
	strfry := "#!/bin/sh\nexec '" + strings.Join(relay.Command(t), "' '") + "' \"$@\"\n"
	for name, file := range map[string]struct {
		data []byte
		mode os.FileMode
	}{
		"strfry":     {[]byte(strfry), 0o700},
		"backup.pub": {hexLine(key.PublicKey().Bytes()), 0o600},
		"backup.key": {hexLine(key.Bytes()), 0o600},
		"instance.json": {asJSON(t, map[string]any{"v": 1, "name": instanceName,
			"hostnames": []string{"relay.example.com"},
			"host":      map[string]string{"provider": "harness", "region": "local", "size": "test"},
			"modules":   []map[string]any{{"module": "policy", "data": policyData, "profile": profileName}},
			"secrets":   map[string]string{"backup": b.at("backup.pub")},
			"backup": map[string]any{"target": b.at("made"), "key": "#secret:backup", "kinds": []int{0, 1985, 30402},
				"files": []string{relay.BanList()}}}), 0o600},
	} {
		if err := writeFile(b.at(name), file.data, file.mode); err != nil {
			t.Fatal(err)
		}
	}
	return b
}

// at is the path of the file named in the folder.
func (b backups) at(name string) string {
	return filepath.Join(b.folder, name)
}

// make makes one backup, and opens it into its archive with the private half of its key, as its operator does off the
// server.
func (b backups) make(t *testing.T) {
	t.Helper()
	runOnce(t, b.program, "make", "-instance", b.at("instance.json"), "-strfry", b.at("strfry"), "-work", b.folder)
	made, err := filepath.Glob(b.at("made/*.backup"))
	if err != nil || len(made) != 1 {
		t.Fatalf("the target holds the backups %q (%v), want one", made, err)
	}
	runOnce(t, b.program, "open", "-key", b.at("backup.key"), "-in", made[0], "-out", b.at("archive.tar"))
}

// restore restores the archive, its events checked against the ban list bans holds, and gives what it logged.
func (b backups) restore(t *testing.T, bans []byte) string {
	t.Helper()
	if err := writeFile(b.at("newer-bans.jsonl"), bans, 0o600); err != nil {
		t.Fatal(err)
	}
	_, log := runOnce(t, b.program, "restore", "-instance", b.at("instance.json"), "-strfry", b.at("strfry"),
		"-archive", b.at("archive.tar"), "-bans", b.at("newer-bans.jsonl"), "-approved", "notes/restores.md:1")
	return log
}

// laterVersion is the listing with another description, dated a second after it, as its seller edits it.
func laterVersion(t *testing.T, seller nostrtest.Signer, listing nostr.Event, description string) nostr.Event {
	t.Helper()
	version, err := seller.Sign(t.Context(), nostr.Event{CreatedAt: listing.CreatedAt + 1, Kind: listing.Kind,
		Tags: listing.Tags, Content: description})
	if err != nil {
		t.Fatal(err)
	}
	return version
}

// deletionOf is author's deletion (NIP-09) of every version of the listing so far, by its address.
func deletionOf(t *testing.T, author nostrtest.Signer, listing nostr.Event) nostr.Event {
	t.Helper()
	request, err := author.Sign(t.Context(), nostr.Event{CreatedAt: listing.CreatedAt + 1, Kind: deletion,
		Tags: [][]string{{"a", addressOf(t, listing)}, {"k", "30402"}}})
	if err != nil {
		t.Fatal(err)
	}
	return request
}

// addressOf is the listing's address, as a tag names it.
func addressOf(t *testing.T, listing nostr.Event) string {
	t.Helper()
	address, isAddressed := listing.Address()
	if !isAddressed {
		t.Fatal("a listing with no address")
	}
	return address.String()
}

// servesOnly fails the test unless the relay serves each of listings, and no other listing.
func servesOnly(t *testing.T, relay *Relay, listings ...nostr.Event) {
	t.Helper()
	served := relay.Read(t, nostr.Filter{Kinds: []nostr.Kind{30402}}).Events
	if !sameEvents(served, listings) {
		t.Errorf("the relay serves %+v, want %+v alone", served, listings)
	}
}

// awaitOnly waits until a search for a saw finds each of listings, and nothing else, as the search relay follows its
// relay, and fails the test when it doesn't within answerWithin.
func awaitOnly(t *testing.T, search searchRelay, listings ...nostr.Event) {
	t.Helper()
	var found []nostr.Event
	for began := time.Now(); time.Since(began) < answerWithin; time.Sleep(2 * retryAfter) {
		if found = finds(t, search, "saw"); sameEvents(found, listings) {
			return
		}
	}
	t.Fatalf("the search finds %+v, want %+v alone", found, listings)
}

// sameEvents reports whether got holds the events of want, each as it was signed, and no other, in any order.
func sameEvents(got, want []nostr.Event) bool {
	ids := func(events []nostr.Event) []string {
		signed := make([]string, 0, len(events))
		for _, event := range events {
			if event.Verify() == nil {
				signed = append(signed, event.ID)
			}
		}
		return slices.Sorted(slices.Values(signed))
	}
	return len(got) == len(want) && slices.Equal(ids(got), ids(want))
}
