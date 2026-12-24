package sealed_test

import (
	"bytes"
	"crypto/ecdh"
	"crypto/rand"
	"errors"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/sealed"
)

// evidenceKey is a new evidence key: its private half, as the operator's key file holds it, and its public half,
// which the store seals to.
func evidenceKey(t *testing.T) (keyfile.Key, []byte) {
	t.Helper()
	private, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	return keyHolding(t, private.Bytes()), private.PublicKey().Bytes()
}

// withRecords are o, keeping registrations too, offline, for 180 days, sealed to public.
func withRecords(o sealed.Options, public []byte) sealed.Options {
	o.Kinds = append(o.Kinds, sealed.Kind{Name: registration, Class: sealed.Offline, Retention: 180 * day})
	o.EvidenceKey = public
	return o
}

// forOrder is the reason the tests take records out by.
const forOrder = "order:2026-114"

func TestOnlyTheEvidenceKeysPrivateHalfOpensARecord(t *testing.T) {
	f := newFixture(t)
	private, public := evidenceKey(t)
	store := open(t, withRecords(f.options(), public))
	data := []byte("a key's profile event, as it was")
	ref := put(t, store, registration, data)
	if got, err := store.Get(ref, moderator, forCase); !errors.Is(err, sealed.ErrClass) || got != nil {
		t.Errorf("Get of a record = %q, %v; want no bytes, ErrClass: the server can't open it", got, err)
	}
	if folderHolds(t, f.dir, data) {
		t.Error("the store's folder holds the record's bytes as they were put")
	}
	record, err := store.Record(ref, moderator, forOrder)
	if err != nil {
		t.Fatalf("Record: %v", err)
	}
	if record.Ref != ref || record.Kind != registration || !record.At.Equal(start) {
		t.Errorf("Record = %v, %s, %v; want %v, %s, %v", record.Ref, record.Kind, record.At, ref, registration, start)
	}
	if got, err := sealed.OpenRecord(private, record); err != nil || !bytes.Equal(got, data) {
		t.Errorf("OpenRecord with the evidence key = %q, %v; want %q", got, err, data)
	}
	other, _ := evidenceKey(t)
	master := f.master
	changedKind, changedRef, changedAt := record, record, record
	changedKind.Kind = proof
	changedRef.Ref = put(t, store, registration, data)
	changedAt.At = record.At.Add(time.Second)
	tests := []struct {
		name   string
		key    keyfile.Key
		record sealed.Record
		want   error
	}{
		{"another evidence key", other, record, sealed.ErrAuthentication},
		{"the master key", master, record, sealed.ErrAuthentication},
		{"a record given another kind", private, changedKind, sealed.ErrAuthentication},
		{"a record given another reference", private, changedRef, sealed.ErrAuthentication},
		{"a record given another time", private, changedAt, sealed.ErrAuthentication},
		{"no key", keyfile.Key{}, record, sealed.ErrKey},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got, err := sealed.OpenRecord(test.key, test.record); !errors.Is(err, test.want) || got != nil {
				t.Errorf("OpenRecord = %q, %v; want no bytes, %v", got, err, test.want)
			}
		})
	}
}

func TestRecordGivesOutOnlyRecords(t *testing.T) {
	f := newFixture(t)
	_, public := evidenceKey(t)
	store := open(t, withRecords(f.options(), public))
	ref := put(t, store, proof, []byte("a photo's bytes"))
	if _, err := store.Record(ref, moderator, forOrder); !errors.Is(err, sealed.ErrClass) {
		t.Errorf("Record of an online object: %v; want ErrClass", err)
	}
}

func TestSweepDeletesARecordAtItsRetentionDate(t *testing.T) {
	f := newFixture(t)
	_, public := evidenceKey(t)
	store := open(t, withRecords(f.options(), public))
	ref := put(t, store, registration, []byte("a key's profile event, as it was"))
	f.clock.Advance(180*day - time.Second)
	if swept, err := store.Sweep(); err != nil || len(swept) != 0 {
		t.Fatalf("Sweep a second before the date = %v, %v; want none", swept, err)
	}
	f.clock.Advance(time.Second)
	if swept, err := store.Sweep(); err != nil || len(swept) != 1 || swept[0] != ref {
		t.Fatalf("Sweep at the date = %v, %v; want %v", swept, err, ref)
	}
	if _, err := store.Record(ref, moderator, forOrder); !errors.Is(err, sealed.ErrShredded) {
		t.Errorf("Record after the sweep: %v; want ErrShredded", err)
	}
}

func TestOpenRefusesARecordKindWithoutAnEvidenceKey(t *testing.T) {
	f := newFixture(t)
	for _, public := range [][]byte{nil, make([]byte, 31), bytes.Repeat([]byte{0xff}, 33)} {
		if _, err := sealed.Open(withRecords(f.options(), public)); !errors.Is(err, sealed.ErrKey) {
			t.Errorf("Open with an evidence key of %d bytes: %v; want ErrKey", len(public), err)
		}
	}
}
