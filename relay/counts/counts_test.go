package counts_test

import (
	"context"
	"errors"
	"fmt"
	"regexp"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/counts"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// watchedClock is a manual clock that says each time the counts start to wait on it, so a test moves it on only
// once they wait.
type watchedClock struct {
	*testkit.ManualClock
	waits chan time.Duration
}

func newWatchedClock() watchedClock {
	return watchedClock{testkit.NewManualClock(time.Date(2026, 12, 23, 9, 0, 0, 0, time.UTC)), make(chan time.Duration, 8)}
}

func (c watchedClock) After(d time.Duration) <-chan time.Time {
	fire := c.ManualClock.After(d)
	c.waits <- d
	return fire
}

// run starts the counts' hours on a watched clock, writing each line to the channel it returns, and stops them when
// the test ends. It returns once the counts wait for their first hour.
func run(t *testing.T, label string, names []string) (*counts.Counts, watchedClock, chan string) {
	t.Helper()
	clock := newWatchedClock()
	lines := make(chan string, 8)
	c, err := counts.New(label, names, clock, func(line string) { lines <- line })
	if err != nil {
		t.Fatal(err)
	}
	ctx, stop := context.WithCancel(context.Background())
	stopped := make(chan struct{})
	go func() {
		defer close(stopped)
		c.Run(ctx)
	}()
	t.Cleanup(func() {
		stop()
		<-stopped
	})
	if wait := <-clock.waits; wait != time.Hour {
		t.Fatalf("the counts wait %v for their first line, want an hour", wait)
	}
	return c, clock, lines
}

// noLine checks that the counts have written nothing. It's sure: they write only as the clock reaches an hour, and
// the clock moves only when the test moves it.
func noLine(t *testing.T, lines chan string, when string) {
	t.Helper()
	select {
	case line := <-lines:
		t.Errorf("%s, the counts wrote %q", when, line)
	default:
	}
}

// The counts write one line an hour on the clock they're given: the label, the hour's length in seconds and each
// name's count, in the order the names were given; then they start again from zero.
func TestCountsWriteOneLineAnHour(t *testing.T) {
	c, clock, lines := run(t, "policy", []string{"accepted", "refused.kinds", "held"})
	c.Add("accepted", 2)
	c.Add("refused.kinds", 1)
	c.Add("accepted", 1)
	clock.Advance(59 * time.Minute)
	noLine(t, lines, "before the hour")

	clock.Advance(time.Minute)
	if got, want := <-lines, "policy seconds=3600 accepted=3 refused.kinds=1 held=0"; got != want {
		t.Errorf("the first hour's line is %q, want %q", got, want)
	}
	if wait := <-clock.waits; wait != time.Hour {
		t.Errorf("the counts wait %v for the next line, want an hour", wait)
	}
	c.Add("held", 4)
	clock.Advance(time.Hour)
	if got, want := <-lines, "policy seconds=3600 accepted=0 refused.kinds=0 held=4"; got != want {
		t.Errorf("the second hour's line is %q, want %q", got, want)
	}
	<-clock.waits
	clock.Advance(time.Hour)
	if got, want := <-lines, "policy seconds=3600 accepted=0 refused.kinds=0 held=0"; got != want {
		t.Errorf("a quiet hour's line is %q, want %q", got, want)
	}
}

// After a stall of more than an hour, such as a process stopped for three hours or for two and a half, the counts
// write one line for all the time they missed, which gives its real length, and then wait a whole hour from there:
// a line for the moments between catching up could tell when one person acted.
func TestCountsFoldMissedHoursIntoOneLine(t *testing.T) {
	tests := []struct {
		name  string
		stall time.Duration
		want  string
	}{
		{"three whole hours", 3 * time.Hour, "policy seconds=10800 accepted=5 held=0"},
		{"two and a half hours", 150 * time.Minute, "policy seconds=9000 accepted=5 held=0"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c, clock, lines := run(t, "policy", []string{"accepted", "held"})
			c.Add("accepted", 5)
			clock.Advance(test.stall)
			if got := <-lines; got != test.want {
				t.Errorf("the line after the stall is %q, want %q", got, test.want)
			}
			if wait := <-clock.waits; wait != time.Hour {
				t.Fatalf("after the stall the counts wait %v for the next line, want an hour", wait)
			}
			noLine(t, lines, "after the line for the missed time")

			c.Add("held", 1)
			clock.Advance(time.Hour)
			if got, want := <-lines, "policy seconds=3600 accepted=0 held=1"; got != want {
				t.Errorf("the next hour's line is %q, want %q", got, want)
			}
		})
	}
}

