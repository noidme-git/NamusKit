package casejournal_test

import (
	"crypto/ed25519"
	"crypto/x509"
	"encoding/hex"
	"encoding/pem"
	"errors"
	"fmt"
	"io/fs"
	"regexp"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/keyfile"
)

// prevKey finds a line's "prev" key and its value.
var prevKey = regexp.MustCompile(`"prev":"[0-9a-f]{64}"`)

// sigKey finds a checkpoint's "sig" key and its value.
var sigKey = regexp.MustCompile(`,"sig":"([0-9a-f]{128})"`)

// rechain is lines with each line from the one numbered from on, its header line 1, made to follow the line before
// it again: its prev the line before's hash, and its hash made again.
func rechain(lines []string, from int) []string {
	for at := from; at <= len(lines); at++ {
		before := hashKey.FindStringSubmatch(lines[at-2])[1]
		lines[at-1] = rehash(prevKey.ReplaceAllString(lines[at-1], `"prev":"`+before+`"`))
	}
	return lines
}

// flipLastDigit is a sig key, `,"sig":"<128 hex>"`, with its last hex digit changed.
func flipLastDigit(sig string) string {
	digit := byte('0')
	if sig[len(sig)-2] == '0' {
		digit = '1'
	}
	return sig[:len(sig)-2] + string(digit) + `"`
}

// checkpoint asks store for a checkpoint, failing the test when it can't.
func checkpoint(t *testing.T, store *casejournal.Store) {
	t.Helper()
	if err := store.Checkpoint(); err != nil {
		t.Fatalf("Checkpoint: %v", err)
	}
}

// verified is the report Verify gives of store's journal, failing the test when it finds a break.
func verified(t *testing.T, store *casejournal.Store) casejournal.Report {
	t.Helper()
	report, err := store.Verify()
	if err != nil {
		t.Fatalf("Verify: %v", err)
	}
	return report
}

// checkpointed writes a journal whose lines are: 2 opens a case, 3 moves it to acknowledged, 4 a checkpoint, 5 moves
// it to reviewing, 6 a checkpoint, and 7 moves it to decided, a minute after the line before each. It leaves the
// store open.
func checkpointed(t *testing.T, h *harness) *casejournal.Store {
	t.Helper()
	store := h.open()
	file := openCase(t, store, report("report-1"), "system:intake")
	h.clock.Advance(time.Minute)
	apply(t, store, file.Number, casejournal.Move(cases.Acknowledged), "staff:alice")
	h.clock.Advance(time.Minute)
	checkpoint(t, store)
	h.clock.Advance(time.Minute)
	apply(t, store, file.Number, casejournal.Move(cases.Reviewing), "staff:bob")
	h.clock.Advance(time.Minute)
	checkpoint(t, store)
	h.clock.Advance(time.Minute)
	apply(t, store, file.Number, casejournal.Move(cases.Decided), "staff:carol")
	return store
}

func TestVerifyReportsTheLastGoodCheckpoint(t *testing.T) {
	tests := []struct {
		name       string
		edit       func(lines []string) []string
		line       int
		problem    casejournal.Error
		checkpoint uint64
	}{
		{"a line after the last checkpoint changed", changed(7, "staff:carol", "staff:carom"), 7,
			casejournal.ErrEdited, 5},
		{"a line between the checkpoints changed", changed(5, "staff:bob", "staff:bom"), 5, casejournal.ErrEdited, 3},
		{"the first line changed", changed(2, "system:intake", "system:intakf"), 2, casejournal.ErrEdited, 0},
		{"a changed line, and every line after it, hashed again", func(lines []string) []string {
			lines[4] = rehash(strings.Replace(lines[4], "staff:bob", "staff:bom", 1))
			return rechain(lines, 6)
		}, 6, casejournal.ErrSignature, 3},
		{"the line after the last checkpoint changed, and hashed again", func(lines []string) []string {
			lines[6] = rehash(strings.Replace(lines[6], "staff:carol", "staff:carom", 1))
			return lines
		}, 7, casejournal.ErrShort, 5},
		{"a checkpoint's signature changed, and every line from it hashed again", func(lines []string) []string {
			lines[3] = sigKey.ReplaceAllStringFunc(lines[3], flipLastDigit)
			return rechain(lines, 4)
		}, 4, casejournal.ErrSignature, 0},
		{"the last line removed while the store runs", func(lines []string) []string {
			return lines[:len(lines)-1]
		}, 7, casejournal.ErrShort, 5},
		{"the last checkpoint and the line after it removed while the store runs", func(lines []string) []string {
			return lines[:len(lines)-2]
		}, 5, casejournal.ErrShort, 3},
		{"every line removed while the store runs", func(lines []string) []string { return lines[:1] }, 2,
			casejournal.ErrShort, 0},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			store := checkpointed(t, h)
			defer store.Close()
			h.write(test.edit(h.lines()))
			report, err := store.Verify()
			found := breakOf(t, err)
			if found.Line != test.line || !errors.Is(err, test.problem) {
				t.Errorf("Verify found line %d: %v; want line %d: %v", found.Line, found.Problem, test.line,
					test.problem)
			}
			if report.Checkpoint.Seq != test.checkpoint {
				t.Errorf("Verify gave the checkpoint numbered %d as the last good one, want %d",
					report.Checkpoint.Seq, test.checkpoint)
			}
			if report.Lines != test.line-2 {
				t.Errorf("Verify checked %d lines before the break, want %d", report.Lines, test.line-2)
			}
		})
	}
}

