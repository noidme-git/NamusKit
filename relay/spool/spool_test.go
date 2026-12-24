package spool_test

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/spool"
	"github.com/noidme-git/NamusKit/relay/strict"
)

const zeros62 = "00000000000000000000000000000000000000000000000000000000000000"

// The drafts the tests spool, made up for them, and the first one's JSON, written out by hand.
var (
	flagged = contract.TicketDraft{
		Subject:  contract.Ref{Type: contract.RefEvent, Value: "e1" + zeros62},
		ReasonID: "content.phone",
		Field:    "content",
		Class:    "contact-info",
		Source:   "policy",
		At:       time.Date(2026, 12, 24, 10, 30, 0, 0, time.UTC),
	}
	reported = contract.TicketDraft{
		Subject:  contract.Ref{Type: contract.RefBlob, Value: "9f" + zeros62},
		ReasonID: "nudity",
		Class:    "intimate-images",
		Source:   "blob.report",
		At:       time.Date(2026, 12, 24, 9, 0, 0, 0, time.UTC),
		Refs:     []contract.Ref{{Type: contract.RefKey, Value: "a7" + zeros62}},
	}
)

const flaggedJSON = `{"v":1,"subject":{"type":"event","value":"e1` + zeros62 + `"},"reasonID":"content.phone",` +
	`"field":"content","class":"contact-info","source":"policy","at":"2026-12-24T10:30:00Z"}`

// hashName is the name a spool gives a draft whose JSON is text: the SHA-256 of its bytes.
func hashName(text string) string {
	sum := sha256.Sum256([]byte(text))
	return hex.EncodeToString(sum[:])
}

// open opens a spool in a new folder, closed when the test ends, and returns it with the folder's path.
func open(t *testing.T) (*spool.Spool, string) {
	t.Helper()
	dir := filepath.Join(t.TempDir(), "drafts")
	s, err := spool.Open(dir)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = s.Close() })
	return s, dir
}

// listed returns what a spool lists, failing the test on an error.
func listed(t *testing.T, s *spool.Spool) []spool.Entry {
	t.Helper()
	entries, err := s.List()
	if err != nil {
		t.Fatal(err)
	}
	return entries
}

// sameDraft reports whether two drafts are the same, their times compared as instants.
func sameDraft(a, b contract.TicketDraft) bool {
	return a.At.Equal(b.At) && a.Subject == b.Subject && a.ReasonID == b.ReasonID && a.Field == b.Field &&
		a.Class == b.Class && a.Source == b.Source && slices.Equal(a.Refs, b.Refs)
}

func TestDraftsArePutListedOldestFirstAndAcknowledged(t *testing.T) {
	s, dir := open(t)
	flaggedName, err := s.Put(flagged)
	if err != nil {
		t.Fatal(err)
	}
	if flaggedName != hashName(flaggedJSON) {
		t.Errorf("named %s, want the SHA-256 of its JSON, %s", flaggedName, hashName(flaggedJSON))
	}
	written, err := os.ReadFile(filepath.Join(dir, flaggedName+".json"))
	if err != nil || string(written) != flaggedJSON {
		t.Fatalf("the file holds %q: %v", written, err)
	}
	info, err := os.Stat(filepath.Join(dir, flaggedName+".json"))
	if err != nil || info.Mode().Perm() != 0o600 {
		t.Errorf("the file's mode: %v, %v; want 0600", info.Mode(), err)
	}
	reportedName, err := s.Put(reported)
	if err != nil {
		t.Fatal(err)
	}

	entries := listed(t, s)
	if len(entries) != 2 || entries[0].Name != reportedName || entries[1].Name != flaggedName {
		t.Fatalf("listed %+v, want the report (09:00) before the flag (10:30)", entries)
	}
	for index, want := range []contract.TicketDraft{reported, flagged} {
		if entries[index].Err != nil || !sameDraft(entries[index].Draft, want) {
			t.Errorf("entry %d: %+v", index, entries[index])
		}
	}

	if err := s.Ack(reportedName); err != nil {
		t.Fatal(err)
	}
	if entries := listed(t, s); len(entries) != 1 || entries[0].Name != flaggedName {
		t.Errorf("after the ack, listed %+v", entries)
	}
	if err := s.Ack(reportedName); err != nil {
		t.Errorf("a second ack: %v, want none", err)
	}
	for _, name := range []string{"", "../" + flaggedName, flaggedName + ".json", strings.ToUpper(flaggedName)} {
		if err := s.Ack(name); !errors.Is(err, spool.BadName) {
			t.Errorf("ack %q: %v, want BadName", name, err)
		}
	}
	if entries := listed(t, s); len(entries) != 1 {
		t.Errorf("a refused ack removed a draft: %+v", entries)
	}
}

