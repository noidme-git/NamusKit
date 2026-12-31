package main

import (
	"bytes"
	"context"
	"crypto/ecdh"
	"encoding/hex"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/seal"
	"github.com/noidme-git/NamusKit/relay/seal/sealtest"
	"github.com/noidme-git/NamusKit/relay/staff"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// member is who the tests' sessions are for, as the worker's stores name a member of staff.
const member = "staff:7f3a"

// memberSeed works out the member's signing key, as nostrtest works keys out.
const memberSeed = "member"

// standInVariable is the environment variable that makes the test binary stand in for ssh and the worker behind it,
// as the ssh adapter's test runs it: "worker" serves one session, and "broken" ends before it answers.
const standInVariable = "MODCTL_TEST_STAND_IN"

// now is the time on the member's machine, and on the worker's, in the tests.
func now() time.Time {
	return time.Unix(1800000000, 0)
}

// The values the tests' commands and the worker's answers give.
var (
	number   = cases.TicketNumberOf("report-1")
	vanished = cases.TicketNumberOf("vanish/request")
	key      = strings.Repeat("ab", 32)
	// sshCommand is the ssh command the tests' configuration gives: the fake worker is dialed by it, and nothing
	// runs it.
	sshCommand = []string{"/usr/bin/ssh", "-T", "staff@mod.example.org"}
)

// TestMain runs the tests; or, when standInVariable says so, stands in for ssh and the worker behind it.
func TestMain(m *testing.M) {
	switch os.Getenv(standInVariable) {
	case "worker":
		member := staff.Member{By: member, Key: sealtest.NewHolder(memberSeed).PublicKey()}
		if err := staff.Serve(context.Background(), os.Stdin, os.Stdout, member, now, &fakeDesk{}); err != nil {
			os.Exit(1)
		}
		os.Exit(0)
	case "broken":
		os.Exit(255)
	}
	os.Exit(m.Run())
}

// fakeDesk stands in for the worker's desk: it records each call, as its op and then its values, and gives what the
// test set, or err.
type fakeDesk struct {
	calls    []string
	err      error
	queue    []staff.Queued
	view     staff.CaseView
	ticket   cases.TicketNumber
	evidence staff.Evidence
}

func (d *fakeDesk) record(format string, values ...any) {
	d.calls = append(d.calls, fmt.Sprintf(format, values...))
}

func (d *fakeDesk) Queue(_ context.Context, by string, q staff.Query) ([]staff.Queued, error) {
	d.record("queue %s state=%s class=%s queues=%q", by, q.State, q.Class, q.Queues)
	return d.queue, d.err
}

func (d *fakeDesk) Show(_ context.Context, by string, n cases.TicketNumber) (staff.CaseView, error) {
	d.record("show %s %s", by, n)
	return d.view, d.err
}

func (d *fakeDesk) Approve(_ context.Context, by string, n cases.TicketNumber) error {
	d.record("approve %s %s", by, n)
	return d.err
}

func (d *fakeDesk) Reject(_ context.Context, by string, n cases.TicketNumber, why string) error {
	d.record("reject %s %s why=%s", by, n, why)
	return d.err
}

func (d *fakeDesk) Takedown(_ context.Context, by string, n cases.TicketNumber, why string, banAuthor bool) error {
	d.record("takedown %s %s why=%s banAuthor=%t", by, n, why, banAuthor)
	return d.err
}

func (d *fakeDesk) Ban(_ context.Context, by string, n cases.TicketNumber, why string, ban staff.Ban) error {
	d.record("ban %s %s why=%s %s=%s", by, n, why, ban.Type, ban.Value)
	return d.err
}

func (d *fakeDesk) Vanish(_ context.Context, by string, request nostr.Event) (cases.TicketNumber, error) {
	d.record("vanish %s kind=%d id=%s", by, request.Kind, request.ID)
	return d.ticket, d.err
}

func (d *fakeDesk) Ticket(_ context.Context, by string, n cases.TicketNumber, change staff.Change) error {
	d.record("ticket %s %s to=%s queue=%q", by, n, change.To, change.Queue)
	return d.err
}

func (d *fakeDesk) Evidence(_ context.Context, by string, n cases.TicketNumber, ref cases.SealedRef) (staff.Evidence,
	error) {
	d.record("evidence %s %s ref=%s", by, n, ref)
	return d.evidence, d.err
}

// fakeWorker is the worker's staff channel as the tests run it: staff.Serve, for the member whose key the tests'
// holder holds, over a pipe each way, with desk. It keeps the commands it was dialed by, and every byte sent to it.
type fakeWorker struct {
	desk     *fakeDesk
	dialed   [][]string
	lock     sync.Mutex
	received bytes.Buffer
}

// Write keeps what the worker was sent.
func (f *fakeWorker) Write(p []byte) (int, error) {
	f.lock.Lock()
	defer f.lock.Unlock()
	return f.received.Write(p)
}

// sent is every byte the worker was sent.
func (f *fakeWorker) sent() string {
	f.lock.Lock()
	defer f.lock.Unlock()
	return f.received.String()
}

// dial opens a session with the worker, as the command it's given would.
func (f *fakeWorker) dial(_ context.Context, command []string) (io.ReadWriteCloser, error) {
	f.dialed = append(f.dialed, command)
	requests, toWorker := io.Pipe()
	fromWorker, answers := io.Pipe()
	served := make(chan error, 1)
	session := staff.Member{By: member, Key: sealtest.NewHolder(memberSeed).PublicKey()}
	go func() {
		served <- staff.Serve(context.Background(), io.TeeReader(requests, f), answers, session, now, f.desk)
		_ = answers.Close()
	}()
	return pipeSession{Reader: fromWorker, Writer: toWorker, end: func() error {
		_ = toWorker.Close()
		_ = fromWorker.Close()
		return <-served
	}}, nil
}

// pipeSession is a session over pipes: its end closes them, and waits for the worker's end of it.
type pipeSession struct {
	io.Reader
	io.Writer
	end func() error
}

func (p pipeSession) Close() error {
	return p.end()
}

// evidenceKey is the tests' evidence key, an X25519 key, as an evidence key is.
func evidenceKey(t *testing.T) *ecdh.PrivateKey {
	t.Helper()
	raw := make([]byte, 32)
	if _, err := io.ReadFull(testkit.Random("evidence key"), raw); err != nil {
		t.Fatal(err)
	}
	private, err := ecdh.X25519().NewPrivateKey(raw)
	if err != nil {
		t.Fatal(err)
	}
	return private
}

// memberKeyFile is the member's signing key as its file holds it: 64 hex digits and a newline.
func memberKeyFile() string {
	return hex.EncodeToString(nostrtest.SecretKey(memberSeed)) + "\n"
}

// testConfig is the tests' configuration: the ssh command, and the member's key and the evidence key's private half
// in files beside it.
const testConfig = `{"v":1,"ssh":["/usr/bin/ssh","-T","staff@mod.example.org"],"key":"member.key",` +
	`"evidence":"evidence.key"}`

// configured writes document as the configuration, beside the member's key file and the evidence key's private
// half, each a file only its owner may read, and gives the configuration's path.
func configured(t *testing.T, document string) string {
	t.Helper()
	folder := testkit.TempDir(t, map[string]string{
		"modctl.json":  document,
		"member.key":   memberKeyFile(),
		"evidence.key": hex.EncodeToString(evidenceKey(t).Bytes()) + "\n",
	})
	return filepath.Join(folder, "modctl.json")
}

// fixture is what a run of the command reaches: its configuration, the fake worker, the member's holder, and the
// seed of the run's randomness. given is the key each run's holder was made from.
type fixture struct {
	config string
	worker *fakeWorker
	holder *sealtest.Holder
	seed   string
	given  []string
}

// newFixture is the tests' configuration, a fake worker with desk, and the member's holder.
func newFixture(t *testing.T, desk *fakeDesk) *fixture {
	t.Helper()
	return &fixture{config: configured(t, testConfig), worker: &fakeWorker{desk: desk},
		holder: sealtest.NewHolder(memberSeed), seed: "run"}
}

// ran is what a run of the command gave: its exit status, and what it wrote to its standard output and error.
type ran struct {
	status         int
	stdout, stderr string
}

// run runs the command with -config and the fixture's configuration, then args.
func (f *fixture) run(t *testing.T, args ...string) ran {
	t.Helper()
	return f.runWith(t, f.worker.dial, args...)
}

// runWith runs the command as run does, its sessions opened by dial.
func (f *fixture) runWith(t *testing.T, dial dialer, args ...string) ran {
	t.Helper()
	var stdout, stderr strings.Builder
	w := world{now: now, random: testkit.Random(f.seed), dial: dial,
		holder: func(key keyfile.Key) (seal.KeyHolder, error) {
			f.given = append(f.given, string(key.Bytes()))
			return f.holder, nil
		}}
	status := run(t.Context(), append([]string{"-config", f.config}, args...), &stdout, &stderr, w)
	return ran{status, stdout.String(), stderr.String()}
}

// normalized is text with each run of white space one space, so a test reads a table's lines as their words.
func normalized(text string) string {
	return strings.Join(strings.Fields(text), " ")
}

// TestACommandItCantRunIsRefusedWithItsUsage: a command line the command can't run as given exits 2, saying what's
// wrong and how it's run, and opens no session.
func TestACommandItCantRunIsRefusedWithItsUsage(t *testing.T) {
	ticket := number.String()
	tests := []struct {
		name  string
		args  []string
		error string
	}{
		{"no command", nil, "no command"},
		{"an unknown command", []string{"decide", ticket}, "an unknown command"},
		{"no ticket", []string{"show"}, "show: a ticket number"},
		{"a ticket that isn't one", []string{"approve", "R-7K2M"}, "approve: " + string(cases.NotATicketNumber)},
		{"an argument too many", []string{"approve", ticket, "now"}, "approve: an argument too many"},
		{"a flag the command doesn't take", []string{"queue", "-ticket", ticket}, "queue: "},
		{"a ticket change with no change", []string{"ticket", ticket}, "ticket: -to or -queue"},
		{"a ticket change with both", []string{"ticket", "-to", "closed", "-queue", "market", ticket},
			"ticket: -to or -queue"},
		{"a ban with no value", []string{"ban", ticket, "key"}, "ban: a ticket number, a type and a value"},
		{"evidence with nothing to do", []string{"evidence", ticket}, `evidence: "open"`},
		{"evidence opened into no file", []string{"evidence", "open", ticket, "ref-1"}, "evidence open: -out"},
		{"a vanishing with no request", []string{"vanish"}, "vanish: the file of the request"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := newFixture(t, &fakeDesk{})
			got := f.run(t, test.args...)
			if got.status != 2 || !strings.Contains(got.stderr, "modctl: "+test.error) ||
				!strings.Contains(got.stderr, "usage:") {
				t.Errorf("exited %d, saying %q; want 2, saying %q and how it's run", got.status, got.stderr, test.error)
			}
			if len(f.worker.dialed) != 0 || got.stdout != "" {
				t.Errorf("opened %d sessions and said %q, want none and nothing", len(f.worker.dialed), got.stdout)
			}
		})
	}
	t.Run("no configuration", func(t *testing.T) {
		var stdout, stderr strings.Builder
		f := newFixture(t, &fakeDesk{})
		w := world{now: now, random: testkit.Random(f.seed), dial: f.worker.dial,
			holder: func(keyfile.Key) (seal.KeyHolder, error) { return f.holder, nil }}
		status := run(t.Context(), []string{"approve", number.String()}, &stdout, &stderr, w)
		if status != 2 || !strings.Contains(stderr.String(), "modctl: -config is required") {
			t.Errorf("exited %d, saying %q; want 2, asking for -config", status, stderr.String())
		}
	})
}

