package monitor_test

import (
	"context"
	"errors"
	"reflect"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/monitor"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// The tests' interval between rounds, and the time limit of one check or one notification.
const (
	every     = 5 * time.Minute
	timeLimit = 30 * time.Second
)

// start is the time on the tests' clocks when a test begins.
func start() time.Time {
	return time.Date(2026, 12, 24, 9, 0, 0, 0, time.UTC)
}

// clock is a manual clock that reports each wait it's asked for, once the wait's timer is set, so a test moves the
// clock on only when the code under test is waiting on it.
type clock struct {
	*testkit.ManualClock
	waits chan time.Duration
}

// newClock makes a clock that shows start until the test moves it.
func newClock() clock {
	return clock{ManualClock: testkit.NewManualClock(start()), waits: make(chan time.Duration, 256)}
}

// After sets a timer for d on the manual clock, then reports d.
func (c clock) After(d time.Duration) <-chan time.Time {
	fire := c.ManualClock.After(d)
	c.waits <- d
	return fire
}

// awaitWait takes the clock's waits until one of d: for a monitor, the wait for its next round, which it sets once a
// round has ended.
func (c clock) awaitWait(d time.Duration) {
	for got := <-c.waits; got != d; got = <-c.waits {
	}
}

// notifier is a Notifier that records what it's told, and fails the calls a test scripts.
type notifier struct {
	lock   sync.Mutex
	told   [][]monitor.Alert
	fail   []bool // whether each call fails, in order; calls past its end succeed
	called int
}

// Notify records alerts and fails when the test scripted this call to.
func (n *notifier) Notify(ctx context.Context, alerts []monitor.Alert) error {
	n.lock.Lock()
	defer n.lock.Unlock()
	call := n.called
	n.called++
	if call < len(n.fail) && n.fail[call] {
		return errors.New("the alert channel is down")
	}
	n.told = append(n.told, alerts)
	return nil
}

// alerts is what the notifier was told, call by call.
func (n *notifier) alerts() [][]monitor.Alert {
	n.lock.Lock()
	defer n.lock.Unlock()
	return n.told
}

// scripted is a canary that gives one scripted result for each round, and passes after the script ends.
func scripted(name string, results ...error) monitor.Canary {
	var lock sync.Mutex
	round := 0
	return monitor.Canary{Name: name, Check: func(context.Context) error {
		lock.Lock()
		defer lock.Unlock()
		round++
		if round <= len(results) {
			return results[round-1]
		}
		return nil
	}}
}

// down is a failing check's error, whose text is fixed words, as every canary's is.
var down = errors.New("the module didn't answer")

// run starts m on its own goroutine, and returns a function that stops it and waits until it has.
func run(t *testing.T, m *monitor.Monitor) func() {
	t.Helper()
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() { done <- m.Run(ctx) }()
	return func() {
		cancel()
		if err := <-done; !errors.Is(err, context.Canceled) {
			t.Errorf("Run ended with %v, want its context's end", err)
		}
	}
}

// newMonitor makes a monitor of canaries on c, which tells n.
func newMonitor(t *testing.T, c clock, n monitor.Notifier, canaries ...monitor.Canary) *monitor.Monitor {
	t.Helper()
	m, err := monitor.New(canaries, n, monitor.Options{Every: every, Timeout: timeLimit, Clock: c})
	if err != nil {
		t.Fatalf("New: %v", err)
	}
	return m
}

// at is the time of round n, counted from 1, on the tests' clocks.
func at(round int) time.Time {
	return start().Add(time.Duration(round-1) * every)
}

func TestAFlappingCanaryAlertsOncePerChangeOfState(t *testing.T) {
	c, told := newClock(), &notifier{}
	// Rounds 1 to 7: it passes, fails twice, passes, fails, then passes twice.
	flapping := scripted("relay.nip11", nil, down, down, nil, down, nil, nil)
	m := newMonitor(t, c, told, flapping)
	stop := run(t, m)
	for round := 1; round <= 7; round++ {
		c.awaitWait(every)
		if round < 7 {
			c.Advance(every)
		}
	}
	stop()

	want := [][]monitor.Alert{
		{{Canary: "relay.nip11", State: monitor.Failing, At: at(2), Cause: down.Error()}},
		{{Canary: "relay.nip11", State: monitor.Passing, At: at(4)}},
		{{Canary: "relay.nip11", State: monitor.Failing, At: at(5), Cause: down.Error()}},
		{{Canary: "relay.nip11", State: monitor.Passing, At: at(6)}},
	}
	if got := told.alerts(); !reflect.DeepEqual(got, want) {
		t.Errorf("told\n%v\nwant\n%v", got, want)
	}
}

func TestOneRoundsChangesGoInOneNotificationInTheCanariesOrder(t *testing.T) {
	c, told := newClock(), &notifier{}
	m := newMonitor(t, c, told,
		scripted("relay.accepted", down), scripted("gate.login"), scripted("blob.head", down))
	stop := run(t, m)
	c.awaitWait(every)
	stop()

	want := [][]monitor.Alert{{
		{Canary: "relay.accepted", State: monitor.Failing, At: at(1), Cause: down.Error()},
		{Canary: "blob.head", State: monitor.Failing, At: at(1), Cause: down.Error()},
	}}
	if got := told.alerts(); !reflect.DeepEqual(got, want) {
		t.Errorf("told\n%v\nwant\n%v", got, want)
	}
}

func TestAChangeTheNotifierMissedIsToldAtTheNextRound(t *testing.T) {
	tests := []struct {
		name    string
		results []error
		fail    []bool
		want    [][]monitor.Alert
	}{
		{"still failing", []error{down, down, down, down}, []bool{true},
			[][]monitor.Alert{{{Canary: "search.listing", State: monitor.Failing, At: at(1), Cause: down.Error()}}}},
		// It passed again before anyone heard it had failed, so there is nothing to tell.
		{"back before it was told", []error{down, nil, nil}, []bool{true}, nil},
		{"told twice after a miss", []error{down, down, nil}, []bool{true, false, true, false},
			[][]monitor.Alert{
				{{Canary: "search.listing", State: monitor.Failing, At: at(1), Cause: down.Error()}},
				{{Canary: "search.listing", State: monitor.Passing, At: at(3)}},
			}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c, told := newClock(), &notifier{fail: test.fail}
			m := newMonitor(t, c, told, scripted("search.listing", test.results...))
			stop := run(t, m)
			for round := 1; round <= 4; round++ {
				c.awaitWait(every)
				if round < 4 {
					c.Advance(every)
				}
			}
			stop()
			if got := told.alerts(); !reflect.DeepEqual(got, test.want) {
				t.Errorf("told\n%v\nwant\n%v", got, test.want)
			}
		})
	}
}