func TestPuttingADraftAgainKeepsOneCopy(t *testing.T) {
	s, dir := open(t)
	first, err := s.Put(flagged)
	if err != nil {
		t.Fatal(err)
	}
	sameInIndia := flagged
	sameInIndia.At = flagged.At.In(time.FixedZone("IST", 5*3600+1800))
	second, err := s.Put(sameInIndia)
	if err != nil || second != first {
		t.Errorf("put again: %s, %v; want %s", second, err, first)
	}
	files, err := os.ReadDir(dir)
	if err != nil || len(files) != 1 {
		t.Errorf("the folder holds %v: %v", files, err)
	}
}

func TestAnInvalidDraftIsntSpooled(t *testing.T) {
	s, dir := open(t)
	invalid := flagged
	invalid.Subject = contract.Ref{}
	if _, err := s.Put(invalid); !isRefusal(err, nostr.NoValue) {
		t.Errorf("put: %v, want the draft's refusal", err)
	}
	if files, _ := os.ReadDir(dir); len(files) != 0 {
		t.Errorf("the folder holds %v", files)
	}
}

// isRefusal reports whether err is an Errors whose first refusal is problem.
func isRefusal(err error, problem strict.Problem) bool {
	refusals, isErrors := errors.AsType[strict.Errors](err)
	return isErrors && len(refusals) > 0 && refusals[0].Problem == problem
}

func TestWhatIsntAWholeDraftIsPassedOverOrReported(t *testing.T) {
	s, dir := open(t)
	name, err := s.Put(flagged)
	if err != nil {
		t.Fatal(err)
	}
	newer := strings.Replace(flaggedJSON, `"v":1`, `"v":2`, 1)
	tooLong := strings.Replace(flaggedJSON, `"policy"`, `"`+strings.Repeat("p", contract.MaxDraftBytes)+`"`, 1)
	plant := map[string]string{
		// What a writer killed mid-file leaves: half a draft under a temporary name.
		".tmp-" + name + "-4242-1": flaggedJSON[:len(flaggedJSON)/2],
		".tmp-other":               "{",
		"notes.txt":                "not a draft",
		// Half a draft under a draft's name, as a disk that lost a write might leave.
		hashName(flaggedJSON+"x") + ".json": flaggedJSON[:len(flaggedJSON)/2],
		// A whole file whose name is its hash, that isn't a draft this reader takes.
		hashName(newer) + ".json":   newer,
		hashName(tooLong) + ".json": tooLong,
	}
	for file, contents := range plant {
		if err := os.WriteFile(filepath.Join(dir, file), []byte(contents), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.Mkdir(filepath.Join(dir, hashName("a folder")+".json"), 0o700); err != nil {
		t.Fatal(err)
	}

	problems := map[string]func(error) bool{
		hashName(flaggedJSON + "x"): func(err error) bool { return errors.Is(err, spool.NotItsHash) },
		hashName(newer):             func(err error) bool { return isRefusal(err, contract.UnsupportedVersion) },
		hashName(tooLong):           func(err error) bool { return isRefusal(err, contract.TooLong) },
	}
	entries := listed(t, s)
	var drafts []string
	for _, entry := range entries {
		if entry.Err == nil {
			drafts = append(drafts, entry.Name)
			continue
		}
		if isProblem, expected := problems[entry.Name]; !expected || !isProblem(entry.Err) {
			t.Errorf("%s: %v", entry.Name, entry.Err)
		}
		delete(problems, entry.Name)
	}
	if !slices.Equal(drafts, []string{name}) || len(problems) != 0 {
		t.Errorf("drafts %v, unreported %v", drafts, problems)
	}
}

func TestOpenKeepsTheFolderToItsOwner(t *testing.T) {
	parent := t.TempDir()
	made := filepath.Join(parent, "made", "drafts")
	s, err := spool.Open(made)
	if err != nil {
		t.Fatal(err)
	}
	_ = s.Close()
	if info, err := os.Stat(made); err != nil || info.Mode().Perm() != 0o700 {
		t.Errorf("a folder Open made: %v, %v; want 0700", info.Mode(), err)
	}

	tests := []struct {
		mode os.FileMode
		want error
	}{
		{0o700, nil},
		{0o750, nil},
		{0o770, spool.OpenFolder},
		{0o702, spool.OpenFolder},
		{0o777, spool.OpenFolder},
	}
	for _, test := range tests {
		dir := filepath.Join(parent, test.mode.String())
		if err := os.Mkdir(dir, 0o700); err != nil {
			t.Fatal(err)
		}
		if err := os.Chmod(dir, test.mode); err != nil {
			t.Fatal(err)
		}
		s, err := spool.Open(dir)
		if !errors.Is(err, test.want) || (err == nil) != (test.want == nil) {
			t.Errorf("a folder of mode %v: %v, want %v", test.mode, err, test.want)
		}
		if err == nil {
			_ = s.Close()
		}
	}
	file := filepath.Join(parent, "a-file")
	if err := os.WriteFile(file, nil, 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := spool.Open(file); err == nil {
		t.Error("opened a file as a spool")
	}
}
