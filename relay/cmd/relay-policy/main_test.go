package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// runVariable is the environment variable that makes the test binary run the program, with the arguments it's given,
// rather than the tests.
const runVariable = "RELAY_POLICY_TEST_RUN"

// TestMain runs the tests, or, in a process a test starts with runVariable set, the program itself, so each test runs
// the program as a relay does: its flags, its standard input and output, its log and its exit status.
func TestMain(m *testing.M) {
	if os.Getenv(runVariable) == "1" {
		main()
	}
	os.Exit(m.Run())
}

// guard is how long a program a test starts may run before it's stopped, which fails the test: far longer than any
// test's program takes.
const guard = 2 * time.Minute

// testStart is when the clock of every program a test starts begins (--test-clock): clockAt(10, 0, 0).
const testStart = "2026-12-25T10:00:00Z"

// clockAt is a time on the day of testStart, in UTC.
func clockAt(hour, minute, second int) time.Time {
	return time.Date(2026, 12, 25, hour, minute, second, 0, time.UTC)
}

// The addresses the tests' clients write from, in the ranges kept for documentation (RFC 3849 and RFC 5737): two in
// one IPv6 /64, one in another /64, and two IPv4 addresses.
const (
	homeAddress      = "2001:db8:1:2::5"
	neighbourAddress = "2001:db8:1:2:abcd::9"
	otherAddress     = "2001:db8:1:3::5"
	shopAddress      = "203.0.113.7"
	cafeAddress      = "203.0.113.8"
)

// Rules as a profile names them, for the tests' profiles.
const (
	// kindsRule takes text notes (kind 1) and listings (kind 30402).
	kindsRule = `{"rule": "kinds", "options": {"accept": [1, 30402]}}`
	// datesRule takes notes dated from an hour before the time a request is decided at to a quarter of an hour after.
	datesRule = `{"rule": "dates", "options": {"windows": [{"kinds": [1], "past": "1h", "ahead": "15m"}]}}`
	// holdRule holds the notes in the geohash cell u4pr for review, until 2027.
	holdRule = `{"rule": "hold", "options": {"kinds": [1], "when": {"areas": [{"cell": "u4pr",
		"until": "2027-01-01T00:00:00Z"}]}}}`
	// bansRule refuses what the relay's ban list bans.
	bansRule = `{"rule": "bans", "options": {}}`
)

// profileJSON is a profile of rules, each as a profile names it, with header, keys of the profile's ending in a comma,
// before them.
func profileJSON(header string, rules ...string) string {
	return `{"v": 1, ` + header + ` "rules": [` + strings.Join(rules, ", ") + `]}`
}

// policyFlags writes profile in a folder of its own, and gives the flags that name it and a new state folder.
func policyFlags(t *testing.T, profile string) []string {
	t.Helper()
	folder := testkit.TempDir(t, map[string]string{"profile.json": profile})
	return []string{"--profile", filepath.Join(folder, "profile.json"), "--state", t.TempDir()}
}

// signedEvent is an event of kind with tags and content, made at made, as the key seed names signs it.
func signedEvent(t *testing.T, seed string, kind nostr.Kind, made time.Time, tags [][]string,
	content string) nostr.Event {
	t.Helper()
	event, err := nostrtest.NewSigner(seed).Sign(t.Context(),
		nostr.Event{CreatedAt: made.Unix(), Kind: kind, Tags: tags, Content: content})
	if err != nil {
		t.Fatal(err)
	}
	return event
}

// note is a text note (kind 1) with content, made at made, as the key seed names signs it.
func note(t *testing.T, seed string, made time.Time, content string) nostr.Event {
	t.Helper()
	return signedEvent(t, seed, 1, made, nil, content)
}

// newRequest is the line a relay writes for event, received at received from a client at address: over IPv6 when
// address has a colon, and over IPv4 otherwise.
func newRequest(t *testing.T, event nostr.Event, received time.Time, address string) string {
	t.Helper()
	source := "IP4"
	if strings.Contains(address, ":") {
		source = "IP6"
	}
	line, err := json.Marshal(struct {
		Type       string      `json:"type"`
		Event      nostr.Event `json:"event"`
		ReceivedAt int64       `json:"receivedAt"`
		SourceType string      `json:"sourceType"`
		SourceInfo string      `json:"sourceInfo"`
		Authed     string      `json:"authed"`
	}{"new", event, received.Unix(), source, address, ""})
	if err != nil {
		t.Fatal(err)
	}
	return string(line)
}

// accepted is the reply that accepts event.
func accepted(event nostr.Event) string {
	return `{"id":"` + event.ID + `","action":"accept"}`
}

// refused is the reply that refuses event, or holds it, with msg.
func refused(event nostr.Event, msg string) string {
	return `{"id":"` + event.ID + `","action":"reject","msg":"` + msg + `"}`
}

