package testkit_test

import (
	"bytes"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"slices"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/testkit"
)

// start is the time the tests' clocks start at.
func start() time.Time {
	return time.Date(2026, 12, 23, 9, 0, 0, 0, time.UTC)
}

// fired takes what a timer's channel holds, without waiting.
func fired(timer <-chan time.Time) (time.Time, bool) {
	select {
	case at := <-timer:
		return at, true
	default:
		return time.Time{}, false
	}
}

// expectFired checks that a timer fired at its time, after start.
func expectFired(t *testing.T, name string, timer <-chan time.Time, after time.Duration) {
	t.Helper()
	at, didFire := fired(timer)
	if !didFire || !at.Equal(start().Add(after)) {
		t.Errorf("%s: fired %v at %v, want at %v", name, didFire, at.Sub(start()), after)
	}
}

// expectWaiting checks that a timer hasn't fired.
func expectWaiting(t *testing.T, name string, timer <-chan time.Time) {
	t.Helper()
	if at, didFire := fired(timer); didFire {
		t.Errorf("%s: fired at %v, before its time", name, at.Sub(start()))
	}
}

func TestAdvanceFiresDueTimersInOrder(t *testing.T) {
	clock := testkit.NewManualClock(start())
	late := clock.After(7 * time.Second)
	early := clock.After(3 * time.Second)
	alsoEarly := clock.After(3 * time.Second)
	onTheEnd := clock.After(10 * time.Second)
	later := clock.After(12 * time.Second)
	expectFired(t, "a timer of no time", clock.After(0), 0)
	expectFired(t, "a timer of less than no time", clock.After(-time.Second), 0)
	expectWaiting(t, "early, before the clock moves", early)

	clock.Advance(10 * time.Second)
	expectFired(t, "early", early, 3*time.Second)
	expectFired(t, "also early", alsoEarly, 3*time.Second)
	expectFired(t, "late", late, 7*time.Second)
	expectFired(t, "on the end", onTheEnd, 10*time.Second)
	expectWaiting(t, "later", later)
	if got := clock.Now(); !got.Equal(start().Add(10 * time.Second)) {
		t.Errorf("now %v, want 10s", got.Sub(start()))
	}

	counted := clock.After(5 * time.Second)
	clock.Advance(time.Second)
	expectWaiting(t, "counted from the new time", counted)
	clock.Advance(time.Second)
	expectFired(t, "later", later, 12*time.Second)
	clock.Advance(3 * time.Second)
	expectFired(t, "counted from the new time", counted, 15*time.Second)
}

func TestNowStaysUntilTheClockMoves(t *testing.T) {
	clock := testkit.NewManualClock(start())
	if !clock.Now().Equal(start()) || !clock.Now().Equal(start()) {
		t.Errorf("now %v, want the start", clock.Now())
	}
	clock.Advance(0)
	if !clock.Now().Equal(start()) {
		t.Errorf("moved on with no time: %v", clock.Now().Sub(start()))
	}
}

func TestTheClockNeverGoesBack(t *testing.T) {
	clock := testkit.NewManualClock(start())
	defer func() {
		if recover() == nil {
			t.Error("moved back without a panic")
		}
		if !clock.Now().Equal(start()) {
			t.Errorf("moved to %v", clock.Now().Sub(start()))
		}
	}()
	clock.Advance(-time.Nanosecond)
}

func TestTheClockAcrossGoroutines(t *testing.T) {
	const count = 8
	clock := testkit.NewManualClock(start())
	var made sync.WaitGroup
	advanced := make(chan struct{})
	results := make(chan time.Duration, count)
	for index := range count {
		made.Add(1)
		go func() {
			timer := clock.After(time.Duration(index+1) * time.Second)
			_ = clock.Now()
			made.Done()
			<-advanced
			if at, didFire := fired(timer); didFire {
				results <- at.Sub(start())
			} else {
				results <- -1
			}
		}()
	}
	made.Wait()
	clock.Advance(count * time.Second)
	close(advanced)
	var got []time.Duration
	for range count {
		got = append(got, <-results)
	}
	slices.Sort(got)
	want := []time.Duration{1 * time.Second, 2 * time.Second, 3 * time.Second, 4 * time.Second, 5 * time.Second,
		6 * time.Second, 7 * time.Second, 8 * time.Second}
	if !slices.Equal(got, want) {
		t.Errorf("got %v, want %v", got, want)
	}
}

