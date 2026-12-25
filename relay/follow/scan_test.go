package follow_test

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"testing"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// fakeScanFlag is the first argument of a fake scan, before the folder it reads its script from. The test binary is
// the fake: run with it, it acts as the scan command of a relay, and runs no test. Run with holderFlag, it holds a
// fake scan's output open.
const (
	fakeScanFlag = "--fake-scan="
	holderFlag   = "--fake-scan-holder="
)

func TestMain(m *testing.M) {
	if len(os.Args) > 1 && strings.HasPrefix(os.Args[1], fakeScanFlag) {
		os.Exit(fakeScan(strings.TrimPrefix(os.Args[1], fakeScanFlag)))
	}
	if len(os.Args) > 1 && strings.HasPrefix(os.Args[1], holderFlag) {
		os.Exit(holdOutput(strings.TrimPrefix(os.Args[1], holderFlag)))
	}
	os.Exit(m.Run())
}

// fakeScan is a relay's scan command, as the test binary plays it, scripted by the files in folder. It records the
// arguments it was given, in args.json, its environment, in env.json, and the folder it runs in, in dir.json. When
// folder holds release, it starts a holder of its output (holdOutput), as a wrapper script that runs the relay's scan
// without exec leaves one. Then, when folder holds events.json, it prints the events stored there that its last
// argument, a filter, matches, one JSON line each, as followtest's Source reads them: newest first, as many as the
// filter's limit keeps; or else it prints out as it is. Then it waits to be killed when folder holds hang, and exits
// with the status exit gives, or 0.
func fakeScan(folder string) int {
	record := func(name string, value any) {
		written, _ := json.Marshal(value)
		_ = os.WriteFile(filepath.Join(folder, name), written, 0o600)
	}
	record("args.json", os.Args[1:])
	record("env.json", os.Environ())
	if dir, err := os.Getwd(); err == nil {
		record("dir.json", []string{dir})
	}
	if _, err := os.Stat(filepath.Join(folder, "release")); err == nil {
		self, err := os.Executable()
		if err != nil {
			return 8
		}
		holder := exec.Command(self, holderFlag+folder)
		holder.Stdout = os.Stdout
		if holder.Start() != nil {
			return 8
		}
	}
	if stored, err := os.ReadFile(filepath.Join(folder, "events.json")); err == nil {
		var events []nostr.Event
		filter, err := nostr.ParseFilter([]byte(os.Args[len(os.Args)-1]))
		if json.Unmarshal(stored, &events) != nil || err != nil {
			return 9
		}
		source := followtest.NewSource()
		source.Store(events...)
		read, _ := source.Events(context.Background(), filter, false)
		for e := range read {
			line, _ := e.MarshalJSON()
			_, _ = os.Stdout.Write(append(line, '\n'))
		}
	} else if out, err := os.ReadFile(filepath.Join(folder, "out")); err == nil {
		_, _ = os.Stdout.Write(out)
	}
	if _, err := os.Stat(filepath.Join(folder, "hang")); err == nil {
		killed := make(chan os.Signal, 1)
		signal.Notify(killed, syscall.SIGTERM)
		<-killed
	}
	if status, err := os.ReadFile(filepath.Join(folder, "exit")); err == nil && len(status) == 1 {
		return int(status[0] - '0')
	}
	return 0
}

// holdOutput is a process a fake scan started, which holds the scan's output open, writing nothing, until the pipe
// release in folder has no writer left: once the test that made it ends, whether or not the scan was killed.
func holdOutput(folder string) int {
	release, err := os.Open(filepath.Join(folder, "release"))
	if err != nil {
		return 9
	}
	_, _ = io.Copy(io.Discard, release)
	return 0
}

// fakeScanScript is a fake scan's script: the files fakeScan reads, by name, written into a new folder.
type fakeScanScript map[string]string