// failure is the reply that refuses a request the program failed to decide on, naming the event id names, if any.
func failure(id string) string {
	return `{"id":"` + id + `","action":"reject","msg":"error: the relay's write policy failed"}`
}

// policyProcess is the program, running as a relay runs it, in a process of its own or in the test's: a test writes
// requests to its input, reads its replies, and sends it signals.
type policyProcess struct {
	t       *testing.T
	input   io.WriteCloser
	replies <-chan string
	log     *bytes.Buffer
	// signal sends the program a signal: through the system, to a process of its own; to each channel the program
	// registered for it, in the test's.
	signal func(os.Signal)
	// wait waits for the program to end, and gives its exit status.
	wait func() int
}

// startPolicy starts the program in a process of its own with args, after a --test-clock at testStart. It's stopped
// at the guard, and as the test ends.
func startPolicy(t *testing.T, args ...string) *policyProcess {
	t.Helper()
	running, stop := context.WithTimeout(t.Context(), guard)
	t.Cleanup(stop)
	command := exec.CommandContext(running, os.Args[0], append([]string{"--test-clock", testStart}, args...)...)
	command.Env = append(os.Environ(), runVariable+"=1")
	input, err := command.StdinPipe()
	if err != nil {
		t.Fatal(err)
	}
	output, err := command.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	var log bytes.Buffer
	command.Stderr = &log
	if err := command.Start(); err != nil {
		t.Fatal(err)
	}
	signal := func(s os.Signal) {
		if err := command.Process.Signal(s); err != nil {
			t.Fatal(err)
		}
	}
	wait := func() int {
		if err := command.Wait(); err != nil {
			if _, exited := errors.AsType[*exec.ExitError](err); !exited {
				t.Fatal(err)
			}
		}
		return command.ProcessState.ExitCode()
	}
	return &policyProcess{t: t, input: input, replies: linesOf(output), log: &log, signal: signal, wait: wait}
}

// errGuard ends the input and output of a program a test runs in its own process once it has run to the guard.
var errGuard = errors.New("the program ran to the guard")

// runPolicy runs the program in the test's own process with args, after a --test-clock at testStart, as main runs it
// but for hangups: the program registers its channels for them with the test, and the test's signal sends one to
// each, as signal.Notify's are sent SIGHUP. At the guard, its input and output end.
func runPolicy(t *testing.T, args ...string) *policyProcess {
	t.Helper()
	inputEnd, input := io.Pipe()
	output, outputEnd := io.Pipe()
	stop := time.AfterFunc(guard, func() {
		inputEnd.CloseWithError(errGuard)
		outputEnd.CloseWithError(errGuard)
	})
	t.Cleanup(func() { stop.Stop() })
	var log bytes.Buffer
	hangups := &hangupChannels{}
	status := make(chan int, 1)
	go func() {
		defer outputEnd.Close()
		status <- run(append([]string{"--test-clock", testStart}, args...), inputEnd, outputEnd, &log, hangups.notify)
	}()
	return &policyProcess{t: t, input: input, replies: linesOf(output), log: &log,
		signal: func(os.Signal) { hangups.send() }, wait: func() int { return <-status }}
}

// hangupChannels stand in for the system's signals in the test's own process: each channel the program registers for
// hangups, which send gives one, as the system does when an operator sends the process SIGHUP.
type hangupChannels struct {
	lock     sync.Mutex
	channels []chan<- os.Signal
}

// notify registers c for hangups, as the program's notifier does with signal.Notify.
func (h *hangupChannels) notify(c chan<- os.Signal) {
	h.lock.Lock()
	defer h.lock.Unlock()
	h.channels = append(h.channels, c)
}

// send sends a hangup to each channel registered, but for one that holds one already, as signal.Notify drops a
// signal for a channel with no room.
func (h *hangupChannels) send() {
	h.lock.Lock()
	defer h.lock.Unlock()
	for _, c := range h.channels {
		select {
		case c <- syscall.SIGHUP:
		default:
		}
	}
}

// linesOf gives each line read from r until it ends.
func linesOf(r io.Reader) <-chan string {
	lines := make(chan string, 64)
	go func() {
		defer close(lines)
		scanner := bufio.NewScanner(r)
		for scanner.Scan() {
			lines <- scanner.Text()
		}
	}()
	return lines
}

// send writes line to the program's input, with its newline.
func (p *policyProcess) send(line string) {
	p.t.Helper()
	if _, err := io.WriteString(p.input, line+"\n"); err != nil {
		p.t.Fatal(err)
	}
}

