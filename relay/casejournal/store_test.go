package casejournal_test

import (
	"crypto/ed25519"
	"crypto/sha256"
	"crypto/x509"
	"encoding/pem"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// start is when the tests' clocks start.
var start = time.Date(2026, 12, 1, 9, 0, 0, 0, time.UTC)

// Values the tests' cases name: keys and hashes as 64 lowercase hex digits.
var (
	keyA  = strings.Repeat("a", 64)
	keyB  = strings.Repeat("b", 64)
	blobC = strings.Repeat("c", 64)
	idD   = strings.Repeat("d", 64)
)

// report is a report with id as its raw ID, about the key keyA, whose reporter and evidence are in the sealed store.
func report(id string) cases.Case {
	return cases.Case{
		ID:       id,
		Kind:     cases.Report,
		Subject:  cases.Subject{Type: cases.SubjectKey, Value: keyA},
		Reason:   "spam.repeat",
		Reporter: "sealed:reporter-1",
		Evidence: []cases.SealedRef{"sealed:evidence-1", "sealed:evidence-2"},
	}
}

// signingKey is the Ed25519 key the seed names, made in the test: never a real audit key.
func signingKey(seed string) ed25519.PrivateKey {
	sum := sha256.Sum256([]byte(seed))
	return ed25519.NewKeyFromSeed(sum[:])
}

// keyFileHolding writes contents to a key file only its owner may read, and loads it as an instance's secret.
func keyFileHolding(t testing.TB, contents []byte) keyfile.Key {
	t.Helper()
	path := filepath.Join(t.TempDir(), "audit.pem")
	if err := os.WriteFile(path, contents, 0o600); err != nil {
		t.Fatal(err)
	}
	var secret config.Secret
	if err := secret.UnmarshalText([]byte("#secret:audit")); err != nil {
		t.Fatal(err)
	}
	key, err := keyfile.Load(config.Scope{Secrets: map[string]string{"audit": path}}, secret)
	if err != nil {
		t.Fatal(err)
	}
	return key
}

// auditKey is the key the seed names, in a key file as an operator keeps the audit key: PKCS #8 in PEM.
func auditKey(t testing.TB, seed string) keyfile.Key {
	t.Helper()
	der, err := x509.MarshalPKCS8PrivateKey(signingKey(seed))
	if err != nil {
		t.Fatal(err)
	}
	return keyFileHolding(t, pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der}))
}

// harness is a store's folder, clock and audit key in a test.
type harness struct {
	t     testing.TB
	dir   string
	clock *testkit.ManualClock
	key   keyfile.Key
	files journal.Files
}

// newHarness makes a folder for a store, a clock at start, and an audit key.
func newHarness(t testing.TB) *harness {
	t.Helper()
	return &harness{t: t, dir: t.TempDir(), clock: testkit.NewManualClock(start), key: auditKey(t, "audit")}
}

// options are the store's options in the harness's folder, on its clock, with its audit key.
func (h *harness) options() casejournal.Options {
	return casejournal.Options{Dir: h.dir, Name: "cases", Now: h.clock.Now, AuditKey: h.key, Files: h.files,
		Random: testkit.Random("casejournal")}
}

// quickFiles are the system's files, whose syncs return at once: for a test that writes thousands of lines, which
// a crash never stops.
type quickFiles struct {
	journal.Files
}

func (f quickFiles) OpenFile(path string, flag int, mode fs.FileMode) (journal.File, error) {
	file, err := f.Files.OpenFile(path, flag, mode)
	if err != nil {
		return nil, err
	}
	return quickFile{file}, nil
}

// quickFile is a file of quickFiles.
type quickFile struct {
	journal.File
}

func (quickFile) Sync() error { return nil }

// open opens the store, failing the test when it can't.
func (h *harness) open() *casejournal.Store {
	h.t.Helper()
	store, err := casejournal.Open(h.options())
	if err != nil {
		h.t.Fatalf("Open: %v", err)
	}
	return store
}