func TestACheckpointIsSignedAsDocumented(t *testing.T) {
	h := newHarness(t)
	store := checkpointed(t, h)
	defer store.Close()
	report := verified(t, store)
	if report.Checkpoint.Seq != 5 || !report.Checkpoint.At.Equal(start.Add(4*time.Minute)) {
		t.Fatalf("the last checkpoint is numbered %d at %v, want 5 at %v", report.Checkpoint.Seq,
			report.Checkpoint.At, start.Add(4*time.Minute))
	}
	public := signingKey("audit").Public().(ed25519.PublicKey)
	for _, at := range []int{4, 6} {
		checkpointLine := h.lines()[at-1]
		if !strings.Contains(checkpointLine, `"actor":"system:journal","op":"checkpoint","data":{"key":"`+
			hex.EncodeToString(public)+`","sig":"`) {
			t.Fatalf("line %d isn't a checkpoint by system:journal naming the audit key", at)
		}
		sig, err := hex.DecodeString(sigKey.FindStringSubmatch(checkpointLine)[1])
		if err != nil {
			t.Fatal(err)
		}
		unsigned := hashKey.ReplaceAllString(sigKey.ReplaceAllString(checkpointLine, ""), "}")
		if !ed25519.Verify(public, []byte("casejournal checkpoint v1\n"+unsigned), sig) {
			t.Errorf("line %d's signature isn't the audit key's over the line without its sig and hash", at)
		}
	}
}

func TestCheckpointsComeEveryThousandLinesAndEveryHour(t *testing.T) {
	t.Run("every thousand lines", func(t *testing.T) {
		h := newHarness(t)
		h.files = quickFiles{journal.SystemFiles()}
		store := h.open()
		defer store.Close()
		for n := 1; n <= 999; n++ {
			openCase(t, store, report(fmt.Sprintf("report-%d", n)), "system:intake")
		}
		if got := verified(t, store); got.Last.Seq != 999 || got.Checkpoint.Seq != 0 {
			t.Fatalf("after 999 lines: the last line is numbered %d and the last checkpoint %d, want 999 and none",
				got.Last.Seq, got.Checkpoint.Seq)
		}
		openCase(t, store, report("report-1000"), "system:intake")
		if got := verified(t, store); got.Last.Seq != 1001 || got.Checkpoint.Seq != 1001 {
			t.Fatalf("after 1,000 lines: the last line is numbered %d and the last checkpoint %d, want 1001 for both",
				got.Last.Seq, got.Checkpoint.Seq)
		}
		openCase(t, store, report("report-1001"), "system:intake")
		if got := verified(t, store); got.Last.Seq != 1002 || got.Checkpoint.Seq != 1001 {
			t.Errorf("after one more: the last line is numbered %d and the last checkpoint %d, want 1002 and 1001",
				got.Last.Seq, got.Checkpoint.Seq)
		}
	})
	t.Run("every hour", func(t *testing.T) {
		h := newHarness(t)
		store := h.open()
		defer store.Close()
		file := openCase(t, store, report("report-1"), "system:intake")
		steps := []struct {
			wait             time.Duration
			to               cases.State
			last, checkpoint uint64
		}{
			{59 * time.Minute, cases.Acknowledged, 2, 0},
			{time.Minute, cases.Reviewing, 4, 4},
			{59 * time.Minute, cases.Held, 5, 4},
			{time.Minute, cases.Reviewing, 7, 7},
		}
		for _, step := range steps {
			h.clock.Advance(step.wait)
			apply(t, store, file.Number, casejournal.Move(step.to), "staff:alice")
			if got := verified(t, store); got.Last.Seq != step.last || got.Checkpoint.Seq != step.checkpoint {
				t.Fatalf("after the move to %s: the last line is numbered %d and the last checkpoint %d, want %d and %d",
					step.to, got.Last.Seq, got.Checkpoint.Seq, step.last, step.checkpoint)
			}
		}
	})
}

