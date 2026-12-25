package monitor

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"slices"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/ws"
)

// Error is a refusal of the package's, or a way a canary fails that it names.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// What New refuses.
const (
	// ErrOptions is a monitor New can't make: no canaries, a canary with no name or no check, two canaries of one
	// name, no notifier, no interval between rounds, a time limit below zero, or no store of what it told.
	ErrOptions Error = "monitor: options out of range"
)

// The causes the monitor gives itself, in the fixed words alerts carry.
const (
	// ErrTimedOut is the cause of a check that fails once its time limit has passed, whatever error it returns: the
	// limit ended it. A check that passes, however late, passes.
	ErrTimedOut Error = "not done within the time limit"
)

// DefaultTimeout is how long one check, or one notification, may take when Options don't say.
const DefaultTimeout = 30 * time.Second

// Clock is the time a monitor stamps alerts with and waits by: package ws's clock, so one clock serves every service
// beside a relay. Several goroutines use it at once, so it must be safe for concurrent use.
type Clock = ws.Clock

// systemClock is the computer's own clock.
type systemClock struct{}

// Now is the computer's time.
func (systemClock) Now() time.Time { return time.Now() }

// After returns a channel that receives the time once d has passed.
func (systemClock) After(d time.Duration) <-chan time.Time { return time.After(d) }

// Canary is one check of one module of an instance, which a Monitor runs every round.
type Canary struct {
	// Name names the canary in alerts and logs, in fixed words: the module and what it checks, as "relay.nip11".
	// Each of a monitor's canaries has a name of its own.
	Name string
	// Check runs the canary once, and returns nil when the module did what it should, or why it didn't. The error's
	// text goes into alerts as it is, so it holds fixed words only: never a module's own text, a URL, a key or what
	// an event holds; this package's canaries keep to that. A Monitor runs each check on its own goroutine, within a
	// time limit that ends ctx.
	Check func(ctx context.Context) error
}

// State is whether a canary passes.
type State string

// The states of a canary.
const (
	// Passing is a canary whose last check passed. A monitor takes each canary as passing until a check fails.
	Passing State = "passing"
	// Failing is a canary whose last check failed.
	Failing State = "failing"
)

// Alert is one canary's change of state, as a monitor tells its Notifier.
type Alert struct {
	// Canary is the canary's name.
	Canary string `json:"canary"`
	// State is the canary's new state.
	State State `json:"state"`
	// At is when a round first saw the canary in its new state: the time that round began.
	At time.Time `json:"at"`
	// Cause is why the canary fails, as its last check's error says, or ErrTimedOut; empty while it passes.
	Cause string `json:"cause,omitempty"`
}

// String is the alert as a line for a person to read, with its time in UTC: "relay.nip11 is failing since
// 2026-12-24 09:00:00 UTC: the relay's document answered 502", or "relay.nip11 is passing since 2026-12-24 09:05:00
// UTC".
func (a Alert) String() string {
	line := a.Canary + " is " + string(a.State) + " since " + a.At.UTC().Format(time.DateTime) + " UTC"
	if a.Cause != "" {
		line += ": " + a.Cause
	}
	return line
}

// Notifier tells an instance's operator of a round's alerts, on a channel the operator picks: a webhook (Webhook), or a
// gift wrap to the operator's key (GiftWrap). It returns an error when the alerts didn't go, and the monitor tells
// them again after its next round.
type Notifier interface {
	// Notify tells of alerts, one round's changes of state, in its canaries' order, in one message.
	Notify(ctx context.Context, alerts []Alert) error
}

// ToldStore keeps what a monitor last told its operator of each canary, across the monitor's runs, so a monitor that
// starts again tells of a canary whose state changed while none ran: one whose last alert said failing, say, and that
// passes now. ToldJournal keeps it in a file. A monitor calls it from one goroutine at a time.
type ToldStore interface {
	// Load gives what was last told of each canary, by the canary's name: Passing or Failing. A canary it gives
	// nothing for was told nothing, and a monitor takes it as passing, as it takes every canary of a first run.
	Load() (map[string]State, error)
	// Save keeps what was last told of each canary, by the canary's name, in place of all it kept before.
	Save(told map[string]State) error
}