// next is the program's next reply.
func (p *policyProcess) next() string {
	p.t.Helper()
	reply, open := <-p.replies
	if !open {
		p.t.Fatal("the program ended, or was stopped at the guard, without a reply")
	}
	return reply
}

// end closes the program's input, as a relay does as it stops, and waits for the program to end. It gives the
// program's log and its exit status, and fails the test on each reply the test didn't read.
func (p *policyProcess) end() (log string, status int) {
	p.t.Helper()
	if err := p.input.Close(); err != nil {
		p.t.Error(err)
	}
	for reply := range p.replies {
		p.t.Errorf("a reply the test didn't read: %s", reply)
	}
	status = p.wait()
	return p.log.String(), status
}

// exchange is a request a test sends, and the reply it expects.
type exchange struct {
	name, line, want string
}

// talk sends each exchange's line to p and checks the reply that comes.
func talk(t *testing.T, p *policyProcess, exchanges []exchange) {
	t.Helper()
	for _, each := range exchanges {
		p.send(each.line)
		if got := p.next(); got != each.want {
			t.Errorf("%s:\n got %s\nwant %s", each.name, got, each.want)
		}
	}
}

// endQuietly ends p, and fails the test unless it ended with status 0 and an empty log.
func endQuietly(t *testing.T, p *policyProcess) {
	t.Helper()
	if log, status := p.end(); status != 0 || log != "" {
		t.Errorf("the program ended with status %d and the log %q, want 0 and none", status, log)
	}
}

func TestTheProgramDecidesEachRequestWithItsProfileOnTheRequestsClock(t *testing.T) {
	// Notes dated from ten minutes before the time a request is decided at to five minutes after, so every request
	// falls in the clock's first hour, which the program never logs.
	narrowDates := `{"rule": "dates", "options": {"windows": [{"kinds": [1], "past": "10m", "ahead": "5m"}]}}`
	p := startPolicy(t, policyFlags(t, profileJSON("", kindsRule, narrowDates))...)
	hello := note(t, "alice", clockAt(10, 0, 0), "hello")
	reaction := signedEvent(t, "alice", 7, clockAt(10, 0, 0), nil, "+")
	late := note(t, "alice", clockAt(10, 0, 0), "received half an hour after it was made")
	ahead := note(t, "alice", clockAt(10, 40, 0), "made ten minutes after it was received")
	behind := note(t, "alice", clockAt(10, 15, 0), "received at a time the clock has passed")
	talk(t, p, []exchange{
		{"a kind the profile takes, made as it's received", newRequest(t, hello, clockAt(10, 0, 0), homeAddress),
			accepted(hello)},
		{"a kind it doesn't take", newRequest(t, reaction, clockAt(10, 0, 0), homeAddress),
			refused(reaction, "blocked: kind 7 is not accepted by this relay")},
		{"made half an hour before it's received", newRequest(t, late, clockAt(10, 30, 0), homeAddress),
			refused(late, "invalid: dated too far in the past")},
		{"made after the window", newRequest(t, ahead, clockAt(10, 30, 0), homeAddress),
			refused(ahead, "invalid: dated too far in the future")},
		{"received before the last request, so decided at its time", newRequest(t, behind, clockAt(10, 15, 0),
			homeAddress), refused(behind, "invalid: dated too far in the past")},
	})
	endQuietly(t, p)
}

func TestTheProgramKeepsItsFactsInItsStateFolder(t *testing.T) {
	folder := testkit.TempDir(t, map[string]string{
		"holds.json":    profileJSON("", kindsRule, holdRule),
		"no-holds.json": profileJSON("", kindsRule),
	})
	state := t.TempDir()
	inTheArea := signedEvent(t, "alice", 1, clockAt(10, 0, 0), [][]string{{"g", "u4pruyd"}}, "in the held area")
	held := refused(inTheArea, "restricted: held for review [hold.area]")

	first := startPolicy(t, "--profile", filepath.Join(folder, "holds.json"), "--state", state)
	talk(t, first, []exchange{{"an event the profile holds", newRequest(t, inTheArea, clockAt(10, 0, 0), homeAddress),
		held}})
	endQuietly(t, first)

	again := startPolicy(t, "--profile", filepath.Join(folder, "no-holds.json"), "--state", state)
	talk(t, again, []exchange{{"the held event sent again, to a program whose profile holds nothing",
		newRequest(t, inTheArea, clockAt(10, 5, 0), homeAddress), held}})
	endQuietly(t, again)
}

