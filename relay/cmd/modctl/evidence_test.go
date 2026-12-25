package main

import (
	"bytes"
	"crypto/ecdh"
	"encoding/hex"
	"errors"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/sealed"
	"github.com/noidme-git/NamusKit/relay/staff"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// registration is what the tests' sealed record holds: a key's registration data, as the worker keeps it for the law.
const registration = "a key's profile event, as it was"

// sealedRecord is data put in a sealed store as an Offline object, sealed to public, as the worker's store keeps it;
// and the piece of evidence the worker gives out for it.
func sealedRecord(t *testing.T, public *ecdh.PublicKey, data string) staff.Evidence {
	t.Helper()
	folder := testkit.TempDir(t, map[string]string{"evidence.pub": hex.EncodeToString(public.Bytes()) + "\n"})
	var secret config.Secret
	if err := secret.UnmarshalText([]byte("#secret:evidence")); err != nil {
		t.Fatal(err)
	}
	key, err := keyfile.Load(config.Scope{Secrets: map[string]string{
		"evidence": filepath.Join(folder, "evidence.pub")}}, secret)
	if err != nil {
		t.Fatal(err)
	}
	store, err := sealed.Open(sealed.Options{Dir: t.TempDir(), EvidenceKey: key, Now: now,
		Kinds: []sealed.Kind{{Name: "registration", Class: sealed.Offline, Retention: 180 * 24 * time.Hour}}})
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	ref, err := store.Put("registration", []byte(data))
	if err != nil {
		t.Fatal(err)
	}
	record, err := store.Record(ref, sealed.Actor(member), "case:"+number.String())
	if err != nil {
		t.Fatal(err)
	}
	return staff.Evidence{Ref: cases.SealedRef(record.Ref), Kind: record.Kind, At: record.At.Unix(),
		Sealed: record.Sealed}
}

// TestEvidenceOpensOnTheMembersMachine: evidence open opens a record the worker gives out sealed to the evidence key
// with the key's private half, which the configuration names on the member's machine, into a new file only its
// owner may read; and the worker is sent no byte of the key.
func TestEvidenceOpensOnTheMembersMachine(t *testing.T) {
	private := evidenceKey(t)
	record := sealedRecord(t, private.PublicKey(), registration)
	f := newFixture(t, &fakeDesk{evidence: record})
	out := filepath.Join(t.TempDir(), "registration")
	got := f.run(t, "evidence", "open", "-out", out, number.String(), string(record.Ref))
	want := number.String() + ": evidence " + string(record.Ref) + " opened with the evidence key into " + out
	if got.status != 0 || normalized(got.stdout) != normalized(want) {
		t.Fatalf("exited %d, saying %q and %q; want 0, saying %q", got.status, got.stdout, got.stderr, want)
	}
	opened, err := os.ReadFile(out)
	if err != nil || string(opened) != registration {
		t.Errorf("the file holds %q (%v), want the record opened", opened, err)
	}
	if info, err := os.Stat(out); err != nil || info.Mode().Perm() != 0o600 {
		t.Errorf("the file's mode is %v (%v), want 0600", info.Mode().Perm(), err)
	}
	sent := f.worker.sent()
	if strings.Contains(sent, hex.EncodeToString(private.Bytes())) || bytes.Contains([]byte(sent), private.Bytes()) {
		t.Error("the worker was sent the evidence key's private half")
	}
	if want := "evidence staff:7f3a " + number.String() + " ref=" + string(record.Ref); len(f.worker.desk.calls) != 1 ||
		f.worker.desk.calls[0] != want {
		t.Errorf("the desk was called %q, want %q", f.worker.desk.calls, want)
	}
}

// TestEvidenceThatDoesntOpenWritesNothing: a record sealed to another key, a sealed record with no evidence key in the
// configuration, an evidence key others may read, and a file that's there already each fail the command, and it
// writes no file: where there was none, it leaves none, not even an empty one, though it makes the file before it
// asks the worker; and a file that was there stays as it was. The last two fail before any session opens, so the
// worker records no read.
func TestEvidenceThatDoesntOpenWritesNothing(t *testing.T) {
	raw := make([]byte, 32)
	if _, err := io.ReadFull(testkit.Random("another key"), raw); err != nil {
		t.Fatal(err)
	}
	another, err := ecdh.X25519().NewPrivateKey(raw)
	if err != nil {
		t.Fatal(err)
	}
	record := sealedRecord(t, evidenceKey(t).PublicKey(), registration)
	noEvidenceKey := `{"v":1,"ssh":["/usr/bin/ssh","-T","staff@mod.example.org"],"key":"member.key"}`
	tests := []struct {
		name     string
		evidence staff.Evidence
		document string
		change   func(t *testing.T, folder, out string)
		error    string
		session  bool
	}{
		{"a record sealed to another key", sealedRecord(t, another.PublicKey(), registration), testConfig, nil,
			string(sealed.ErrAuthentication), true},
		{"a sealed record with no evidence key", record, noEvidenceKey, nil, string(noEvidenceKeyNamed), true},
		{"an evidence key others may read", record, testConfig, func(t *testing.T, folder, _ string) {
			if err := os.Chmod(filepath.Join(folder, "evidence.key"), 0o644); err != nil {
				t.Fatal(err)
			}
		}, string(keyfile.ErrMode), false},
		{"a file that's there already", staff.Evidence{Ref: "ref-2", Material: []byte("an event, as it was")},
			testConfig, func(t *testing.T, _, out string) {
				if err := os.WriteFile(out, []byte("kept"), 0o600); err != nil {
					t.Fatal(err)
				}
			}, "file exists", false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t, &fakeDesk{evidence: test.evidence})
			f.config = configured(t, test.document)
			out := filepath.Join(t.TempDir(), "evidence")
			if test.change != nil {
				test.change(t, filepath.Dir(f.config), out)
			}
			before, err := os.ReadFile(out)
			existed := err == nil
			if !existed && !errors.Is(err, fs.ErrNotExist) {
				t.Fatal(err)
			}
			got := f.run(t, "evidence", "open", "-out", out, number.String(), string(test.evidence.Ref))
			if got.status != 1 || !strings.Contains(got.stderr, test.error) || got.stdout != "" {
				t.Errorf("exited %d, saying %q and %q; want 1, saying %q alone", got.status, got.stdout, got.stderr,
					test.error)
			}
			after, err := os.ReadFile(out)
			switch {
			case existed && (err != nil || !bytes.Equal(after, before)):
				t.Errorf("the file holds %q (%v), want %q, as it was", after, err, before)
			case !existed && !errors.Is(err, fs.ErrNotExist):
				t.Errorf("left a file holding %q (%v), want none", after, err)
			}
			if opened := len(f.worker.dialed) == 1; opened != test.session {
				t.Errorf("opened %d sessions; want a session %t", len(f.worker.dialed), test.session)
			}
		})
	}
}