// A write that blocks folds into the next line: the counts added while it blocks reach that line, and the line
// still covers the whole hour from the moment the last one was taken.
func TestCountsFoldABlockedWriteIntoTheNextLine(t *testing.T) {
	clock := newWatchedClock()
	lines := make(chan string, 8)
	blocked := make(chan struct{})
	release := make(chan struct{})
	first := true
	c, err := counts.New("policy", []string{"accepted"}, clock, func(line string) {
		if first {
			first = false
			close(blocked)
			<-release
		}
		lines <- line
	})
	if err != nil {
		t.Fatal(err)
	}
	ctx, stop := context.WithCancel(context.Background())
	stopped := make(chan struct{})
	go func() {
		defer close(stopped)
		c.Run(ctx)
	}()
	t.Cleanup(func() {
		stop()
		<-stopped
	})
	<-clock.waits
	c.Add("accepted", 1)
	clock.Advance(time.Hour)
	<-blocked
	c.Add("accepted", 2)
	clock.Advance(20 * time.Minute)
	close(release)
	if got, want := <-lines, "policy seconds=3600 accepted=1"; got != want {
		t.Errorf("the line taken before the write blocked is %q, want %q", got, want)
	}
	if wait := <-clock.waits; wait != 40*time.Minute {
		t.Fatalf("after a write that blocked 20 minutes the counts wait %v, want the hour's other 40 minutes", wait)
	}
	clock.Advance(40 * time.Minute)
	if got, want := <-lines, "policy seconds=3600 accepted=2"; got != want {
		t.Errorf("the line after the blocked write is %q, want %q", got, want)
	}
}

// The hour the counts stop in isn't written: a line for less than an hour could tell when one person acted.
func TestCountsDropThePartHourTheyStopIn(t *testing.T) {
	clock := newWatchedClock()
	lines := make(chan string, 8)
	c, err := counts.New("gate", []string{"sockets"}, clock, func(line string) { lines <- line })
	if err != nil {
		t.Fatal(err)
	}
	ctx, stop := context.WithCancel(context.Background())
	stopped := make(chan struct{})
	go func() {
		defer close(stopped)
		c.Run(ctx)
	}()
	<-clock.waits
	c.Add("sockets", 1)
	clock.Advance(10 * time.Minute)
	stop()
	<-stopped
	noLine(t, lines, "after stopping")
}

// Counts from many goroutines at once all reach the hour's line.
func TestCountsAddFromManyGoroutines(t *testing.T) {
	c, clock, lines := run(t, "search", []string{"queries", "refused"})
	var adding sync.WaitGroup
	for range 32 {
		adding.Go(func() {
			for range 100 {
				c.Add("queries", 1)
				c.Add("refused", 2)
			}
		})
	}
	adding.Wait()
	clock.Advance(time.Hour)
	if got, want := <-lines, "search seconds=3600 queries=3200 refused=6400"; got != want {
		t.Errorf("the line is %q, want %q", got, want)
	}
}

// Every line holds the label, then name=number pairs and nothing else, so no text can enter it.
func TestCountsLinesHoldOnlyNamesAndNumbers(t *testing.T) {
	names := []string{"a", "accepted", "refused.public-listings.geochain", "held_new-key", "e2"}
	c, clock, lines := run(t, "relay-policy", names)
	for index, name := range names {
		c.Add(name, index*7)
	}
	clock.Advance(time.Hour)
	line := <-lines
	shape := regexp.MustCompile(`^relay-policy seconds=[0-9]+( [a-z][a-z0-9._-]*=[0-9]+){5}$`)
	if !shape.MatchString(line) {
		t.Errorf("the line %q isn't the label and name=number pairs", line)
	}
}