// path is the journal's file.
func (h *harness) path() string {
	return filepath.Join(h.dir, "cases")
}

// lines are the journal's lines, its header first, each without its newline.
func (h *harness) lines() []string {
	h.t.Helper()
	data, err := os.ReadFile(h.path())
	if err != nil {
		h.t.Fatal(err)
	}
	return strings.Split(strings.TrimSuffix(string(data), "\n"), "\n")
}

// write puts lines in the journal's place, each with its newline. Every journal a test writes so is one of
// FuzzOpen's seeds.
func (h *harness) write(lines []string) {
	h.t.Helper()
	data := []byte(strings.Join(lines, "\n") + "\n")
	testkit.CheckSeeds(h.t, "FuzzOpen", data)
	if err := os.WriteFile(h.path(), data, 0o600); err != nil {
		h.t.Fatal(err)
	}
}

// openCase opens c in store, failing the test when it can't.
func openCase(t testing.TB, store *casejournal.Store, c cases.Case, by casejournal.Actor) casejournal.CaseFile {
	t.Helper()
	file, err := store.OpenCase(c, by)
	if err != nil {
		t.Fatalf("OpenCase: %v", err)
	}
	return file
}

// apply applies op to the case numbered n in store, failing the test when it can't.
func apply(t testing.TB, store *casejournal.Store, n cases.TicketNumber, op casejournal.Op,
	by casejournal.Actor) casejournal.CaseFile {
	t.Helper()
	file, err := store.Apply(n, op, by)
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	return file
}

// closeStore closes store, failing the test when it can't.
func closeStore(t testing.TB, store *casejournal.Store) {
	t.Helper()
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
}

func TestARefusedChangeWritesNothing(t *testing.T) {
	tests := []struct {
		name   string
		change func(store *casejournal.Store, n cases.TicketNumber) error
		want   error
	}{
		{"a case whose number is taken", func(store *casejournal.Store, _ cases.TicketNumber) error {
			_, err := store.OpenCase(report("report-1"), "system:intake")
			return err
		}, casejournal.ErrDuplicate},
		{"a number no case has", func(store *casejournal.Store, _ cases.TicketNumber) error {
			_, err := store.Apply(cases.TicketNumberOf("report-2"), casejournal.Move(cases.Acknowledged), "staff:a")
			return err
		}, casejournal.ErrNoCase},
		{"no op", func(store *casejournal.Store, n cases.TicketNumber) error {
			_, err := store.Apply(n, casejournal.Op{}, "staff:a")
			return err
		}, casejournal.ErrNoOp},
		{"a move the states don't allow", func(store *casejournal.Store, n cases.TicketNumber) error {
			_, err := store.Apply(n, casejournal.Move(cases.Closed), "staff:a")
			return err
		}, cases.NotAMove},
		{"no actor", func(store *casejournal.Store, n cases.TicketNumber) error {
			_, err := store.Apply(n, casejournal.Move(cases.Acknowledged), "")
			return err
		}, casejournal.ErrActor},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			store := h.open()
			defer store.Close()
			file := openCase(t, store, report("report-1"), "system:intake")
			if err := test.change(store, file.Number); !errors.Is(err, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
			if report, err := store.Verify(); err != nil || report.Lines != 1 {
				t.Errorf("after a refused change the journal has %d lines (%v), want the one that opened the case",
					report.Lines, err)
			}
			if got, _ := store.Get(file.Number); got.Case.State() != cases.Received {
				t.Errorf("a refused change left the case %s, want it received", got.Case.State())
			}
		})
	}
}