func TestTheProgramReadsTheBanFile(t *testing.T) {
	banned := nostrtest.NewSigner("alice").PublicKey()
	list, err := bans.Parse(nil).Append(bans.Entry{Subject: bans.Key, Value: banned, Why: "spam", Ticket: "T-1",
		At: clockAt(9, 0, 0)})
	if err != nil {
		t.Fatal(err)
	}
	folder := testkit.TempDir(t, map[string]string{"bans.jsonl": string(list)})
	flags := policyFlags(t, profileJSON("", kindsRule, bansRule))
	p := startPolicy(t, append(flags, "--bans", filepath.Join(folder, "bans.jsonl"))...)
	alices := note(t, "alice", clockAt(10, 0, 0), "from a banned key")
	bobs := note(t, "bob", clockAt(10, 0, 0), "from a key in good standing")
	talk(t, p, []exchange{
		{"a banned key's note", newRequest(t, alices, clockAt(10, 0, 0), homeAddress),
			refused(alices, "blocked: banned by the relay's moderators")},
		{"another key's", newRequest(t, bobs, clockAt(10, 0, 0), homeAddress), accepted(bobs)},
	})
	endQuietly(t, p)
}

func TestTheProgramBuildsTheRulesOfEveryRulePackage(t *testing.T) {
	rules := []string{
		// package shape's
		kindsRule,
		// package access's
		`{"rule": "rate", "options": {"network": {"burst": 10, "perSecond": 1}}}`,
		// package listing's
		`{"rule": "mediaurls", "options": {"kinds": [30402], "prefixes": ["https://blobs.example.org/"], "max": 4}}`,
		// package quota's
		`{"rule": "quota", "options": {"kinds": [30402], "newPerDay": 5}}`,
		// package content's, with the screen beside the profile
		`{"rule": "content", "options": {"screen": "@lists/screen.json", "fields": [{"kinds": [30402], "content": true}],
			"on": [{"classes": ["contact"], "action": "reject"}]}}`,
	}
	folder := testkit.TempDir(t, map[string]string{"profile.json": profileJSON("", rules...),
		"lists/screen.json": watchScreen})
	p := startPolicy(t, "--profile", filepath.Join(folder, "profile.json"), "--state", t.TempDir())
	bike := signedEvent(t, "alice", 30402, clockAt(10, 0, 0), [][]string{{"d", "bike"}}, "a bike")
	talk(t, p, []exchange{{"a listing every rule takes", newRequest(t, bike, clockAt(10, 0, 0), homeAddress),
		accepted(bike)}})
	endQuietly(t, p)
}

func TestTheProgramRefusesToStartWithoutWhatItNeeds(t *testing.T) {
	folder := testkit.TempDir(t, map[string]string{
		"profile.json": profileJSON("", kindsRule),
		"unknown.json": profileJSON("", `{"rule": "nonesuch", "options": {}}`, `{"rule": "nonesuch", "options": {}}`),
	})
	profile, state := filepath.Join(folder, "profile.json"), t.TempDir()
	for _, each := range []struct {
		name   string
		args   []string
		status int
		log    string // the log's start
	}{
		{"no flags", nil, 2, usage + "\n"},
		{"no state folder", []string{"--profile", profile}, 2, usage + "\n"},
		{"an argument besides the flags", []string{"--profile", profile, "--state", state, "more"}, 2, usage + "\n"},
		{"a flag it doesn't know", []string{"--profile", profile, "--state", state, "--verbose"}, 2, usage + "\n"},
		{"a test clock that isn't a time", []string{"--profile", profile, "--state", state, "--test-clock", "noon"}, 2,
			"relay-policy: --test-clock isn't a time in RFC 3339\n"},
		{"rules no package registered, each a fault", []string{"--profile", filepath.Join(folder, "unknown.json"),
			"--state", state}, 1, "relay-policy: --profile: $.rules[0].rule: a rule no package registered\n" +
			"relay-policy: --profile: $.rules[1].rule: a rule no package registered\n"},
		{"no profile file", []string{"--profile", filepath.Join(folder, "missing.json"), "--state", state}, 1,
			"relay-policy: --profile: open: no such file or directory\n"},
		{"no state folder there", []string{"--profile", profile, "--state", filepath.Join(folder, "missing")}, 1,
			"relay-policy: --state: "},
		{"no ban file there", []string{"--profile", profile, "--state", state, "--bans",
			filepath.Join(folder, "bans.jsonl")}, 1, "relay-policy: --bans: "},
		{"no catalogue file there", []string{"--profile", profile, "--state", state, "--catalogue",
			filepath.Join(folder, "catalogue.json")}, 1, "relay-policy: --catalogue: "},
	} {
		t.Run(each.name, func(t *testing.T) {
			log, status := startPolicy(t, each.args...).end()
			if status != each.status || !strings.HasPrefix(log, each.log) {
				t.Errorf("the program ended with status %d and the log %q, want %d and a log starting %q", status, log,
					each.status, each.log)
			}
			if strings.Contains(log, folder) {
				t.Errorf("the log %q names a file's path", log)
			}
		})
	}
}
