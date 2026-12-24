package main

import (
	"context"
	"net/http"
	"os"
	"path/filepath"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/control"
)

// controlClient serves sp's control socket until the test ends, and returns a client of it. The socket's folder is
// a short one of its own, as a socket's path fits in about a hundred bytes.
func controlClient(t *testing.T, sp *space) *control.Client {
	t.Helper()
	dir, err := os.MkdirTemp("", "blob")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.RemoveAll(dir) })
	path := filepath.Join(dir, "control.sock")
	server, err := listenControl(path, sp.site)
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	served := make(chan error, 1)
	go func() { served <- server.Serve(ctx) }()
	t.Cleanup(func() {
		cancel()
		if err := <-served; err != nil {
			t.Errorf("Serve: %v", err)
		}
	})
	return control.NewClient(path)
}

// TestControlTakesBlobsOutOfService: the relay's moderation reaches a namespace on its control socket. A takedown
// deletes a blob at once, whoever owns it, and purges its copies; a quarantine serves it to no one and keeps its
// bytes for a moderator. Either asked again, or of a blob the namespace doesn't hold, is done, as the executor
// that asks them runs each step until it's done.
func TestControlTakesBlobsOutOfService(t *testing.T) {
	f := newFixture(t, publicImages())
	sp := f.only()
	takenDown := sp.hold(t, photo(t, 30), "image/jpeg", alice.PublicKey(), nil)
	quarantined := sp.hold(t, photo(t, 31), "image/jpeg", bob.PublicKey(), nil)
	never := hashOf([]byte("a blob the namespace never held"))
	client := controlClient(t, sp)
	ctx := context.Background()

	if err := client.DeleteBlob(ctx, takenDown); err != nil {
		t.Fatalf("DeleteBlob: %v", err)
	}
	if sp.holds(takenDown) || sp.index.Record(takenDown).Blob.Hash != "" {
		t.Error("a blob taken down keeps its bytes or its record")
	}
	purged := sp.purger.Purged()
	if len(purged) != 1 || !slices.Contains(purged[0], "https://"+host+"/"+takenDown+".jpg") {
		t.Errorf("purged %v, want the blob's URLs", purged)
	}

	if err := client.Quarantine(ctx, quarantined); err != nil {
		t.Fatalf("Quarantine: %v", err)
	}
	if answer := f.do(request(http.MethodGet, "/"+quarantined+".jpg", nil)); answer.StatusCode != http.StatusNotFound {
		t.Errorf("a quarantined blob answered %d, want 404", answer.StatusCode)
	}
	if !sp.holds(quarantined) || !sp.index.Record(quarantined).Quarantined {
		t.Error("a quarantined blob lost its bytes, or isn't quarantined")
	}

	for _, again := range []struct {
		name string
		ask  func() error
	}{
		{"a takedown again", func() error { return client.DeleteBlob(ctx, takenDown) }},
		{"a quarantine again", func() error { return client.Quarantine(ctx, quarantined) }},
		{"a takedown of a blob never held", func() error { return client.DeleteBlob(ctx, never) }},
		{"a quarantine of a blob never held", func() error { return client.Quarantine(ctx, never) }},
	} {
		if err := again.ask(); err != nil {
			t.Errorf("%s: %v, want done", again.name, err)
		}
	}
	if err := client.DeleteBlob(ctx, "not-a-hash"); err == nil {
		t.Error("a takedown of a hash that isn't one is done, want it refused")
	}
	health, err := client.Health(ctx)
	if err != nil || !health.Ready {
		t.Errorf("Health = %+v, %v, want ready", health, err)
	}
}