func TestCheckpointAndCloseSignTheLinesNotYetSigned(t *testing.T) {
	h := newHarness(t)
	store := h.open()
	checkpoint(t, store)
	if got := verified(t, store); got.Lines != 0 {
		t.Fatalf("a checkpoint of an empty journal wrote %d lines, want none", got.Lines)
	}
	file := openCase(t, store, report("report-1"), "system:intake")
	checkpoint(t, store)
	checkpoint(t, store)
	if got := verified(t, store); got.Last.Seq != 2 || got.Checkpoint.Seq != 2 {
		t.Fatalf("after two checkpoints of one line: the last line is numbered %d and the last checkpoint %d, "+
			"want 2 for both", got.Last.Seq, got.Checkpoint.Seq)
	}
	apply(t, store, file.Number, casejournal.Move(cases.Acknowledged), "staff:alice")
	closeStore(t, store)
	store = h.open()
	defer store.Close()
	if got := verified(t, store); got.Last.Seq != 4 || got.Checkpoint.Seq != 4 {
		t.Errorf("after Close: the last line is numbered %d and the last checkpoint %d, want 4 for both",
			got.Last.Seq, got.Checkpoint.Seq)
	}
}

func TestOpenTakesTheCheckpointsOfARetiredAuditKey(t *testing.T) {
	h := newHarness(t)
	closeStore(t, checkpointed(t, h))
	h.key = auditKey(t, "the next audit key")
	_, err := casejournal.Open(h.options())
	if found := breakOf(t, err); found.Line != 4 || !errors.Is(err, casejournal.ErrSignature) {
		t.Fatalf("Open with another audit key found line %d: %v; want line 4: %v", found.Line, found.Problem,
			casejournal.ErrSignature)
	}
	o := h.options()
	o.Retired = []ed25519.PublicKey{signingKey("audit").Public().(ed25519.PublicKey)}
	store, err := casejournal.Open(o)
	if err != nil {
		t.Fatalf("Open with the retired key's public half: %v", err)
	}
	defer store.Close()
	file, _ := store.Get(cases.TicketNumberOf("report-1"))
	h.clock.Advance(time.Minute)
	apply(t, store, file.Number, casejournal.Move(cases.Closed), "staff:alice")
	checkpoint(t, store)
	verified(t, store)
	next := hex.EncodeToString(signingKey("the next audit key").Public().(ed25519.PublicKey))
	if lines := h.lines(); !strings.Contains(lines[len(lines)-1], `"key":"`+next+`"`) {
		t.Error("the new checkpoint doesn't name the new audit key")
	}
}

func TestOpenRefusesAnAuditKeyThatIsntOne(t *testing.T) {
	private := signingKey("audit")
	publicDER, err := x509.MarshalPKIXPublicKey(private.Public())
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		name string
		key  func(t *testing.T) keyfile.Key
	}{
		{"no key", func(*testing.T) keyfile.Key { return keyfile.Key{} }},
		{"a seed in hex", func(t *testing.T) keyfile.Key {
			return keyFileHolding(t, []byte(hex.EncodeToString(private.Seed())+"\n"))
		}},
		{"a public key", func(t *testing.T) keyfile.Key {
			return keyFileHolding(t, pem.EncodeToMemory(&pem.Block{Type: "PUBLIC KEY", Bytes: publicDER}))
		}},
		{"a private key block that isn't PKCS #8", func(t *testing.T) keyfile.Key {
			return keyFileHolding(t, pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: private.Seed()}))
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			h.key = test.key(t)
			store, err := casejournal.Open(h.options())
			if err == nil {
				store.Close()
			}
			if !errors.Is(err, casejournal.ErrAuditKey) {
				t.Fatalf("Open gave %v, want %v", err, casejournal.ErrAuditKey)
			}
			if strings.Contains(err.Error(), hex.EncodeToString(private.Seed()[:8])) {
				t.Errorf("the error %q holds the key's bytes", err)
			}
		})
	}
}