// scanSource writes script into a new folder and makes a scan source of the test binary as a fake scan reading it,
// with the arguments given before the filter, and opts; a MaxLine of zero means a mebibyte. It gives the source and
// the folder.
func scanSource(t *testing.T, script fakeScanScript, args []string, opts follow.ScanOptions) (*follow.ScanSource,
	string) {
	t.Helper()
	folder := t.TempDir()
	for name, contents := range script {
		if err := os.WriteFile(filepath.Join(folder, name), []byte(contents), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	binary, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	if opts.MaxLine == 0 {
		opts.MaxLine = 1 << 20
	}
	source, err := follow.NewScanSource(append([]string{binary, fakeScanFlag + folder}, args...), opts)
	if err != nil {
		t.Fatal(err)
	}
	return source, folder
}

// recorded reads what a fake scan recorded in folder under name.
func recorded(t *testing.T, folder, name string) []string {
	t.Helper()
	written, err := os.ReadFile(filepath.Join(folder, name))
	if err != nil {
		t.Fatalf("the fake scan recorded no %s: %v", name, err)
	}
	var values []string
	if err := json.Unmarshal(written, &values); err != nil {
		t.Fatal(err)
	}
	return values
}

// printed is events as a scan prints them, one JSON line each.
func printed(events ...nostr.Event) string {
	var out strings.Builder
	for _, e := range events {
		line, _ := e.MarshalJSON()
		out.Write(append(line, '\n'))
	}
	return out.String()
}

// storedFile is events as a fake scan's events.json.
func storedFile(events ...nostr.Event) string {
	written, _ := json.Marshal(events)
	return string(written)
}

func TestAScanRunsItsCommandWithTheFilterAsOneArgumentAndNoShell(t *testing.T) {
	source, folder := scanSource(t, fakeScanScript{"out": printed(event(2, note, 2), event(1, note, 1))},
		[]string{"--config=relay.conf", "scan"}, follow.ScanOptions{})
	until, limit := int64(100), int64(5)
	// A shell would run the touch, which names the file by its whole path, wherever the command runs.
	probe := "$(touch " + filepath.Join(folder, "owned") + "); `x` | y > z"
	filter := nostr.Filter{Kinds: []nostr.Kind{note}, Tags: map[string][]string{"t": {probe}}, Until: &until,
		Limit: &limit}
	events, err := source.Events(t.Context(), filter, false)
	if err != nil {
		t.Fatal(err)
	}
	if got := rangeAll(events); !slices.Equal(got.ids, []int{2, 1}) || got.err != nil {
		t.Errorf("gave %v and %v, want [2 1] and its end", got.ids, got.err)
	}
	written, _ := filter.MarshalJSON()
	want := []string{fakeScanFlag + folder, "--config=relay.conf", "scan", string(written)}
	if got := recorded(t, folder, "args.json"); !slices.Equal(got, want) {
		t.Errorf("the command was given\n%q\nwant\n%q", got, want)
	}
	if got := recorded(t, folder, "env.json"); len(got) != 0 {
		t.Errorf("the command inherited the environment %q, want none", got)
	}
	if _, err := os.Stat(filepath.Join(folder, "owned")); err == nil {
		t.Errorf("a shell read the filter")
	}
}

func TestAScanRunsItsCommandWithTheEnvironmentAndFolderGiven(t *testing.T) {
	folder := t.TempDir()
	source, scripted := scanSource(t, fakeScanScript{}, []string{"scan"},
		follow.ScanOptions{Env: []string{"LANG=C", "TZ=UTC"}, Dir: folder})
	events, err := source.Events(t.Context(), kinds(note), false)
	if err != nil {
		t.Fatal(err)
	}
	if got := rangeAll(events); got.err != nil {
		t.Fatal(got.err)
	}
	if got, want := recorded(t, scripted, "env.json"), []string{"LANG=C", "TZ=UTC"}; !slices.Equal(got, want) {
		t.Errorf("the command's environment is %q, want %q", got, want)
	}
	if got := recorded(t, scripted, "dir.json"); len(got) != 1 || !sameFolder(got[0], folder) {
		t.Errorf("the command ran in %q, want %q", got, folder)
	}
}

// sameFolder reports whether two paths name one folder, as a temporary folder may be reached through a link.
func sameFolder(a, b string) bool {
	aInfo, errA := os.Stat(a)
	bInfo, errB := os.Stat(b)
	return errA == nil && errB == nil && os.SameFile(aInfo, bInfo)
}

func TestAScanKeepsToWhatItsCommandPrints(t *testing.T) {
	two, three := int64(2), int64(3)
	long := event(3, note, 3)
	long.Content = strings.Repeat("x", 600)
	tests := []struct {
		name    string
		script  fakeScanScript
		ids     []string
		limit   *int64
		maxLine int
		want    []int
		wantErr error
	}{
		{name: "a read of IDs its limit can't cut comes in any order, as a relay may look them up by ID",
			script: fakeScanScript{"out": printed(event(1, note, 1), event(3, note, 3))},
			ids:    ids(1, 2, 3), limit: &three, want: []int{1, 3}},
		{name: "a read of IDs with no limit comes in any order too",
			script: fakeScanScript{"out": printed(event(1, note, 1), event(3, note, 3))},
			ids:    ids(1, 3), want: []int{1, 3}},
		{name: "a read of more IDs than its limit must come newest first, as the limit keeps the newest",
			script: fakeScanScript{"out": printed(event(1, note, 1), event(2, note, 2), event(3, note, 3))},
			ids:    ids(1, 2, 3), limit: &two, want: []int{1}, wantErr: follow.ErrScanOutput},
		{name: "it stops at the limit, as the command's newest come first",
			script: fakeScanScript{"out": printed(event(3, note, 3), event(2, note, 2), event(1, note, 1))},
			limit:  &two, want: []int{3, 2}},
		{name: "an event dated after the one before it ends the read, as the command must print the newest first",
			script: fakeScanScript{"out": printed(event(1, note, 1), event(2, note, 2), event(3, note, 3))},
			limit:  &two, want: []int{1}, wantErr: follow.ErrScanOutput},
		{name: "it ends a read with no limit too",
			script: fakeScanScript{"out": printed(event(2, note, 2), event(3, note, 3), event(1, note, 1))},
			want:   []int{2}, wantErr: follow.ErrScanOutput},
		{name: "the events of one second come in any order",
			script: fakeScanScript{"out": printed(event(2, note, 5), event(1, note, 5), event(3, note, 5))},
			want:   []int{2, 1, 3}},
		{name: "a line that isn't an event ends the read",
			script: fakeScanScript{"out": printed(event(1, note, 1)) + "not an event\n"},
			want:   []int{1}, wantErr: follow.ErrScanOutput},
		{name: "a line over the limit ends the read",
			script:  fakeScanScript{"out": printed(event(1, note, 1), long)},
			maxLine: 500, want: []int{1}, wantErr: follow.ErrScanOutput},
		{name: "a line as long as the limit is read",
			script:  fakeScanScript{"out": printed(event(1, note, 1))},
			maxLine: len(printed(event(1, note, 1))) - 1, want: []int{1}},
		{name: "a command that fails ends the read with its status",
			script: fakeScanScript{"out": printed(event(1, note, 1)), "exit": "3"},
			want:   []int{1}, wantErr: follow.ErrScanFailed},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			source, _ := scanSource(t, test.script, []string{"scan"}, follow.ScanOptions{MaxLine: test.maxLine})
			events, err := source.Events(t.Context(), nostr.Filter{IDs: test.ids, Kinds: []nostr.Kind{note},
				Limit: test.limit}, false)
			if err != nil {
				t.Fatal(err)
			}
			got := rangeAll(events)
			if !slices.Equal(got.ids, test.want) || test.wantErr == nil && got.err != nil ||
				test.wantErr != nil && !errors.Is(got.err, test.wantErr) {
				t.Errorf("gave %v and %v, want %v and %v", got.ids, got.err, test.want, test.wantErr)
			}
		})
	}
}

