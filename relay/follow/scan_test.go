package follow_test

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"syscall"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// fakeScanFlag is the first argument of a fake scan, before the folder it reads its script from. The test binary is
// the fake: run with it, it acts as the scan command of a relay, and runs no test. Run with holderFlag, it holds a
// fake scan's output open; and with fakeTestFlag, it's a test process that reads a fake scan and never stops it.
const (
	fakeScanFlag = "--fake-scan="
	holderFlag   = "--fake-scan-holder="
	fakeTestFlag = "--fake-scan-test="
)

func TestMain(m *testing.M) {
	for flag, plays := range map[string]func(folder string) int{fakeScanFlag: fakeScan, holderFlag: holdOutput,
		fakeTestFlag: fakeTest} {
		if len(os.Args) > 1 && strings.HasPrefix(os.Args[1], flag) {
			os.Exit(plays(strings.TrimPrefix(os.Args[1], flag)))
		}
	}
	os.Exit(m.Run())
}

// fakeScan is a relay's scan command, as the test binary plays it, scripted by the files in folder. It records the
// arguments it was given, in args.json, its environment, in env.json, and the folder it runs in, in dir.json. When
// folder holds release, it starts a holder of its output (holdOutput), as a wrapper script that runs the relay's scan
// without exec leaves one, records its process ID in holder.json, and holds the writing end of the pipe lifeline in
// folder with it, each until it exits, so a test that holds the reading end sees when both have; it starts none, and
// ends at once, when no test holds that end, as when its test ended before it got there. Then, when folder holds
// events.json, it prints the events stored there that its last argument, a filter, matches, one JSON line each, as
// followtest's Source reads them: newest first, as many as the filter's limit keeps; or else it prints out as it is.
// Then, when folder holds the pipe hang, it waits on it as the holder waits on release (waitOnPipe), until it's killed
// or the test that made hang ends, so it never outlives the test either. It exits with the status exit gives, or 0.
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
		// Opened without waiting for a reader, as a plain open does, for ever once no test is left to be one.
		lifeline, err := os.OpenFile(filepath.Join(folder, "lifeline"), os.O_WRONLY|syscall.O_NONBLOCK, 0)
		if errors.Is(err, syscall.ENXIO) {
			return 0
		}
		if err != nil {
			return 8
		}
		defer lifeline.Close()
		holder := exec.Command(self, holderFlag+folder)
		holder.Stdout = os.Stdout
		holder.ExtraFiles = []*os.File{lifeline}
		if holder.Start() != nil {
			return 8
		}
		record("holder.json", []string{strconv.Itoa(holder.Process.Pid)})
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
	if info, err := os.Stat(filepath.Join(folder, "hang")); err == nil {
		if info.Mode()&os.ModeNamedPipe == 0 || waitOnPipe(filepath.Join(folder, "hang")) != nil {
			return 9
		}
	}
	if status, err := os.ReadFile(filepath.Join(folder, "exit")); err == nil && len(status) == 1 {
		return int(status[0] - '0')
	}
	return 0
}

// holdOutput is a process a fake scan started, which holds the scan's output open, writing nothing, while it waits on
// the pipe release in folder (waitOnPipe). Whether or not the scan was killed, it never outlives the test.
func holdOutput(folder string) int {
	if waitOnPipe(filepath.Join(folder, "release")) != nil {
		return 9
	}
	return 0
}

// fakeTest is a test process that never stops the scan it reads: it holds the writing ends of the pipes hang and
// release in folder, as a test does, reads a fake scan there through a scan source, and prints a line for each event
// the scan gives.
func fakeTest(folder string) int {
	for _, pipe := range []string{"hang", "release"} {
		writer, err := os.OpenFile(filepath.Join(folder, pipe), os.O_RDWR, 0)
		if err != nil {
			return 8
		}
		defer writer.Close()
	}
	self, err := os.Executable()
	if err != nil {
		return 8
	}
	source, err := follow.NewScanSource([]string{self, fakeScanFlag + folder}, follow.ScanOptions{MaxLine: 1 << 20})
	if err != nil {
		return 8
	}
	events, err := source.Events(context.Background(), kinds(note), false)
	if err != nil {
		return 8
	}
	for _, err := range events {
		if err != nil {
			return 9
		}
		_, _ = os.Stdout.WriteString("an event\n")
	}
	return 0
}