func TestNoLineIsWrittenOnAClockBefore1970(t *testing.T) {
	tests := []struct {
		name   string
		signed bool // the case's line is signed before the clock goes back
		call   func(store *casejournal.Store, n cases.TicketNumber) error
	}{
		// An op whose case checks no time, as a move's does, so only the store refuses it.
		{"Apply's Trace", false, func(store *casejournal.Store, n cases.TicketNumber) error {
			_, err := store.Apply(n, casejournal.Trace(casejournal.Traces{Owners: []string{keyB}}), "staff:alice")
			return err
		}},
		{"Checkpoint", false, func(store *casejournal.Store, _ cases.TicketNumber) error { return store.Checkpoint() }},
		{"Close", false, func(store *casejournal.Store, _ cases.TicketNumber) error { return store.Close() }},
		{"Compact, with a line to sign first", false, func(store *casejournal.Store, _ cases.TicketNumber) error {
			return store.Compact()
		}},
		{"Compact, of a journal signed already", true, func(store *casejournal.Store, _ cases.TicketNumber) error {
			return store.Compact()
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			now := start
			o := h.options()
			o.Now = func() time.Time { return now }
			store, err := casejournal.Open(o)
			if err != nil {
				t.Fatalf("Open: %v", err)
			}
			n := openCase(t, store, report("report-1"), "system:intake").Number
			if test.signed {
				checkpoint(t, store)
			}
			before := h.lines()
			now = time.Time{}
			if err := test.call(store, n); !errors.Is(err, cases.BadTime) {
				t.Errorf("on a clock before 1970 it gave %v, want %v", err, cases.BadTime)
			}
			if after := h.lines(); !slices.Equal(after, before) {
				t.Errorf("on a clock before 1970 it changed the journal: %d lines, before %d", len(after),
					len(before))
			}
			now = start.Add(time.Minute)
			store.Close() // Close's row has closed it already
			store, err = casejournal.Open(o)
			if err != nil {
				t.Fatalf("after it, Open: %v", err)
			}
			defer store.Close()
			if _, found := store.Get(n); !found {
				t.Errorf("after it, the store has no case %s", n)
			}
		})
	}
}

func TestEveryCallAfterCloseIsRefused(t *testing.T) {
	tests := []struct {
		name  string
		blank bool // the journal has no lines
		call  func(store *casejournal.Store, n cases.TicketNumber) error
	}{
		{"OpenCase", false, func(store *casejournal.Store, _ cases.TicketNumber) error {
			_, err := store.OpenCase(report("report-2"), "system:intake")
			return err
		}},
		{"Apply", false, func(store *casejournal.Store, n cases.TicketNumber) error {
			_, err := store.Apply(n, casejournal.Move(cases.Acknowledged), "staff:alice")
			return err
		}},
		{"Checkpoint, with nothing to sign", false, func(store *casejournal.Store, _ cases.TicketNumber) error {
			return store.Checkpoint()
		}},
		{"Compact", false, func(store *casejournal.Store, _ cases.TicketNumber) error { return store.Compact() }},
		{"Compact, of a journal with no lines", true, func(store *casejournal.Store, _ cases.TicketNumber) error {
			return store.Compact()
		}},
		{"Verify", false, func(store *casejournal.Store, _ cases.TicketNumber) error {
			_, err := store.Verify()
			return err
		}},
		{"Close", false, func(store *casejournal.Store, _ cases.TicketNumber) error { return store.Close() }},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			store := h.open()
			n := cases.TicketNumberOf("report-1")
			if !test.blank {
				openCase(t, store, report("report-1"), "system:intake")
			}
			closeStore(t, store)
			before := h.lines()
			if err := test.call(store, n); !errors.Is(err, journal.ErrClosed) {
				t.Errorf("after Close it gave %v, want %v", err, journal.ErrClosed)
			}
			if after := h.lines(); len(after) != len(before) {
				t.Errorf("after Close it wrote %d lines, want none", len(after)-len(before))
			}
			if _, found := store.Get(n); found == test.blank {
				t.Errorf("after Close, Get finds the case: %v, want %v, as it stood", found, !test.blank)
			}
		})
	}
}