// Options say how often a monitor checks, on which clock, and where it keeps what it told.
type Options struct {
	// Every is how long a monitor waits after one round of checks before it starts the next. It has no default.
	Every time.Duration
	// Timeout is how long one check, and one notification, may take, on Clock; zero means DefaultTimeout.
	Timeout time.Duration
	// Clock is the time the monitor stamps alerts with and waits by; nil means the system's.
	Clock Clock
	// Told keeps what the monitor last told of each canary, across its runs. It has no default: a monitor that
	// forgot would leave the operator's last alert standing for a canary that changed while it was stopped.
	Told ToldStore
	// Log takes a line for each change of a canary's state, each notification that failed and each time Told failed
	// to keep what was told; nil means none. A line holds canaries' names, states, counts and fixed words only.
	Log func(line string)
}

// Monitor runs its canaries every round on its clock, and tells its Notifier once of each change of a canary's
// state: when a canary that passed fails, and when it passes again. Make one with New.
type Monitor struct {
	canaries []Canary
	notifier Notifier
	every    time.Duration
	timeout  time.Duration
	clock    Clock
	told     ToldStore
	log      func(line string)
	states   []canaryState // the canaries' states, in their order, which only Run's goroutine touches
	unsaved  bool          // the store doesn't hold what the notifier was last told yet, which only Run touches
}

// canaryState is what a monitor knows of one canary.
type canaryState struct {
	seen  State     // what the last round saw, or before any round, what the notifier was last told
	since time.Time // when a round first saw it
	cause string    // why it fails, as the last round saw; empty while it passes
	told  State     // what the notifier was last told, in this run or an earlier one: Passing before any alert
}

// New makes a monitor of canaries, which tells notifier of their changes of state from what opts.Told says it last
// told of each. It returns ErrOptions for no canaries, a canary with no name or no check, two canaries of one name,
// no notifier, no interval between rounds, a time limit below zero, or no told store; and Told's error, wrapped,
// when it can't load what was told.
func New(canaries []Canary, notifier Notifier, opts Options) (*Monitor, error) {
	if len(canaries) == 0 || notifier == nil || opts.Every <= 0 || opts.Timeout < 0 || opts.Told == nil {
		return nil, ErrOptions
	}
	names := make(map[string]bool, len(canaries))
	for _, canary := range canaries {
		if canary.Name == "" || canary.Check == nil || names[canary.Name] {
			return nil, ErrOptions
		}
		names[canary.Name] = true
	}
	if opts.Timeout == 0 {
		opts.Timeout = DefaultTimeout
	}
	if opts.Clock == nil {
		opts.Clock = systemClock{}
	}
	told, err := opts.Told.Load()
	if err != nil {
		return nil, fmt.Errorf("monitor: what was told can't be loaded: %w", err)
	}
	states := make([]canaryState, len(canaries))
	for index, canary := range canaries {
		last := cmp.Or(told[canary.Name], Passing)
		states[index] = canaryState{seen: last, told: last}
	}
	return &Monitor{canaries: slices.Clone(canaries), notifier: notifier, every: opts.Every, timeout: opts.Timeout,
		clock: opts.Clock, told: opts.Told, log: opts.Log, states: states}, nil
}

// Run runs a round of checks at once, then one each time the interval has passed since the last ended, until ctx ends,
// and returns ctx's error. A round runs every canary's check at once, each within the time limit, and then tells the
// notifier, in one call, of each canary whose state differs from what it was last told, in this run or an earlier one:
// so a canary that changes state is told of once, and a canary that changes back before its alert went is told of no
// more. Once the notifier has taken a round's alerts, the round saves what it told of every canary in the told store; a
// save that fails is made again after each round until one succeeds. A round that ctx ends before its checks do tells
// nothing; one that ctx ends while the notifier is telling lets it finish, within the time limit, and saves what it
// told, so a stop never cuts short an alert on its way, nor leaves the operator to hear it again once the monitor
// starts again. Run one Run of a monitor at a time.
func (m *Monitor) Run(ctx context.Context) error {
	for {
		m.round(ctx)
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-m.clock.After(m.every):
		}
	}
}