func TestAScanEndsWhenItsContextDoes(t *testing.T) {
	for _, test := range []struct {
		name string
		held bool // whether a process the command started still holds its output once the command is killed
	}{
		{name: "its command alone holds its output"},
		{name: "a process its command started still holds its output", held: true},
	} {
		t.Run(test.name, func(t *testing.T) {
			source, folder := scanSource(t, fakeScanScript{"out": printed(event(1, note, 1)), "hang": ""},
				[]string{"scan"}, follow.ScanOptions{})
			if test.held {
				release := filepath.Join(folder, "release")
				if err := syscall.Mkfifo(release, 0o600); err != nil {
					t.Fatal(err)
				}
				// The test holds the pipe's writing end until it ends, and the holder the scan's output till then.
				writer, err := os.OpenFile(release, os.O_RDWR, 0)
				if err != nil {
					t.Fatal(err)
				}
				t.Cleanup(func() { _ = writer.Close() })
			}
			ctx, cancel := context.WithCancel(t.Context())
			defer cancel()
			events, err := source.Events(ctx, kinds(note), false)
			if err != nil {
				t.Fatal(err)
			}
			for e, err := range events {
				if err != nil {
					if !errors.Is(err, context.Canceled) {
						t.Errorf("a scan whose context ended ended with %v, want context.Canceled", err)
					}
					return
				}
				if e.ID != event(1, 0, 0).ID {
					t.Errorf("gave %v, want 1", numbers([]string{e.ID}))
				}
				cancel()
			}
			t.Errorf("a scan whose context ended gave no error")
		})
	}
}

