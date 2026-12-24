package backup_test

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"slices"
	"strconv"
	"strings"
	"testing"
)

// The fake strfry. Tests run this test binary again as the event store's program: with fakeVariable set, it acts
// as strfry would for the command it's given, instead of running the tests.
const (
	// fakeVariable turns the binary into the fake; its value is a file the fake appends its arguments to, one JSON
	// array a line.
	fakeVariable = "BACKUP_TEST_FAKE_STRFRY"
	// fakeEvents names the file whose lines the fake's scan prints.
	fakeEvents = "BACKUP_TEST_FAKE_EVENTS"
	// fakeImported names the file the fake's import writes what it reads to.
	fakeImported = "BACKUP_TEST_FAKE_IMPORTED"
	// fakeExit, when set, is the status the fake exits with.
	fakeExit = "BACKUP_TEST_FAKE_EXIT"
	// fakeDuring, when set, names a file the fake's scan appends fakeDuringLine to before it prints, as a moderator's
	// tool would append to a ban list while an export runs.
	fakeDuring     = "BACKUP_TEST_FAKE_DURING"
	fakeDuringLine = "BACKUP_TEST_FAKE_DURING_LINE"
)

func TestMain(m *testing.M) {
	if record := os.Getenv(fakeVariable); record != "" {
		os.Exit(fakeStrfry(record, os.Args[1:]))
	}
	os.Exit(m.Run())
}

// fakeStrfry records its arguments, then does what strfry's scan or import would, and returns its exit status.
func fakeStrfry(record string, args []string) int {
	line, _ := json.Marshal(args)
	if err := appendTo(record, string(line)+"\n"); err != nil {
		return 3
	}
	switch {
	case slices.Contains(args, "scan"):
		if during := os.Getenv(fakeDuring); during != "" {
			if err := appendTo(during, os.Getenv(fakeDuringLine)); err != nil {
				return 3
			}
		}
		events, err := os.ReadFile(os.Getenv(fakeEvents))
		if err != nil {
			return 3
		}
		os.Stdout.Write(events)
	case slices.Contains(args, "import"):
		read, err := io.ReadAll(os.Stdin)
		if err != nil || os.WriteFile(os.Getenv(fakeImported), read, 0o600) != nil {
			return 3
		}
	default:
		return 2
	}
	if status := os.Getenv(fakeExit); status != "" {
		code, _ := strconv.Atoi(status)
		return code
	}
	return 0
}

// appendTo appends text to the file at path.
func appendTo(path, text string) error {
	file, err := os.OpenFile(path, os.O_WRONLY|os.O_APPEND|os.O_CREATE, 0o600)
	if err != nil {
		return err
	}
	_, err = file.WriteString(text)
	if closeErr := file.Close(); err == nil {
		err = closeErr
	}
	return err
}

// fakeRun is one test's fake strfry: the program's path, and the files it records to and reads from.
type fakeRun struct {
	binary   string
	args     string
	events   string
	imported string
}

// newFake sets the fake up for a test, printing events from its scan, one a line.
func newFake(t *testing.T, events ...string) fakeRun {
	t.Helper()
	binary, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	f := fakeRun{binary: binary, args: dir + "/args", events: dir + "/events", imported: dir + "/imported"}
	var lines string
	for _, e := range events {
		lines += e + "\n"
	}
	if err := os.WriteFile(f.events, []byte(lines), 0o600); err != nil {
		t.Fatal(err)
	}
	t.Setenv(fakeVariable, f.args)
	t.Setenv(fakeEvents, f.events)
	t.Setenv(fakeImported, f.imported)
	return f
}

// calls are the argument lists the fake was run with, in order.
func (f fakeRun) calls(t *testing.T) [][]string {
	t.Helper()
	data, err := os.ReadFile(f.args)
	if os.IsNotExist(err) {
		return nil
	}
	if err != nil {
		t.Fatal(err)
	}
	var calls [][]string
	for line := range strings.Lines(string(data)) {
		var args []string
		if err := json.Unmarshal([]byte(strings.TrimSuffix(line, "\n")), &args); err != nil {
			t.Fatal(err)
		}
		calls = append(calls, args)
	}
	return calls
}

// event is an event's line, as strfry prints it, of a kind, its ID and author made from n, and made-up words for its
// content. Its signature isn't checked here.
func event(kind, n int, tags string) string {
	id := fmt.Sprintf("%064x", n)
	author := fmt.Sprintf("%064x", 1000+n)
	if tags == "" {
		tags = "[]"
	}
	return fmt.Sprintf(`{"id":"%s","pubkey":"%s","created_at":%d,"kind":%d,"tags":%s,`+
		`"content":"plinth vosk %d","sig":"%0128x"}`, id, author, 1_766_000_000+n, kind, tags, n, n)
}