func TestACheckThatOutlastsItsTimeLimitFails(t *testing.T) {
	c, told := newClock(), &notifier{}
	stuck := monitor.Canary{Name: "push.hello", Check: func(ctx context.Context) error {
		<-ctx.Done()
		return ctx.Err()
	}}
	m := newMonitor(t, c, told, stuck)
	stop := run(t, m)
	c.awaitWait(timeLimit)
	c.Advance(timeLimit)
	c.awaitWait(every)
	stop()

	want := [][]monitor.Alert{
		{{Canary: "push.hello", State: monitor.Failing, At: at(1), Cause: monitor.ErrTimedOut.Error()}},
	}
	if got := told.alerts(); !reflect.DeepEqual(got, want) {
		t.Errorf("told\n%v\nwant\n%v", got, want)
	}
}

func TestNewRefusesAMonitorThatCantRun(t *testing.T) {
	ok := scripted("relay.nip11")
	tests := []struct {
		name     string
		canaries []monitor.Canary
		notifier monitor.Notifier
		options  monitor.Options
	}{
		{"no canary", nil, &notifier{}, monitor.Options{Every: every}},
		{"a canary with no name", []monitor.Canary{{Check: ok.Check}}, &notifier{}, monitor.Options{Every: every}},
		{"a canary with no check", []monitor.Canary{{Name: "relay.nip11"}}, &notifier{},
			monitor.Options{Every: every}},
		{"two canaries of one name", []monitor.Canary{ok, ok}, &notifier{}, monitor.Options{Every: every}},
		{"no notifier", []monitor.Canary{ok}, nil, monitor.Options{Every: every}},
		{"no interval", []monitor.Canary{ok}, &notifier{}, monitor.Options{}},
		{"a time limit below zero", []monitor.Canary{ok}, &notifier{},
			monitor.Options{Every: every, Timeout: -time.Second}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, err := monitor.New(test.canaries, test.notifier, test.options); !errors.Is(err, monitor.ErrOptions) {
				t.Errorf("got %v, want ErrOptions", err)
			}
		})
	}
}