// forgedCheckpoint is a checkpoint by actor to follow lines, the journal's lines with its header first, signed with
// key as the package's documentation says a checkpoint is signed, at the time at.
func forgedCheckpoint(t *testing.T, lines []string, actor casejournal.Actor, key ed25519.PrivateKey,
	at time.Time) string {
	t.Helper()
	last := lines[len(lines)-1]
	_, rest, _ := strings.Cut(last, `{"seq":`)
	seqText, _, _ := strings.Cut(rest, ",")
	var seq int
	if _, err := fmt.Sscan(seqText, &seq); err != nil {
		t.Fatal(err)
	}
	public := hex.EncodeToString(key.Public().(ed25519.PublicKey))
	unsigned := fmt.Sprintf(`{"seq":%d,"prev":"%s","at":%d,"actor":"%s","op":"checkpoint","data":{"key":"%s"}}`,
		seq+1, hashKey.FindStringSubmatch(last)[1], at.Unix(), actor, public)
	sig := ed25519.Sign(key, []byte("casejournal checkpoint v1\n"+unsigned))
	signed := strings.TrimSuffix(unsigned, "}}") + `,"sig":"` + hex.EncodeToString(sig) + `"}}`
	return rehash(strings.TrimSuffix(signed, "}") + `,"hash":"` + strings.Repeat("0", 64) + `"}`)
}

func TestARetiredKeysCheckpointAfterTheAuditKeysIsRefused(t *testing.T) {
	h := newHarness(t)
	closeStore(t, checkpointed(t, h))
	h.key = auditKey(t, "the next audit key")
	o := h.options()
	o.Retired = []ed25519.PublicKey{signingKey("audit").Public().(ed25519.PublicKey)}
	store, err := casejournal.Open(o)
	if err != nil {
		t.Fatal(err)
	}
	h.clock.Advance(time.Minute)
	apply(t, store, cases.TicketNumberOf("report-1"), casejournal.Move(cases.Closed), "staff:alice")
	closeStore(t, store)
	// Someone who kept the retired key signs a checkpoint after the new key's.
	lines := h.lines()
	if opOf(lines[len(lines)-1]) != "checkpoint" {
		t.Fatal("the journal doesn't end with the new key's checkpoint")
	}
	h.write(append(lines, forgedCheckpoint(t, lines, "system:journal", signingKey("audit"), h.clock.Now())))
	_, err = casejournal.Open(o)
	if found := breakOf(t, err); found.Line != len(lines)+1 || !errors.Is(err, casejournal.ErrSignature) {
		t.Errorf("Open found line %d: %v; want line %d: %v", found.Line, found.Problem, len(lines)+1,
			casejournal.ErrSignature)
	}
}

func TestAForgedCheckpointOfTheAuditKeyChecks(t *testing.T) {
	// The control for the test above: the same forgery, with the audit key itself, follows the documentation.
	h := newHarness(t)
	closeStore(t, checkpointed(t, h))
	lines := h.lines()
	h.write(append(lines, forgedCheckpoint(t, lines, "system:journal", signingKey("audit"), h.clock.Now())))
	store := h.open()
	defer store.Close()
	if got := verified(t, store); got.Checkpoint.Seq != uint64(len(lines)) {
		t.Errorf("the last checkpoint is numbered %d, want %d", got.Checkpoint.Seq, len(lines))
	}
}

// failingCheckpoints are the system's files, whose writes of a checkpoint fail while failures is above zero, each
// failure taking one off it.
type failingCheckpoints struct {
	journal.Files
	failures *int
}

func (f failingCheckpoints) OpenFile(path string, flag int, mode fs.FileMode) (journal.File, error) {
	file, err := f.Files.OpenFile(path, flag, mode)
	if err != nil {
		return nil, err
	}
	return failingCheckpoint{file, f.failures}, nil
}

// failingCheckpoint is a file of failingCheckpoints.
type failingCheckpoint struct {
	journal.File
	failures *int
}

