package executor_test

import (
	"context"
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
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// start is when the tests' clocks start.
var start = time.Date(2026, 12, 1, 9, 0, 0, 0, time.UTC)

// Values the tests' plans name: IDs, keys and hashes as 64 lowercase hex digits, made up for the tests.
var (
	eventX  = strings.Repeat("e", 64)
	eventY  = strings.Repeat("f", 64)
	authorA = strings.Repeat("a", 64)
	blobB   = strings.Repeat("b", 64)
)

// reason is the reason id the tests' decisions give.
const reason = "spam.repeat"

// namespace is the label namespace the tests' plans name, a made-up one.
const namespace = "example.labels"

// report is a report about eventX, with id as its raw ID.
func report(id string) cases.Case {
	return cases.Case{ID: id, Kind: cases.Report, Subject: cases.Subject{Type: cases.SubjectEvent, Value: eventX},
		Reason: reason, Reporter: "sealed:reporter-1"}
}

// ticketOf is the ticket number of the case whose ID is id, as a plan names it.
func ticketOf(id string) string {
	return cases.TicketNumberOf(id).String()
}

// auditKey is an Ed25519 key made in the test from seed, in a key file as an operator keeps the case journal's audit
// key: PKCS #8 in PEM, readable by its owner alone. It's never a real key.
func auditKey(t *testing.T, seed string) keyfile.Key {
	t.Helper()
	sum := sha256.Sum256([]byte(seed))
	der, err := x509.MarshalPKCS8PrivateKey(ed25519.NewKeyFromSeed(sum[:]))
	if err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(t.TempDir(), "audit.pem")
	if err := os.WriteFile(path, pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der}), 0o600); err != nil {
		t.Fatal(err)
	}
	key, err := keyfile.LoadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	return key
}

// caseStore opens a case journal in a folder of the test's, on clock, and closes it when the test ends.
func caseStore(t *testing.T, clock *testkit.ManualClock) *casejournal.Store {
	t.Helper()
	store, err := casejournal.Open(casejournal.Options{Dir: t.TempDir(), Name: "cases", Now: clock.Now,
		AuditKey: auditKey(t, "audit"), Random: testkit.Random("cases")})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = store.Close() })
	return store
}

// acknowledged opens c in store and acknowledges it, as intake does, so a plan may move it on.
func acknowledged(t *testing.T, store *casejournal.Store, c cases.Case) cases.TicketNumber {
	t.Helper()
	file, err := store.OpenCase(c, "system:intake")
	if err != nil {
		t.Fatalf("OpenCase: %v", err)
	}
	if _, err := store.Apply(file.Number, casejournal.Move(cases.Acknowledged), "system:intake"); err != nil {
		t.Fatalf("Apply: %v", err)
	}
	return file.Number
}

// appealed moves the decided case numbered n back to reviewing, as an appeal does, so a plan may decide it again.
func appealed(t *testing.T, store *casejournal.Store, n cases.TicketNumber) {
	t.Helper()
	if _, err := store.Apply(n, casejournal.Move(cases.Reviewing), "staff:moderator-1"); err != nil {
		t.Fatalf("Apply: %v", err)
	}
}

// states are the states a case's trail has passed through, in order.
func states(t *testing.T, store *casejournal.Store, n cases.TicketNumber) []cases.State {
	t.Helper()
	file, found := store.Get(n)
	if !found {
		t.Fatalf("no case numbered %s", n)
	}
	var passed []cases.State
	for _, step := range file.Case.Trail {
		passed = append(passed, step.State)
	}
	return passed
}

// runner is a fake executor.Runner. It records each step it runs, with when it was given the step first started, and
// answers as Answer says.
type runner struct {
	// Answer gives Run's answer for a step, and how many times it was run before, from 0; nil succeeds every time.
	Answer func(step plans.Step, before int) error

	lock    sync.Mutex
	ran     []plans.Step // every step Run was given, in order, failed ones too
	started []time.Time  // when Run was told each of those first started
}

