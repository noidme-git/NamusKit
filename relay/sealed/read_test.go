package sealed_test

import (
	"errors"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/sealed"
)

func TestAReadNeedsAnActorAndAReason(t *testing.T) {
	f := newFixture(t)
	_, public := evidenceKey(t)
	store := open(t, withRecords(f.options(), public))
	object := put(t, store, proof, []byte("a photo's bytes"))
	record := put(t, store, registration, []byte("a key's profile event, as it was"))
	reads := []struct {
		name string
		read func(by sealed.Actor, reason string) error
	}{
		{"Get", func(by sealed.Actor, reason string) error {
			got, err := store.Get(object, by, reason)
			if got != nil {
				t.Errorf("Get gave %d bytes with %v", len(got), err)
			}
			return err
		}},
		{"Record", func(by sealed.Actor, reason string) error {
			got, err := store.Record(record, by, reason)
			if got.Sealed != nil {
				t.Errorf("Record gave %d bytes with %v", len(got.Sealed), err)
			}
			return err
		}},
		{"Hold", func(by sealed.Actor, reason string) error {
			return store.Hold(object, start.Add(90*day), by, reason)
		}},
	}
	refusals := []struct {
		name   string
		by     sealed.Actor
		reason string
		want   error
	}{
		{"no reason", moderator, "", sealed.ErrReason},
		{"a reason in words", moderator, "the reporter asked", sealed.ErrReason},
		{"a reason that's an address", moderator, "someone@example.com", sealed.ErrReason},
		{"a reason too long", moderator, "case:" + strings.Repeat("x", 124), sealed.ErrReason},
		{"no actor", "", forCase, sealed.ErrActor},
		{"an actor that's neither staff nor a module", "mod-7", forCase, sealed.ErrActor},
		{"an actor with no name", "staff:", forCase, sealed.ErrActor},
		{"an actor that's a person's name", "staff:Asha Rao", forCase, sealed.ErrActor},
	}
	for _, read := range reads {
		for _, refusal := range refusals {
			t.Run(read.name+", "+refusal.name, func(t *testing.T) {
				if err := read.read(refusal.by, refusal.reason); !errors.Is(err, refusal.want) {
					t.Errorf("%s: %v; want %v", read.name, err, refusal.want)
				}
			})
		}
	}
	for _, ref := range []sealed.Ref{object, record} {
		trail, err := store.Trail(ref)
		if err != nil || len(trail) != 1 || trail[0].Op != sealed.OpPut {
			t.Errorf("Trail after only refusals = %v, %v; want the put alone", trail, err)
		}
	}
	if err := store.Hold(object, start.Add(90*day), "system:auto-hold", "case:K7Q2M9XW3A"); err != nil {
		t.Errorf("Hold by a module: %v", err)
	}
}

func TestEveryReadIsOnTheObjectsTrail(t *testing.T) {
	f := newFixture(t)
	_, public := evidenceKey(t)
	store := open(t, withRecords(f.options(), public))
	ref := put(t, store, registration, []byte("a key's profile event, as it was"))
	other := put(t, store, registration, []byte("another key's"))
	f.clock.Advance(time.Hour)
	if _, err := store.Record(ref, moderator, forOrder); err != nil {
		t.Fatal(err)
	}
	if err := store.Hold(ref, start.Add(200*day), "staff:officer-2", forHold); err != nil {
		t.Fatal(err)
	}
	if _, err := store.Record(other, moderator, forOrder); err != nil {
		t.Fatal(err)
	}
	f.clock.Advance(day)
	if _, err := store.Record(ref, "staff:officer-2", forHold); err != nil {
		t.Fatal(err)
	}
	store.Close()
	store = open(t, withRecords(f.options(), public))
	f.clock.Advance(200 * day)
	if _, err := store.Sweep(); err != nil {
		t.Fatal(err)
	}
	trail, err := store.Trail(ref)
	if err != nil {
		t.Fatal(err)
	}
	hour := start.Add(time.Hour)
	want := []sealed.Entry{
		{Op: sealed.OpPut, Kind: registration, At: start, Until: start.Add(180 * day)},
		{Op: sealed.OpRead, At: hour, By: moderator, Reason: forOrder},
		{Op: sealed.OpHold, At: hour, Until: start.Add(200 * day), By: "staff:officer-2", Reason: forHold},
		{Op: sealed.OpRead, At: hour.Add(day), By: "staff:officer-2", Reason: forHold},
		{Op: sealed.OpShred, At: hour.Add(201 * day)},
	}
	if !slices.EqualFunc(trail, want, func(a, b sealed.Entry) bool {
		return a.Op == b.Op && a.Kind == b.Kind && a.At.Equal(b.At) && a.Until.Equal(b.Until) && a.By == b.By &&
			a.Reason == b.Reason
	}) {
		t.Errorf("Trail =\n%v\nwant\n%v", trail, want)
	}
	if _, err := store.Trail(sealed.Ref("00000000000000000000000000000000")); !errors.Is(err, sealed.ErrNotFound) {
		t.Errorf("Trail of no object: %v; want ErrNotFound", err)
	}
}

func TestAWrongMasterKeyGivesNoBytes(t *testing.T) {
	f := newFixture(t)
	store := open(t, f.options())
	first := put(t, store, proof, []byte("what was put first"))
	second := put(t, store, proof, []byte("what was put second"))
	store.Close()
	wrong := *f
	wrong.master, _ = keyFor(t)
	if store, err := sealed.Open(wrong.options()); !errors.Is(err, sealed.ErrMasterKey) || store != nil {
		t.Fatalf("Open with another master key = %v, %v; want no store, ErrMasterKey", store, err)
	}
	store = open(t, f.options())
	keys := filepath.Join(f.dir, "keys")
	secondKey, err := os.ReadFile(filepath.Join(keys, string(second)))
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(keys, string(first)), secondKey, 0o600); err != nil {
		t.Fatal(err)
	}
	if got, err := store.Get(first, moderator, forCase); !errors.Is(err, sealed.ErrAuthentication) || got != nil {
		t.Errorf("Get of an object whose data key is another's = %q, %v; want no bytes, ErrAuthentication", got, err)
	}
	if got, err := store.Get(second, moderator, forCase); err != nil || string(got) != "what was put second" {
		t.Errorf("Get of the other object = %q, %v", got, err)
	}
}

func TestAStoreWithoutAMasterKeyOpensNoOnlineObjectAndJournalsNoRead(t *testing.T) {
	f := newFixture(t)
	_, public := evidenceKey(t)
	store := open(t, withRecords(f.options(), public))
	ref := put(t, store, proof, []byte("a photo's bytes"))
	store.Close()
	recordsOnly := sealed.Options{
		Dir:         f.dir,
		Kinds:       []sealed.Kind{{Name: registration, Class: sealed.Offline, Retention: 180 * day}},
		EvidenceKey: public,
		Now:         f.clock.Now,
	}
	store = open(t, recordsOnly)
	if got, err := store.Get(ref, moderator, forCase); !errors.Is(err, sealed.ErrKey) || got != nil {
		t.Errorf("Get without a master key = %q, %v; want no bytes, ErrKey", got, err)
	}
	if trail, err := store.Trail(ref); err != nil || len(trail) != 1 {
		t.Errorf("Trail = %v, %v; want the put alone", trail, err)
	}
}