// waitOnPipe waits while the pipe at path has a writer: it reads the pipe until the test that made it closes its
// writing end, or ends at once when none is left as it opens the pipe, as when the test ended before it got there,
// however it ended, since the kernel closes a dead process's files.
func waitOnPipe(path string) error {
	fd, err := openToRead(path)
	if err != nil {
		return err
	}
	defer syscall.Close(fd)
	return readToEnd(fd)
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
			source, folder := scanSource(t, fakeScanScript{"out": printed(event(1, note, 1))}, []string{"scan"},
				follow.ScanOptions{})
			// The test holds hang's writing end until it ends, and the scan waits on hang till it's killed.
			hang := openPipe(t, folder, "hang")
			t.Cleanup(func() { _ = hang.Close() })
			if test.held {
				holderEnded := watchHolder(t, folder)
				// The test holds the pipe's writing end until it ends, and the holder the scan's output till then.
				writer := openPipe(t, folder, "release")
				t.Cleanup(func() {
					_ = writer.Close()
					holderEnded()
				})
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

// holderLimit is how long a test waits for a fake scan, or its holder, to do what it waits for, at most: far longer
// than it takes, so only one that never does it reaches it.
const holderLimit = 10 * time.Second

func TestAFakeScanAndItsHolderEndWithTheTestThatMadeThem(t *testing.T) {
	for _, fake := range []struct {
		name string // the process that waits on a pipe its test holds
		flag string // the flag the test binary plays it with
		pipe string // the pipe in its folder it waits on
	}{
		{name: "a holder", flag: holderFlag, pipe: "release"},
		{name: "a scan that hangs", flag: fakeScanFlag, pipe: "hang"},
	} {
		t.Run(fake.name+" with no writer left ends at once, as when its test ended before it opened the pipe",
			func(t *testing.T) {
				folder := t.TempDir()
				if err := syscall.Mkfifo(filepath.Join(folder, fake.pipe), 0o600); err != nil {
					t.Fatal(err)
				}
				expectEnds(t, startFake(t, fake.flag, folder))
			})
		t.Run(fake.name+" reads the pipe while its test holds the writing end, and ends once that closes",
			func(t *testing.T) {
				folder := t.TempDir()
				writer := openPipe(t, folder, fake.pipe)
				process := startFake(t, fake.flag, folder)
				// More than a pipe buffers, so the write ends only once the process has read most of it.
				written := make(chan error, 1)
				go func() {
					_, err := writer.Write(make([]byte, 1<<20))
					written <- err
				}()
				select {
				case err := <-written:
					if err != nil {
						t.Fatalf("writing to the pipe: %v", err)
					}
				case <-time.After(holderLimit):
					_ = writer.Close()
					_ = process.Process.Kill()
					_ = process.Wait()
					t.Fatalf("it didn't read the pipe while it had a writer")
				}
				_ = writer.Close()
				expectEnds(t, process)
			})
	}
	t.Run("a scan that starts a holder ends at once with no test left, as when its test ended before it got there",
		func(t *testing.T) {
			folder := t.TempDir()
			for _, pipe := range []string{"release", "lifeline"} {
				if err := syscall.Mkfifo(filepath.Join(folder, pipe), 0o600); err != nil {
					t.Fatal(err)
				}
			}
			expectEnds(t, startFake(t, fakeScanFlag, folder))
		})
}

// TestAFakeScanAndItsHolderEndWhenTheirTestsProcessIsKilled: a test process killed while its scan runs, as an
// interrupted run or a timeout ends one, runs none of its cleanups; the scan and the holder end all the same, as the
// kernel closes the pipes it held.
func TestAFakeScanAndItsHolderEndWhenTheirTestsProcessIsKilled(t *testing.T) {
	folder := testkit.TempDir(t, map[string]string{"out": printed(event(1, note, 1))})
	for _, pipe := range []string{"hang", "release"} {
		if err := syscall.Mkfifo(filepath.Join(folder, pipe), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	haveEnded := watchLifeline(t, folder)
	self, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	test := exec.Command(self, fakeTestFlag+folder)
	test.SysProcAttr = &syscall.SysProcAttr{Setpgid: true} // so what it leaves behind can be killed too
	out, err := test.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	if err := test.Start(); err != nil {
		t.Fatal(err)
	}
	killAll := func() { _ = syscall.Kill(-test.Process.Pid, syscall.SIGKILL) }
	// The scan starts its holder before it prints an event.
	if _, err := bufio.NewReader(out).ReadString('\n'); err != nil {
		killAll()
		t.Fatalf("the test process read no event of its scan: %v, %v", err, test.Wait())
	}
	_ = test.Process.Kill()
	_ = test.Wait()
	if !haveEnded() {
		killAll()
		t.Errorf("a fake scan or its holder was still running %v after its test's process was killed", holderLimit)
	}
}

// openPipe makes the pipe name in folder and opens it to read and write, so the open waits for no other end: the
// writing end a test holds for as long as a fake scan there waits on hang, or its holder holds the scan's output.
func openPipe(t *testing.T, folder, name string) *os.File {
	t.Helper()
	pipe := filepath.Join(folder, name)
	if err := syscall.Mkfifo(pipe, 0o600); err != nil {
		t.Fatal(err)
	}
	writer, err := os.OpenFile(pipe, os.O_RDWR, 0)
	if err != nil {
		t.Fatal(err)
	}
	return writer
}

// startFake starts the test binary as the process flag plays, reading folder, as a process of its own.
func startFake(t *testing.T, flag, folder string) *exec.Cmd {
	t.Helper()
	self, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	process := exec.Command(self, flag+folder)
	if err := process.Start(); err != nil {
		t.Fatal(err)
	}
	return process
}

// expectEnds waits for process to exit, as it does with no writer left on the pipe it waits on, and kills it and
// fails the test when it hasn't within holderLimit, or exits with a failure.
func expectEnds(t *testing.T, process *exec.Cmd) {
	t.Helper()
	exited := make(chan error, 1)
	go func() { exited <- process.Wait() }()
	select {
	case err := <-exited:
		if err != nil {
			t.Errorf("it ended with %v, want status 0", err)
		}
	case <-time.After(holderLimit):
		_ = process.Process.Kill()
		<-exited
		t.Errorf("it was still running %v after its pipe had no writer left", holderLimit)
	}
}

// watchLifeline makes the pipe lifeline in folder and opens it to read, before a fake scan there starts its holder,
// as the two of them hold its writing end until each exits. The function it gives, called once the pipes they wait on
// have no writer left, waits for both to exit, and reports whether they did within holderLimit.
func watchLifeline(t *testing.T, folder string) func() bool {
	t.Helper()
	lifeline := filepath.Join(folder, "lifeline")
	if err := syscall.Mkfifo(lifeline, 0o600); err != nil {
		t.Fatal(err)
	}
	fd, err := openToRead(lifeline)
	if err != nil {
		t.Fatal(err)
	}
	return func() bool {
		ended := make(chan error, 1)
		go func() {
			ended <- readToEnd(fd)
			_ = syscall.Close(fd)
		}()
		select {
		case <-ended:
			return true
		case <-time.After(holderLimit):
			return false
		}
	}
}

// watchHolder watches the lifeline of the fake scan in folder (watchLifeline). The function it gives, called once the
// test has closed the writing end of release and the scan was killed, waits for its holder to exit, and kills it and
// fails the test when it hasn't within holderLimit, so no run of a test, passing or failing, leaves a holder behind.
func watchHolder(t *testing.T, folder string) func() {
	t.Helper()
	hasEnded := watchLifeline(t, folder)
	return func() {
		t.Helper()
		if hasEnded() {
			return
		}
		// The holder still holds the lifeline, so the recorded process is it.
		if pid, err := strconv.Atoi(recorded(t, folder, "holder.json")[0]); err == nil {
			_ = syscall.Kill(pid, syscall.SIGKILL)
		}
		t.Errorf("the fake scan's holder was still running %v after its test closed the pipe", holderLimit)
	}
}

// openToRead opens the pipe at path to read without waiting for a writer, as a plain open of a pipe does, then makes
// its reads wait for one: Go doesn't poll a pipe on every system, so a read of a pipe left non-blocking would end at
// once.
func openToRead(path string) (int, error) {
	fd, err := syscall.Open(path, syscall.O_RDONLY|syscall.O_NONBLOCK|syscall.O_CLOEXEC, 0)
	if err != nil {
		return -1, err
	}
	if err := syscall.SetNonblock(fd, false); err != nil {
		_ = syscall.Close(fd)
		return -1, err
	}
	return fd, nil
}

// readToEnd reads the pipe fd until it has no writer left, and gives the error that ends the read sooner, if any.
func readToEnd(fd int) error {
	buffer := make([]byte, 64<<10)
	for {
		n, err := syscall.Read(fd, buffer)
		switch {
		case errors.Is(err, syscall.EINTR):
		case err != nil:
			return err
		case n == 0:
			return nil
		}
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