// New refuses a label or name that isn't a word of lower-case letters and digits joined by dots, hyphens or
// underscores, of at most 48 characters: so a key, an address or an event's text can't be one. It refuses a name
// given twice, the name the line gives the hour's length, no names, more than 64 and no writer.
func TestNewRefuses(t *testing.T) {
	many := make([]string, 65)
	for index := range many {
		many[index] = fmt.Sprintf("n%d", index)
	}
	write := func(string) {}
	tests := []struct {
		name  string
		label string
		names []string
		write func(string)
		want  error
	}{
		{"an empty name", "policy", []string{""}, write, counts.ErrName},
		{"upper case", "policy", []string{"Accepted"}, write, counts.ErrName},
		{"a space", "policy", []string{"refused kinds"}, write, counts.ErrName},
		{"an equals sign", "policy", []string{"a=1"}, write, counts.ErrName},
		{"a colon", "policy", []string{"refused:kinds"}, write, counts.ErrName},
		{"a new line", "policy", []string{"held\nheld=9"}, write, counts.ErrName},
		{"a digit first", "policy", []string{"1059"}, write, counts.ErrName},
		{"a dot at the end", "policy", []string{"refused."}, write, counts.ErrName},
		{"two dots together", "policy", []string{"refused..kinds"}, write, counts.ErrName},
		{"a letter outside ASCII", "policy", []string{"refusé"}, write, counts.ErrName},
		{"a key's length", "policy", []string{"a" + strings.Repeat("0", 63)}, write, counts.ErrName},
		{"the hour's length", "policy", []string{"seconds"}, write, counts.ErrName},
		{"a label that isn't a word", "the policy", []string{"accepted"}, write, counts.ErrName},
		{"a name twice", "policy", []string{"accepted", "held", "accepted"}, write, counts.ErrTwice},
		{"no names", "policy", nil, write, counts.ErrNames},
		{"more than 64 names", "policy", many, write, counts.ErrNames},
		{"no writer", "policy", []string{"accepted"}, nil, counts.ErrWriter},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, err := counts.New(test.label, test.names, newWatchedClock(), test.write); !errors.Is(err, test.want) {
				t.Errorf("New gave %v, want %v", err, test.want)
			}
		})
	}
	if _, err := counts.New("policy", many[:64], newWatchedClock(), write); err != nil {
		t.Errorf("New refused 64 names: %v", err)
	}
	if _, err := counts.New("policy", []string{"a" + strings.Repeat("0", 47)}, newWatchedClock(), write); err != nil {
		t.Errorf("New refused a name of 48 characters: %v", err)
	}
}

// IsName says which names New takes, so a program that makes names, such as one for each of its rules, keeps those
// New would refuse out before it asks.
func TestIsNameSaysWhichNamesNewTakes(t *testing.T) {
	tests := []struct {
		name string
		want bool
	}{
		{"accepted", true},
		{"refused.kinds", true},
		{"refused.dates.wraps", true},
		{"refused.rate-network", true},
		{"refused.rate_network", true},
		{"a" + strings.Repeat("0", 47), true},
		{"", false},
		{"Accepted", false},
		{"refused kinds", false},
		{"1059", false},
		{"refused.", false},
		{"refused..kinds", false},
		{"refused.-kinds", false},
		{"refusé", false},
		{"a" + strings.Repeat("0", 48), false},
		{"seconds", false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := counts.IsName(test.name); got != test.want {
				t.Errorf("IsName gives %v, want %v", got, test.want)
			}
			_, err := counts.New("policy", []string{test.name}, newWatchedClock(), func(string) {})
			if taken := err == nil; taken != test.want {
				t.Errorf("New takes it: %v, want %v", taken, test.want)
			}
		})
	}
}

// Add panics on a name New wasn't given, and on a count below zero: a program's own mistakes, which counting under
// the name would let text into the line.
func TestAddPanicsOnAMistake(t *testing.T) {
	c, err := counts.New("policy", []string{"accepted"}, newWatchedClock(), func(string) {})
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		name  string
		count string
		n     int
	}{
		{"a name it wasn't given", "npub1abc", 1},
		{"a count below zero", "accepted", -1},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			defer func() {
				if recover() == nil {
					t.Errorf("Add(%q, %d) didn't panic", test.count, test.n)
				}
			}()
			c.Add(test.count, test.n)
		})
	}
}