// read takes n bytes from a reader.
func read(t *testing.T, r io.Reader, n int) []byte {
	t.Helper()
	data := make([]byte, n)
	if _, err := io.ReadFull(r, data); err != nil {
		t.Fatal(err)
	}
	return data
}

func TestRandom(t *testing.T) {
	// Go's own test vector for ChaCha8 (internal/chacha8rand): its seed, and its first two outputs,
	// 0xb773b6063d4616a5 and 0x1160af22a66abc3c, as little-endian bytes. THIRD-PARTY-NOTICES.md carries its notice.
	vector := []byte{0xa5, 0x16, 0x46, 0x3d, 0x06, 0xb6, 0x73, 0xb7, 0x3c, 0xbc, 0x6a, 0xa6, 0x22, 0xaf, 0x60, 0x11}
	if got := read(t, testkit.Random("ABCDEFGHIJKLMNOPQRSTUVWXYZ123456"), 16); !bytes.Equal(got, vector) {
		t.Errorf("got %x, want ChaCha8's %x", got, vector)
	}

	whole := read(t, testkit.Random("signer"), 64)
	pieces := testkit.Random("signer")
	again := append(read(t, pieces, 1), read(t, pieces, 63)...)
	if !bytes.Equal(whole, again) {
		t.Errorf("one seed gave two streams:\n%x\n%x", whole, again)
	}
	if other := read(t, testkit.Random("signes"), 64); bytes.Equal(whole, other) {
		t.Error("two seeds gave one stream")
	}
	if bytes.Equal(whole, make([]byte, 64)) {
		t.Error("gave only zeros")
	}

	defer func() {
		if recover() == nil {
			t.Error("took a seed longer than 32 bytes")
		}
	}()
	testkit.Random("ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567")
}

func TestTempDir(t *testing.T) {
	root := testkit.TempDir(t, map[string]string{
		"policy.json":      `{"v":1}`,
		"lists/moderators": "a\nb\n",
		"lists/deep/empty": "",
	})
	want := map[string]string{"policy.json": `{"v":1}`, "lists/moderators": "a\nb\n", "lists/deep/empty": ""}
	for name, contents := range want {
		got, err := os.ReadFile(filepath.Join(root, filepath.FromSlash(name)))
		if err != nil || string(got) != contents {
			t.Errorf("%s: got %q, %v, want %q", name, got, err, contents)
		}
	}
	if entries, err := os.ReadDir(root); err != nil || len(entries) != 2 {
		t.Errorf("the folder holds %d entries, %v, want 2", len(entries), err)
	}
}

// failures records how a test fails, in place of the test.
type failures struct {
	testing.TB
	messages []string
}

func (f *failures) Fatal(args ...any) {
	f.messages = append(f.messages, fmt.Sprint(args...))
}

func (f *failures) Fatalf(format string, args ...any) {
	f.messages = append(f.messages, fmt.Sprintf(format, args...))
}

func TestTempDirStaysInItsFolder(t *testing.T) {
	for _, name := range []string{"../outside", "lists/../../outside", "/srv/outside", "lists/", "lists//x", ".", ""} {
		t.Run(name, func(t *testing.T) {
			test := &failures{TB: t}
			root := testkit.TempDir(test, map[string]string{name: "x"})
			if len(test.messages) != 1 || root != "" {
				t.Errorf("got %q and failures %q, want one failure", root, test.messages)
			}
			if _, err := os.Stat(filepath.Join(filepath.Dir(t.TempDir()), "outside")); err == nil {
				t.Error("wrote outside the folder")
			}
		})
	}
}