// round runs every canary's check at once, records what each found, and tells the notifier of the changes.
func (m *Monitor) round(ctx context.Context) {
	at := m.clock.Now()
	results := make([]error, len(m.canaries))
	var checks sync.WaitGroup
	for index, canary := range m.canaries {
		checks.Go(func() { results[index] = m.check(ctx, canary) })
	}
	checks.Wait()
	if ctx.Err() != nil {
		return
	}
	for index, err := range results {
		m.see(index, err, at)
	}
	m.tell(ctx)
}

// check runs canary's check within the time limit, and gives nil when it passes, however late, or else why it
// failed: ErrTimedOut once the time limit has passed, whatever error the check returned, or else the check's own.
func (m *Monitor) check(ctx context.Context, canary Canary) error {
	limited, stop := m.limited(ctx)
	defer stop()
	err := canary.Check(limited)
	if err != nil && errors.Is(context.Cause(limited), ErrTimedOut) {
		return ErrTimedOut
	}
	return err
}

// limited is ctx, ended with ErrTimedOut as its cause once the time limit passes on the monitor's clock, and the
// function that lets it go.
func (m *Monitor) limited(ctx context.Context) (context.Context, func()) {
	limited, cancel := context.WithCancelCause(ctx)
	expired := m.clock.After(m.timeout)
	go func() {
		select {
		case <-expired:
			cancel(ErrTimedOut)
		case <-limited.Done():
		}
	}()
	return limited, func() { cancel(nil) }
}

// see records what a round that began at at found of the canary at index: a change of state, from that time, or
// the same state, with its latest cause.
func (m *Monitor) see(index int, err error, at time.Time) {
	state := &m.states[index]
	seen, cause := Passing, ""
	if err != nil {
		seen, cause = Failing, err.Error()
	}
	if seen != state.seen {
		state.seen, state.since = seen, at
		m.logf("monitor: %s is %s", m.canaries[index].Name, seen)
	}
	state.cause = cause
}

// tell tells the notifier of each canary whose state differs from what it was last told, in one call within the
// time limit, which ctx's end doesn't cut short, records what it told once the call succeeds, and saves it, or what
// an earlier save failed to keep.
func (m *Monitor) tell(ctx context.Context) {
	var alerts []Alert
	var changed []int
	for index, state := range m.states {
		if state.seen == state.told {
			continue
		}
		alerts = append(alerts, Alert{Canary: m.canaries[index].Name, State: state.seen, At: state.since,
			Cause: state.cause})
		changed = append(changed, index)
	}
	if len(alerts) > 0 {
		limited, stop := m.limited(context.WithoutCancel(ctx))
		err := m.notifier.Notify(limited, alerts)
		stop()
		if err != nil {
			m.logf("monitor: %d alerts not told (the notifier failed); telling them after the next round", len(alerts))
		} else {
			for _, index := range changed {
				m.states[index].told = m.states[index].seen
			}
			m.unsaved = true
		}
	}
	if m.unsaved {
		m.save()
	}
}

// save keeps what the notifier was last told of every canary in the told store, and logs that it didn't when the
// store fails, so the next round saves again.
func (m *Monitor) save() {
	told := make(map[string]State, len(m.canaries))
	for index, canary := range m.canaries {
		told[canary.Name] = m.states[index].told
	}
	if err := m.told.Save(told); err != nil {
		m.logf("monitor: what the operator was told isn't kept (the store failed); keeping it after the next round")
		return
	}
	m.unsaved = false
}

// logf writes a line to the monitor's log, if it has one. Its callers give it canaries' names, states, counts and
// fixed words only.
func (m *Monitor) logf(format string, values ...any) {
	if m.log != nil {
		m.log(fmt.Sprintf(format, values...))
	}
}
