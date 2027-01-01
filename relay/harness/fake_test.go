package harness

import (
	"context"
	"encoding/json"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/policy/facts"
)

// TestTheFakeKeepsWhatStrfryKeeps holds the fake to the facts file: each store case recorded of strfry but those of
// events that expire, which the fake doesn't sweep out, sent to a fake of its own, is answered as strfry answers it,
// and leaves the same events.
func TestTheFakeKeepsWhatStrfryKeeps(t *testing.T) {
	cases, replayed := storeCases(t), 0
	for name, strfry := range readFactsFile(t).stores {
		if cases[name].expires() {
			continue
		}
		replayed++
		t.Run(name, func(t *testing.T) {
			relay := StartFake(t, Options{})
			var got storeOutcome
			for _, step := range cases[name].input.Steps {
				answer := relay.Publish(t, step.Event)
				got.answers = append(got.answers, storeAnswer{Accepted: answer.Accepted, Message: answer.Text})
			}
			var ids []string
			for _, event := range relay.Read(t, nostr.Filter{}).Events {
				ids = append(ids, event.ID)
			}
			var err error
			if got.stored, err = cases[name].steps(ids); err != nil {
				t.Fatal(err)
			}
			if !slices.Equal(got.answers, strfry.answers) {
				t.Errorf("answered %+v, and strfry %+v", got.answers, strfry.answers)
			}
			// The two order the events of one second otherwise, as StartFake says.
			if !slices.Equal(slices.Sorted(slices.Values(got.stored)), slices.Sorted(slices.Values(strfry.stored))) {
				t.Errorf("keeps steps %v, and strfry %v", got.stored, strfry.stored)
			}
		})
	}
	if replayed == 0 {
		t.Error("the facts file records no store case but those of events that expire")
	}
}

// heldNotes is a write policy that takes notes (kind 1) alone, and holds each key's first for review.
const heldNotes = `{"v":1,"reasons":{"ruleRefs":true},"rules":[{"rule":"kinds","options":{"accept":[1]}},
	{"rule":"hold","options":{"kinds":[1],"when":{"newKey":{"first":1}}}}]}`

// TestTheFakeRunsTheWritePolicyForAClientAndNotForAnImport: the relay's real write policy, started by the plugin the
// render wrote, answers a client's event, and the event it holds stays in its facts while the relay is stopped; an
// import never reaches it (import-calls-the-plugin), and an event the relay holds is answered before it's asked.
func TestTheFakeRunsTheWritePolicyForAClientAndNotForAnImport(t *testing.T) {
	relay := StartFake(t, Options{Profile: []byte(heldNotes)})
	now := time.Now().Unix()
	first, reaction := signedProbe(t, 1, now, "a first note"), signedProbe(t, 7, now, "+")

	if answer := relay.Publish(t, reaction); answer.Accepted || !strings.Contains(answer.Text, "kind 7 is not accepted") {
		t.Errorf("a reaction: %+v, want the policy's refusal", answer)
	}
	if answer := relay.Publish(t, first); answer.Accepted || answer.Text != "restricted: held for review [hold.new-key]" {
		t.Errorf("a key's first note: %+v, want it held", answer)
	}
	var held facts.HeldEvent
	relay.WhileStopped(t, func() {
		store, err := facts.Open(facts.Options{Dir: relay.Facts()})
		if err != nil {
			t.Fatal(err)
		}
		defer store.Close()
		if held, err = store.Approve(first.ID); err != nil {
			t.Fatal(err)
		}
	})
	relay.Run(t, append(held.Raw, '\n'), "import")
	if got := relay.Read(t, nostr.Filter{IDs: []string{first.ID}}).Events; len(got) != 1 ||
		!reflect.DeepEqual(got[0], first) {
		t.Errorf("the relay serves %+v, want the note as it was signed", got)
	}
	if answer := relay.Publish(t, first); !answer.Accepted || answer.Text != "duplicate: have this event" {
		t.Errorf("the note sent again: %+v, want a duplicate", answer)
	}
}

// TestTheFakesCommandLineRunsAsAProgram: the command a service beside the relay is given runs strfry's scan, import
// and delete with no environment, as the services run it.
func TestTheFakesCommandLineRunsAsAProgram(t *testing.T) {
	relay := StartFake(t, Options{})
	note := signedProbe(t, 1, 1767225600, `a "quoted" $note, it's`)
	line := importLines(t, note)
	strfry := func(input string, args ...string) string {
		t.Helper()
		words := append(relay.Command(t), args...)
		run := exec.Command(words[0], words[1:]...)
		run.Env, run.Stdin = []string{}, strings.NewReader(input)
		out, err := run.Output()
		if err != nil {
			t.Fatalf("strfry %s: %v", args[0], err)
		}
		return string(out)
	}
	byAuthor := `{"authors":["` + note.PubKey + `"]}`
	strfry(string(line), "import")
	if got := strfry("", "scan", byAuthor); got != string(line) {
		t.Errorf("scan gave %q, want %q", got, line)
	}
	strfry("", "delete", "--filter="+byAuthor)
	if got := strfry("", "scan", byAuthor); got != "" {
		t.Errorf("scan after a delete gave %q, want nothing", got)
	}
}