// Run records step and started, then returns ctx's error when ctx has ended, or else Answer's.
func (r *runner) Run(ctx context.Context, plan plans.Plan, step plans.Step, started time.Time) error {
	r.lock.Lock()
	before := 0
	for _, ran := range r.ran {
		if ran.Kind == step.Kind {
			before++
		}
	}
	r.ran = append(r.ran, step)
	r.started = append(r.started, started)
	r.lock.Unlock()
	if err := ctx.Err(); err != nil {
		return err
	}
	if r.Answer == nil {
		return nil
	}
	return r.Answer(step, before)
}

// steps are the steps Run was given, in order.
func (r *runner) steps() []plans.Step {
	r.lock.Lock()
	defer r.lock.Unlock()
	return slices.Clone(r.ran)
}

// startedAt is when Run was told the step it was given at index, from 0, first started.
func (r *runner) startedAt(index int) time.Time {
	r.lock.Lock()
	defer r.lock.Unlock()
	return r.started[index]
}

// kinds are the kinds of the steps Run was given, in order.
func (r *runner) kinds() []plans.Kind {
	r.lock.Lock()
	defer r.lock.Unlock()
	var kinds []plans.Kind
	for _, step := range r.ran {
		kinds = append(kinds, step.Kind)
	}
	return kinds
}

// otherKinds are the kinds of step the executor runs through the Runners its wiring gives.
var otherKinds = []plans.Kind{plans.KindSeal, plans.KindForget, plans.KindLabel, plans.KindUnlabel,
	plans.KindNotifyAuthor, plans.KindNotifyReporter}

// runners gives r for every kind the executor runs through a Runner.
func runners(r executor.Runner) map[plans.Kind]executor.Runner {
	given := map[plans.Kind]executor.Runner{}
	for _, kind := range otherKinds {
		given[kind] = r
	}
	return given
}

// crashingFiles are the system's files, as a crash leaves them: after the write numbered at, counted from 1 across
// every file it opens, the header's included, it calls crash, as the process stops there. When fail is set, that
// write itself fails, as the process stopped before its line reached the disk.
type crashingFiles struct {
	journal.Files
	at    int
	fail  bool
	crash func()

	lock   sync.Mutex
	writes int
}

func (f *crashingFiles) OpenFile(path string, flag int, mode fs.FileMode) (journal.File, error) {
	file, err := f.Files.OpenFile(path, flag, mode)
	if err != nil {
		return nil, err
	}
	return &crashingFile{File: file, files: f}, nil
}

// crashingFile is a file of crashingFiles.
type crashingFile struct {
	journal.File
	files *crashingFiles
}

// errCrashed is a write a crash stopped.
var errCrashed = errors.New("the process stopped")

func (c *crashingFile) Write(p []byte) (int, error) {
	c.files.lock.Lock()
	c.files.writes++
	crashes := c.files.writes == c.files.at
	c.files.lock.Unlock()
	if crashes && c.files.fail {
		c.files.crash()
		return 0, errCrashed
	}
	n, err := c.File.Write(p)
	if crashes {
		c.files.crash()
	}
	return n, err
}

// open opens an executor in dir with o's other options, its clock at clock and its journal named "runs", and closes
// it when the test ends.
func open(t *testing.T, dir string, clock *testkit.ManualClock, o executor.Options) *executor.Executor {
	t.Helper()
	o.Dir, o.Name, o.Now, o.Random = dir, "runs", clock.Now, testkit.Random("runs")
	if o.After == nil {
		o.After = clock.After
	}
	e, err := executor.Open(o)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	t.Cleanup(func() { _ = e.Close() })
	return e
}

// equalKinds reports whether two lists of kinds are the same, in order.
func equalKinds(a, b []plans.Kind) bool {
	return slices.Equal(a, b)
}
