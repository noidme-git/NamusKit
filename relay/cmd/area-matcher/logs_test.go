package main

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/watch"
	"github.com/noidme-git/NamusKit/relay/watchstore"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// quietRelay is a relay's socket for the tests: it ends every read's stored events at once, with EOSE, and holds the
// read open with no event, as a relay where nothing is published. It gives the socket's URL.
func quietRelay(t *testing.T) string {
	t.Helper()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		conn, err := ws.Accept(w, r, ws.Options{MaxMessage: 1 << 16})
		if err != nil {
			return
		}
		defer conn.Close(ws.NormalClosure, "", time.Now().Add(time.Second))
		for {
			kind, data, err := conn.Read()
			if err != nil {
				return
			}
			var message []json.RawMessage
			if kind != ws.Text || json.Unmarshal(data, &message) != nil || len(message) < 2 ||
				string(message[0]) != `"REQ"` {
				continue
			}
			if conn.Write(ws.Text, []byte(`["EOSE",`+string(message[1])+`]`)) != nil {
				return
			}
		}
	}))
	t.Cleanup(server.Close)
	return "ws" + strings.TrimPrefix(server.URL, "http") + "/"
}

// lockedBuffer is a buffer several goroutines may write and read at once, as the matcher's log and the test do.
type lockedBuffer struct {
	lock sync.Mutex
	text bytes.Buffer
}

func (b *lockedBuffer) Write(p []byte) (int, error) {
	b.lock.Lock()
	defer b.lock.Unlock()
	return b.text.Write(p)
}

func (b *lockedBuffer) String() string {
	b.lock.Lock()
	defer b.lock.Unlock()
	return b.text.String()
}

// eventsFile writes events, one event's JSON a line, to a file the fake scan reads, and gives its path.
func eventsFile(t *testing.T, events ...nostr.Event) string {
	t.Helper()
	var lines bytes.Buffer
	for _, event := range events {
		line, err := json.Marshal(event)
		if err != nil {
			t.Fatal(err)
		}
		lines.Write(append(line, '\n'))
	}
	path := filepath.Join(t.TempDir(), "events.jsonl")
	if err := os.WriteFile(path, lines.Bytes(), 0o600); err != nil {
		t.Fatal(err)
	}
	return path
}