func (f failingCheckpoint) Write(b []byte) (int, error) {
	if *f.failures > 0 && strings.Contains(string(b), `"op":"checkpoint"`) {
		*f.failures--
		return 0, errors.New("a write the test failed")
	}
	return f.File.Write(b)
}

func TestACheckpointThatFailsIsTriedAgainWithTheNextLine(t *testing.T) {
	h := newHarness(t)
	failures := 1
	h.files = failingCheckpoints{journal.SystemFiles(), &failures}
	var logged []string
	o := h.options()
	o.Log = func(line string) { logged = append(logged, line) }
	store, err := casejournal.Open(o)
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	file := openCase(t, store, report("report-1"), "system:intake")
	h.clock.Advance(time.Hour)
	apply(t, store, file.Number, casejournal.Move(cases.Acknowledged), "staff:alice")
	if got := verified(t, store); got.Last.Seq != 2 || got.Checkpoint.Seq != 0 {
		t.Fatalf("after a checkpoint that failed: the last line is numbered %d and the last checkpoint %d, "+
			"want 2 and none", got.Last.Seq, got.Checkpoint.Seq)
	}
	if len(logged) != 1 || !strings.Contains(logged[0], "checkpoint") {
		t.Fatalf("the log has %q, want one line about the checkpoint", logged)
	}
	for _, leak := range []string{"R-", "staff:", "system:", "sealed:", keyA[:16]} {
		if strings.Contains(logged[0], leak) {
			t.Errorf("the log line %q holds %q, from the journal", logged[0], leak)
		}
	}
	apply(t, store, file.Number, casejournal.Move(cases.Reviewing), "staff:alice")
	if got := verified(t, store); got.Last.Seq != 4 || got.Checkpoint.Seq != 4 {
		t.Errorf("after the next line: the last line is numbered %d and the last checkpoint %d, want 4 for both",
			got.Last.Seq, got.Checkpoint.Seq)
	}
}

func TestOpenLogsTheLinesAfterTheLastCheckpoint(t *testing.T) {
	tests := []struct {
		name     string
		journal  func(t *testing.T, h *harness) // writes the journal in the harness's folder, its store closed
		unsigned int
	}{
		{"a journal closed as it should be", func(t *testing.T, h *harness) { closeStore(t, checkpointed(t, h)) }, 0},
		{"a journal a crash stopped before its last checkpoint", func(t *testing.T, h *harness) {
			closeStore(t, threeLines(t, h))
			lines := h.lines()
			h.write(lines[:len(lines)-1])
		}, 3},
		{"a line added after the last checkpoint, as the store never wrote it", func(t *testing.T, h *harness) {
			closeStore(t, checkpointed(t, h))
			// Line 7 moves the case to decided, by staff:carol, and line 8 is the checkpoint Close made.
			lines := h.lines()
			added := strings.Replace(lines[6], `"seq":6,`, `"seq":8,`, 1)
			added = prevKey.ReplaceAllString(added, `"prev":"`+hashKey.FindStringSubmatch(lines[7])[1]+`"`)
			h.write(append(lines, rehash(strings.Replace(added, `"to":"decided"`, `"to":"closed"`, 1))))
		}, 1},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			test.journal(t, h)
			var logged []string
			o := h.options()
			o.Log = func(line string) { logged = append(logged, line) }
			store, err := casejournal.Open(o)
			if err != nil {
				t.Fatalf("Open: %v", err)
			}
			defer store.Close()
			// The documentation's way to tell the store's own lines from others': Verify right after Open.
			if report := verified(t, store); int(report.Last.Seq-report.Checkpoint.Seq) != test.unsigned {
				t.Errorf("after Open, Verify gives the last line %d and the last checkpoint %d, want %d lines between",
					report.Last.Seq, report.Checkpoint.Seq, test.unsigned)
			}
			if test.unsigned == 0 {
				if len(logged) > 0 {
					t.Errorf("the log has %q, want nothing", logged)
				}
				return
			}
			if len(logged) != 1 || !strings.HasSuffix(logged[0], ": "+strconv.Itoa(test.unsigned)) {
				t.Fatalf("the log has %q, want one line giving %d lines taken unsigned", logged, test.unsigned)
			}
			for _, leak := range []string{"R-", "staff:", "carol", "system:", "sealed:", "spam", keyA[:16]} {
				if strings.Contains(logged[0], leak) {
					t.Errorf("the log line %q holds %q, from the journal", logged[0], leak)
				}
			}
		})
	}
}