func TestAScanReadsStoredEventsOnly(t *testing.T) {
	source, _ := scanSource(t, fakeScanScript{}, []string{"scan"}, follow.ScanOptions{})
	if _, err := source.Events(t.Context(), kinds(note), true); !errors.Is(err, follow.ErrScanLive) {
		t.Errorf("a live read returned %v, want ErrScanLive", err)
	}
}

func TestNewScanSourceRefusesACommandItWouldntRun(t *testing.T) {
	for name, test := range map[string]struct {
		command []string
		maxLine int
	}{
		"no command":                  {nil, 1024},
		"a binary on a relative path": {[]string{"bin/scan", "scan"}, 1024},
		"a bare name":                 {[]string{"scan"}, 1024},
		"no line limit":               {[]string{"/usr/local/bin/scan", "scan"}, 0},
	} {
		if _, err := follow.NewScanSource(test.command, follow.ScanOptions{MaxLine: test.maxLine}); !errors.Is(err,
			follow.ErrOptions) {
			t.Errorf("%s: NewScanSource returned %v, want ErrOptions", name, err)
		}
	}
}

func TestAFollowerBackfillsFromAScanThenReadsLiveFromASocket(t *testing.T) {
	scan, _ := scanSource(t, fakeScanScript{"events.json": storedFile(event(1, note, at(-300)),
		event(2, note, at(-200)), event(3, note, at(-100)), event(9, giftWrap, at(-150)))}, []string{"scan"},
		follow.ScanOptions{})
	live := fake()
	relay := newFakeRelay(t, live)
	r := run(t, newSocket(t, relay.url), kinds(note), follow.Options{Stored: scan, Page: 2, Window: 2})
	r.waitFor(t, follow.Live)
	live.Publish(event(4, note, at(0)), event(10, giftWrap, at(0)), event(5, note, at(1)))
	r.expect(t, 3, 2, 1, 4, 5)
	r.stop(t)
	for _, message := range relay.messages() {
		if strings.HasPrefix(message, `["REQ"`) && !strings.Contains(message, `"limit":0`) {
			t.Errorf("the relay was asked for stored events: %s", message)
		}
	}
}