// TestTheMatchersLogHoldsNoWatchOrListing: everything the matcher logs as it runs, every part of it, holds nothing of
// a watch, its cells, topics, owner, ID, alert ID or pass, nothing of a listing, a deletion or their seller, and
// nothing of the push relay but that it answered: run with a watch, the relay's listings that match it, a deletion,
// an eviction through its control socket, and a push relay that refuses the alert, so the push client logs it. It
// looks for what a person's device or a seller sent as testkit.Never does, in every form a log line might give it.
func TestTheMatchersLogHoldsNoWatchOrListing(t *testing.T) {
	binary, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	pushRelay := newFakePushRelay(t, reply{status: http.StatusBadRequest})
	scope := profileFolder(t, editedProfile(t, `"https://push.example.org/push/v1"`,
		`"`+pushRelay.server.URL+`/push/v1"`), nil)

	state := t.TempDir()
	store, err := watchstore.Open(watchstore.Options{Dir: state, Name: watchesJournal,
		Limits: watchstore.DefaultLimits(), Now: time.Now})
	if err != nil {
		t.Fatal(err)
	}
	key := watch.Key{Owner: alice().PublicKey(), ID: "the lamps I saved"}
	pass := []byte("a pass sealed for the push relay, unread")
	saved := watch.Watch{Cells: []string{"tdr1v"}, Topics: []string{"lamps"}, Kinds: []nostr.Kind{30402},
		QuietPeriod: 15 * time.Minute, Pass: pass, Expires: time.Now().Add(24 * time.Hour)}
	if err := store.Put(key, saved); err != nil {
		t.Fatal(err)
	}
	if err := store.Close(); err != nil {
		t.Fatal(err)
	}

	// Published after the matcher starts, so they're new to the watch: the deletion removes the first, so the second
	// alerts, and the eviction then names the second.
	later := time.Now().Add(time.Hour).Unix()
	hall := listingAt(t, bob(), "lamp-in-the-hall", later, "tdr1v", "lamps")
	door := listingAt(t, bob(), "lamp-by-the-door", later+1, "tdr1v", "lamps")
	hallAddress := nostr.Address{Kind: 30402, PubKey: bob().PublicKey(), Identifier: "lamp-in-the-hall"}
	deletion, err := bob().Sign(context.Background(), nostr.Event{CreatedAt: later + 2, Kind: 5,
		Tags: [][]string{{"a", hallAddress.String()}}})
	if err != nil {
		t.Fatal(err)
	}
	listings := eventsFile(t, hall, door, deletion)

	socketFolder, err := os.MkdirTemp("", "control")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.RemoveAll(socketFolder) })
	socket := filepath.Join(socketFolder, "matcher.sock")
	files := testkit.TempDir(t, map[string]string{
		"instance.json": instanceFor(t, scope.Secrets),
		"matcher.json": `{"v": 1, "listen": "[::1]:0", "origin": "https://relay.example.org",
			"profile": "` + scope.Profile + `", "state": "` + filepath.ToSlash(state) + `",
			"control": "` + filepath.ToSlash(socket) + `",
			"relay": {"url": "` + quietRelay(t) + `", "maxMessage": 65536,
				"scan": ["` + filepath.ToSlash(binary) + `", "` + fakeScanFlag + filepath.ToSlash(listings) + `"]}}`,
	})

	var logged lockedBuffer
	ctx, stop := context.WithCancel(context.Background())
	defer stop()
	exited := make(chan int, 1)
	go func() {
		exited <- run(ctx, []string{"-config", filepath.Join(files, "matcher.json"), "-instance",
			filepath.Join(files, "instance.json")}, &logged)
	}()
	select {
	case fields := <-pushRelay.requests:
		values, _ := fields["values"].(map[string]any)
		if values["watch"] != watch.AlertID(key.ID) || values["count"] != float64(1) {
			t.Errorf("the push relay was sent %v, want the alert of the second listing", fields)
		}
	case code := <-exited:
		t.Fatalf("the matcher exited %d before it alerted; it logged:\n%s", code, logged.String())
	case <-time.After(30 * time.Second):
		t.Fatalf("no alert came; the matcher logged:\n%s", logged.String())
	}
	if err := control.NewClient(socket).Evict(ctx, contract.Eviction{Addresses: []string{
		nostr.Address{Kind: 30402, PubKey: bob().PublicKey(), Identifier: "lamp-by-the-door"}.String()}}); err != nil {
		t.Errorf("the eviction is refused: %v", err)
	}
	stop()
	if code := <-exited; code != 0 {
		t.Errorf("the matcher exited %d, want 0", code)
	}

	text := logged.String()
	for _, said := range []string{"area-matcher: serving", "pushclient: refused", "area-matcher: stopped"} {
		if !strings.Contains(text, said) {
			t.Errorf("the log doesn't say %q, so it didn't take every part's lines:\n%s", said, text)
		}
	}
	never := &testkit.Never{}
	never.Cell("the watch's cell", saved.Cells[0])
	never.Text("the watch's topic", saved.Topics[0])
	never.Key("the watch's owner", key.Owner)
	never.Text("the watch's ID", key.ID)
	never.Text("the watch's alert ID", watch.AlertID(key.ID))
	never.Key("the pass, in hex", hex.EncodeToString(pass))
	for name, e := range map[string]nostr.Event{"the hall's listing": hall, "the door's listing": door,
		"the deletion": deletion} {
		never.Event(name, e.ID, e.Sig, e.PubKey, e.Tags, e.Content)
	}
	never.Check(t, text)
	// The operator's and the push relay's own values, and the pass as it travels, each looked for whole.
	labels, server := testLabels(), testServerKey()
	for name, secret := range map[string]string{
		"the pass":                string(pass),
		"the pass in base64":      base64.StdEncoding.EncodeToString(pass),
		"the pass in base64url":   base64.RawURLEncoding.EncodeToString(pass),
		"the push relay's place":  strings.TrimPrefix(pushRelay.server.URL, "http://"),
		"the push relay's label":  string(labels.Request),
		"the push relay's answer": string(labels.Answer),
		"the push relay's key":    hex.EncodeToString(server.Key[:]),
	} {
		if strings.Contains(text, secret) {
			t.Errorf("the log holds %s:\n%s", name, text)
		}
	}
}