// TestTheConfigurationIsReadStrictly: the configuration is read strictly, and one that breaks its rules is refused,
// saying where and what's wrong, before the member's key is read or any session opens.
func TestTheConfigurationIsReadStrictly(t *testing.T) {
	tests := []struct {
		name     string
		document string
		error    string
	}{
		{"another version", `{"v":2,"ssh":["/usr/bin/ssh","host"],"key":"member.key"}`,
			"$.v: " + string(unknownVersion)},
		{"no ssh command", `{"v":1,"key":"member.key"}`, "$.ssh: " + string(noSSH)},
		{"an ssh found on a PATH", `{"v":1,"ssh":["ssh","host"],"key":"member.key"}`,
			"$.ssh[0]: " + string(notAbsolute)},
		{"no key", `{"v":1,"ssh":["/usr/bin/ssh","host"]}`, "$.key: " + string(noKey)},
		{"a key written in place of its file", `{"v":1,"ssh":["/usr/bin/ssh","host"],"key":"` + key + `"}`, "$.key: "},
		{"a key the configuration doesn't have", `{"v":1,"ssh":["/usr/bin/ssh","host"],"key":"member.key",` +
			`"host":"mod.example.org"}`, "$.host: "},
		{"no version", `{"ssh":["/usr/bin/ssh","host"],"key":"member.key"}`, string(strict.MissingVersion)},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzReadConfig", []byte(test.document))
			f := newFixture(t, &fakeDesk{})
			f.config = configured(t, test.document)
			got := f.run(t, "approve", number.String())
			if got.status != 1 || !strings.Contains(got.stderr, f.config+": ") ||
				!strings.Contains(got.stderr, test.error) {
				t.Errorf("exited %d, saying %q; want 1, saying %q of the configuration", got.status, got.stderr,
					test.error)
			}
			if len(f.given) != 0 || len(f.worker.dialed) != 0 {
				t.Errorf("read the key %d times and opened %d sessions, want neither", len(f.given),
					len(f.worker.dialed))
			}
		})
	}
}