// TestTheFakeServesItsInformationDocument: a request to the fake's URL that asks for no WebSocket gets an information
// document (NIP-11), as one to strfry's does, so a flow can check a relay as people reach it.
func TestTheFakeServesItsInformationDocument(t *testing.T) {
	relay := StartFake(t, Options{})
	answer, err := http.Get("http" + strings.TrimPrefix(relay.URL(), "ws"))
	if err != nil {
		t.Fatal(err)
	}
	defer answer.Body.Close()
	var document struct {
		NIPs []int `json:"supported_nips"`
	}
	if err := json.NewDecoder(answer.Body).Decode(&document); err != nil || answer.StatusCode != http.StatusOK ||
		answer.Header.Get("Content-Type") != "application/nostr+json" || !slices.Contains(document.NIPs, 11) {
		t.Errorf("answered %d, %q and %+v, %v; want a document that names NIP-11", answer.StatusCode,
			answer.Header.Get("Content-Type"), document, err)
	}
}

// TestTheFakeRefusesADeletionByID: the fake, which deletes by address alone, never answers that it took a deletion
// that names an event by its ID.
func TestTheFakeRefusesADeletionByID(t *testing.T) {
	relay := StartFake(t, Options{})
	named := signedProbe(t, 1, 1767225600, "a note")
	if answer := relay.Publish(t, signedProbe(t, deletion, 1767225601, "", []string{"e", named.ID})); answer.Accepted {
		t.Errorf("a deletion by ID: %+v, want it refused", answer)
	}
}

// TestTheFakeTakesOnlyItsAuthorsVersionsForADeletion: a deletion by address takes down no other author's event at the
// address it names.
func TestTheFakeTakesOnlyItsAuthorsVersionsForADeletion(t *testing.T) {
	relay := StartFake(t, Options{})
	listing := signedListing(t, nostrtest.NewSigner("market-seller"), "saw-1", "Hand saw", "A sharp saw.")
	address, _ := listing.Address()
	if answer := relay.Publish(t, listing); !answer.Accepted {
		t.Fatalf("the listing: %+v, want it accepted", answer)
	}
	another := signedBy(t, nostrtest.NewSigner("market-stranger"), deletion, "", []string{"a", address.String()})
	if answer := relay.Publish(t, another); !answer.Accepted {
		t.Fatalf("another author's deletion: %+v, want it accepted", answer)
	}
	if served := relay.Read(t, nostr.Filter{IDs: []string{listing.ID}}).Events; len(served) != 1 {
		t.Errorf("the relay serves %d listings after another author's deletion, want the one", len(served))
	}
}

// TestTheFakeStartsEmptyOnceItsDatabaseIsWiped: the relay keeps its events over a stop, and holds none once its
// database was wiped while it was stopped, as strfry does.
func TestTheFakeStartsEmptyOnceItsDatabaseIsWiped(t *testing.T) {
	relay := StartFake(t, Options{})
	note := signedProbe(t, 1, 1767225600, "a note")
	if answer := relay.Publish(t, note); !answer.Accepted {
		t.Fatalf("a note: %+v, want it accepted", answer)
	}
	relay.WhileStopped(t, func() {})
	if served := relay.Read(t, nostr.Filter{}).Events; len(served) != 1 {
		t.Errorf("the relay serves %d events once started again, want its note", len(served))
	}
	relay.WhileStopped(t, func() { wipe(t, relay.Database()) })
	if served := relay.Read(t, nostr.Filter{}).Events; len(served) != 0 {
		t.Errorf("the relay serves %d events once its database was wiped, want none", len(served))
	}
}

// wipe removes what the folder holds, and leaves the folder.
func wipe(t *testing.T, folder string) {
	t.Helper()
	entries, err := os.ReadDir(folder)
	if err != nil {
		t.Fatal(err)
	}
	if len(entries) == 0 {
		t.Fatalf("%s holds nothing to wipe", folder)
	}
	for _, entry := range entries {
		if err := os.RemoveAll(filepath.Join(folder, entry.Name())); err != nil {
			t.Fatal(err)
		}
	}
}

// signedProbe is an event of the kind given, dated at, signed by the probes' test key, with content that tells it from
// its likes, and the tags given.
func signedProbe(t *testing.T, kind nostr.Kind, at int64, content string, tags ...[]string) nostr.Event {
	t.Helper()
	event, err := nostrtest.NewSigner("harness-probe").Sign(context.Background(), nostr.Event{CreatedAt: at, Kind: kind,
		Tags: tags, Content: content})
	if err != nil {
		t.Fatal(err)
	}
	return event
}

// importLines are events as strfry import reads them: each as JSON, on a line of its own.
func importLines(t *testing.T, events ...nostr.Event) []byte {
	t.Helper()
	var lines []byte
	for _, event := range events {
		data, err := event.MarshalJSON()
		if err != nil {
			t.Fatal(err)
		}
		lines = append(append(lines, data...), '\n')
	}
	return lines
}
