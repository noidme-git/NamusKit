package main

import (
	"bytes"
	"cmp"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"syscall"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// fakeScanFlag, as the test binary's first argument, has the binary act as a relay's scan (TestMain): it prints the
// events in the file the rest of the argument names that the filter, its next argument, matches.
const fakeScanFlag = "-fake-scan="

// TestMain runs the tests, or acts as a relay's scan when a test's command runs the binary as one.
func TestMain(m *testing.M) {
	if len(os.Args) == 3 && strings.HasPrefix(os.Args[1], fakeScanFlag) {
		os.Exit(fakeScan(strings.TrimPrefix(os.Args[1], fakeScanFlag), os.Args[2]))
	}
	os.Exit(m.Run())
}

// fakeScan prints the events in the file at path, one event's JSON on each line, newest first, as a relay's scan
// prints the events it stores: those filter, the JSON its command is given, matches, as many as its limit keeps. It
// returns its exit code, 1 when it can't.
func fakeScan(path, filter string) int {
	data, err := os.ReadFile(path)
	if err != nil {
		return 1
	}
	f, err := nostr.ParseFilter([]byte(filter))
	if err != nil {
		return 1
	}
	var printed int64
	for line := range bytes.Lines(data) {
		if f.Limit != nil && printed >= *f.Limit {
			break
		}
		e, err := nostr.ParseEvent(bytes.TrimSuffix(line, []byte("\n")))
		if err != nil {
			return 1
		}
		if !f.Matches(e) {
			continue
		}
		if _, err := os.Stdout.Write(line); err != nil {
			return 1
		}
		printed++
	}
	return 0
}

// searchModule is the tests' instance's search relay: the test profile, in profiles/, on port 7779 at /search, with
// the instance's account of it, as the tests' opener gives it.
const searchModule = `{"module":"search","data":"/var/lib/sample/search","profile":"profiles/search.json",
 "port":7779,"route":{"hostname":"relay.example.org","path":"/search"},"clientAddressHeader":"x-client-address",
 "nip11":{"name":"Search","description":"Finds listings.","contact":"mailto:operator@example.org"}}`

// relayModule is the tests' instance's relay, on port on loopback.
func relayModule(port int) string {
	return `{"module":"relay","data":"/var/lib/sample/relay","port":` + strconv.Itoa(port) + `}`
}

// writeInstance writes an instance file running modules, a JSON list's items, in a folder of its own, with the test
// profile and its catalogue in profiles/ beside it, and gives the instance file's path.
func writeInstance(t *testing.T, modules string) string {
	t.Helper()
	dir := t.TempDir()
	if err := os.Mkdir(filepath.Join(dir, "profiles"), 0o755); err != nil {
		t.Fatal(err)
	}
	files := map[string][]byte{
		"instance.json": []byte(`{"v":1,"name":"sample",
 "host":{"provider":"example-cloud","region":"region-1","size":"small"},
 "hostnames":["relay.example.org"],"modules":[` + modules + `]}`),
		"profiles/search.json":    readTestdata(t, "search.json"),
		"profiles/catalogue.json": readTestdata(t, "catalogue.json"),
	}
	for name, data := range files {
		writeFile(t, filepath.Join(dir, name), data)
	}
	return filepath.Join(dir, "instance.json")
}

// writeFile writes data to the file at path, failing the test when it can't.
func writeFile(t *testing.T, path string, data []byte) {
	t.Helper()
	if err := os.WriteFile(path, data, 0o644); err != nil {
		t.Fatal(err)
	}
}

// information is the NIP-11 document the relay at address answers with at /search.
func information(t *testing.T, address string) []byte {
	t.Helper()
	request, err := http.NewRequestWithContext(t.Context(), http.MethodGet, "http://"+address+"/search", nil)
	if err != nil {
		t.Fatal(err)
	}
	request.Header.Set("Accept", "application/nostr+json")
	answer, err := (&http.Client{Transport: &http.Transport{DisableKeepAlives: true}}).Do(request)
	if err != nil {
		t.Fatal(err)
	}
	defer answer.Body.Close()
	body, err := io.ReadAll(answer.Body)
	if err != nil || answer.StatusCode != http.StatusOK {
		t.Fatalf("status %d, %v", answer.StatusCode, err)
	}
	return body
}

// serveSocket serves relay over WebSocket on loopback, as a relay serves its own port there, for the command to
// follow, until the test ends, and gives its port.
func serveSocket(t *testing.T, relay rawRelay) int {
	t.Helper()
	server := httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		conn, err := ws.Accept(w, r, ws.Options{MaxMessage: 1 << 20, Clock: testkit.NewManualClock(start)})
		if err != nil {
			return
		}
		relay.serve(conn)
	}))
	listener, err := net.Listen("tcp", loopback(0))
	if err != nil {
		t.Fatal(err)
	}
	server.Listener = listener
	server.Start()
	t.Cleanup(server.Close)
	return server.Listener.Addr().(*net.TCPAddr).Port
}

// serve answers one connection's messages as a relay does (NIP-01) until it ends: a REQ with its stored events, as
// the relay gives them, then EOSE; one with a limit of 0, as a follower's live read sends, with EOSE, then the events
// that arrive, until a CLOSE or another REQ of its subscription.
func (r rawRelay) serve(conn *ws.Conn) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	reads := map[string]context.CancelFunc{}
	sendEvent := func(subscription string, e follow.Raw) {
		if message, err := nostr.StoredEventMessage(subscription, e.JSON); err == nil {
			_ = conn.Write(ws.Text, message)
		}
	}
	for {
		_, data, err := conn.Read()
		if err != nil {
			return
		}
		message, err := nostr.ParseClientMessage(data)
		if err != nil {
			return
		}
		if stop, open := reads[message.Subscription]; open {
			stop()
		}
		if message.Type != nostr.MessageRequest {
			continue
		}
		read, stop := context.WithCancel(ctx)
		reads[message.Subscription] = stop
		filter := message.Filters[0]
		live := filter.Limit != nil && *filter.Limit == 0
		if live {
			filter.Limit = nil
		}
		events, err := r.RawEvents(read, filter, live)
		if err != nil {
			return
		}
		if !live {
			for e, err := range events {
				if err != nil {
					break
				}
				sendEvent(message.Subscription, e)
			}
		}
		if end, err := nostr.EndOfStoredMessage(message.Subscription); err == nil {
			_ = conn.Write(ws.Text, end)
		}
		if live {
			go func() {
				for e, err := range events {
					if err != nil {
						return
					}
					sendEvent(message.Subscription, e)
				}
			}()
		}
	}
}

// command is what the command is run with in a test: an instance whose relay is relay, served on loopback, beside
// the search relay, with the test profile, a ban list, a control socket in a short folder, and a scan that prints the
// events in a file.
type command struct {
	t       *testing.T
	path    string // the instance file
	relay   rawRelay
	scanned string // the file the scan prints
	bans    string
	control string
}

// newCommand is a command whose relay is relay, and whose scan prints scanned, each an event's bytes, newest first.
func newCommand(t *testing.T, relay rawRelay, scanned ...[]byte) *command {
	t.Helper()
	c := &command{t: t, path: writeInstance(t, relayModule(serveSocket(t, relay))+","+searchModule), relay: relay,
		control: filepath.Join(shortFolder(t), "search.sock")}
	dir := filepath.Dir(c.path)
	c.scanned, c.bans = filepath.Join(dir, "events.jsonl"), filepath.Join(dir, "bans")
	c.scan(scanned...)
	writeFile(t, c.bans, nil)
	return c
}

// scan has the scan print events from now on, each an event's bytes, newest first.
func (c *command) scan(events ...[]byte) {
	c.t.Helper()
	newestFirst := slices.Clone(events)
	slices.SortStableFunc(newestFirst, func(a, b []byte) int {
		return cmp.Compare(rawOf(c.t, b).CreatedAt, rawOf(c.t, a).CreatedAt)
	})
	writeFile(c.t, c.scanned, append(bytes.Join(newestFirst, []byte("\n")), '\n'))
}

// profile writes the instance's search profile.
func (c *command) profile(edited map[string]any) {
	c.t.Helper()
	writeFile(c.t, filepath.Join(filepath.Dir(c.path), "profiles", "search.json"), written(c.t, edited))
}

// args are the command's arguments: the instance, its control socket, ban list, relay's message limit and the header
// the tests' front gives each client's address in, then its relay's scan, the test binary as a fake one, unless extra
// gives -socket-only; then extra.
func (c *command) args(extra ...string) []string {
	c.t.Helper()
	args := []string{"-instance", c.path, "-control", c.control, "-bans", c.bans, "-relay-max-message", "1048576",
		"-client-address-header", clientHeader}
	if !slices.Contains(extra, "-socket-only") {
		binary, err := os.Executable()
		if err != nil {
			c.t.Fatal(err)
		}
		args = append(args, "-scan", string(written(c.t, []string{binary, fakeScanFlag + c.scanned})))
	}
	return append(args, extra...)
}

// running is the command running on its own goroutine, serving on a loopback port of the test's.
type running struct {
	address string // where it serves
	stderr  *bytes.Buffer
	cancel  context.CancelFunc
	done    chan struct{} // closed once run returns
	code    int           // what run returned, once done is closed
}

// wait waits for run to return, and gives what it returned.
func (r *running) wait() int {
	<-r.done
	return r.code
}

// start runs the command with args until the test stops it, on clock, its hangups from hangups, and waits for it to
// listen, which it does once it has read every listing its relay holds, failing the test when it exits first.
func (c *command) start(args []string, clock ws.Clock, hangups chan os.Signal) *running {
	c.t.Helper()
	listening := make(chan net.Listener, 1)
	h := host{clock: clock, hangups: hangups, random: testkit.Random("command"), listen: func(network,
		address string) (net.Listener, error) {
		if network != "tcp" || address != loopback(7779) {
			return nil, fmt.Errorf("listening on %s %s, not on port 7779 on loopback", network, address)
		}
		listener, err := net.Listen("tcp", loopback(0))
		if err == nil {
			listening <- listener
		}
		return listener, err
	}}
	ctx, cancel := context.WithCancel(c.t.Context())
	r := &running{stderr: &bytes.Buffer{}, cancel: cancel, done: make(chan struct{})}
	go func() {
		r.code = run(ctx, args, r.stderr, h)
		close(r.done)
	}()
	c.t.Cleanup(func() {
		cancel()
		r.wait()
	})
	select {
	case listener := <-listening:
		r.address = listener.Addr().String()
	case <-r.done:
		c.t.Fatalf("exited %d:\n%s", r.code, r.stderr.String()) // read once run has returned
	}
	return r
}

// dial opens a client's connection to the running command. The client ends it when the test ends, before the
// command stops, so that the relay's close as going away, which waits on the test's clock for the client's answer,
// doesn't wait for a client that no longer reads.
func (r *running) dial(t *testing.T) *ws.Conn {
	t.Helper()
	conn, err := ws.Dial(t.Context(), "ws://"+r.address+"/search",
		ws.DialOptions{Options: ws.Options{MaxMessage: 1 << 20}})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = conn.Close(ws.NormalClosure, "", time.Now().Add(ws.DefaultCloseWait)) })
	return conn
}

// ask sends message on conn, and gives the relay's next count replies.
func ask(t *testing.T, conn *ws.Conn, message string, count int) []string {
	t.Helper()
	send(t, conn, ws.Text, message)
	return receive(t, conn, count)
}

// ownLines are the lines the command wrote, but those its follower wrote, which package follow words.
func ownLines(stderr string) string {
	var own strings.Builder
	for line := range strings.Lines(stderr) {
		if !strings.HasPrefix(line, "search-relay: follow: ") {
			own.WriteString(line)
		}
	}
	return own.String()
}

// testEvents are the bytes of every event in testdata/events.
func testEvents(t *testing.T) [][]byte {
	t.Helper()
	entries, err := os.ReadDir("testdata/events")
	if err != nil {
		t.Fatal(err)
	}
	var events [][]byte
	for _, entry := range entries {
		events = append(events, bytes.TrimSuffix(readTestdata(t, "events/"+entry.Name()), []byte("\n")))
	}
	return events
}

// storedReads are the reads of stored events the relay was asked for over its socket.
func storedReads(relay rawRelay) []followtest.Request {
	var reads []followtest.Request
	for _, read := range relay.Requests() {
		if !read.Live {
			reads = append(reads, read)
		}
	}
	return reads
}

func TestTheCommandServesItsInstancesSearchRelayUntilStopped(t *testing.T) {
	c := newCommand(t, newRawRelay(0), testEvents(t)...)
	hangups := make(chan os.Signal, 1)
	r := c.start(c.args(), testkit.NewManualClock(start), hangups)
	if got, want := information(t, r.address), bytes.TrimSpace(readTestdata(t, "nip11.json")); !bytes.Equal(got,
		want) {
		t.Errorf("the document is\n%s\nwant\n%s", got, want)
	}
	// It listens once it has read every listing its relay holds, through its scan.
	conn := r.dial(t)
	if got, want := ask(t, conn, `["COUNT","c1",{"search":"drill"}]`, 1),
		[]string{`["COUNT","c1",{"count":3}]`}; !slices.Equal(got, want) {
		t.Errorf("got %q, want %q", got, want)
	}
	if reads := storedReads(c.relay); len(reads) > 0 {
		t.Errorf("the relay's stored events were read over its socket, past its scan: %+v", reads)
	}
	if health, err := control.NewClient(c.control).Health(t.Context()); err != nil ||
		health != (contract.Health{Ready: true, State: "live"}) {
		t.Errorf("Health = %+v, %v; want ready and live", health, err)
	}
	// A hangup loads the profile again: here one that serves each filter at most two events.
	c.profile(budgetProfile(t, map[string]any{"maxLimit": 2}))
	hangups <- syscall.SIGHUP
	if got, want := information(t, r.address), `"default_limit":2,"max_filters":10,"max_limit":2,`; !bytes.Contains(got,
		[]byte(want)) {
		t.Errorf("the document loaded again is\n%s\nwant it to hold %s", got, want)
	}
	// SIGINT or SIGTERM ends ctx: the relay closes its connections as going away, and the command exits 0.
	r.cancel()
	if _, _, err := conn.Read(); !isClose(err, ws.GoingAway) {
		t.Errorf("got %v, want a close going away", err)
	}
	if code := r.wait(); code != 0 {
		t.Errorf("exited %d", code)
	}
	// The profile loaded again writes no line of package reload's, which logs only the loads that fail.
	want := "search-relay: serving\n" +
		"search-relay: the index is rebuilt by the profile loaded again: 6 documents taken, 0 left out\n" +
		"search-relay: stopped\n"
	if got := ownLines(r.stderr.String()); got != want {
		t.Errorf("wrote\n%s\nwant\n%s", got, want)
	}
}

// TestTheCommandReadsACrowdedSecondWholeThroughItsScan: the command reads its relay's stored events through the
// relay's scan, so a second an author dated more listings into than a read over the relay's socket gives is read
// whole. Its control socket evicts what the moderation names, and reconciles what it holds with what the relay's
// store holds.
func TestTheCommandReadsACrowdedSecondWholeThroughItsScan(t *testing.T) {
	socket := newRawRelay(follow.DefaultPage)
	events := testEvents(t)
	for n := range follow.DefaultPage + 2 {
		events = append(events, listing(1000+n, seller, later, "crowd-"+strconv.Itoa(n), "Crowded "+strconv.Itoa(n)))
	}
	socket.storeJSON(t, events...)
	c := newCommand(t, socket, events...)
	edited := budgetProfile(t, map[string]any{"maxLimit": 1000})
	edited["index"] = map[string]any{"docs": 1000, "tombstones": 1000, "postings": 1000}
	c.profile(edited)
	r := c.start(c.args(), testkit.NewManualClock(start), nil)
	conn := r.dial(t)
	count := `["COUNT","c",{"search":"crowded"}]`
	if got, want := ask(t, conn, count, 1), []string{`["COUNT","c",{"count":502}]`}; !slices.Equal(got, want) {
		t.Errorf("got %q, want %q", got, want)
	}
	if reads := storedReads(socket); len(reads) > 0 {
		t.Errorf("the relay's stored events were read over its socket, past its scan: %+v", reads)
	}
	client := control.NewClient(c.control)
	if err := client.Evict(t.Context(), contract.Eviction{IDs: []string{fmt.Sprintf("%064x", 1000)}}); err != nil {
		t.Fatalf("Evict: %v", err)
	}
	if got, want := ask(t, conn, count, 1), []string{`["COUNT","c",{"count":501}]`}; !slices.Equal(got, want) {
		t.Errorf("after an eviction: got %q, want %q", got, want)
	}
	c.scan(slices.Delete(slices.Clone(events), len(events)-1, len(events))...) // the last crowded listing deleted
	if err := client.Reconcile(t.Context()); err != nil {
		t.Fatalf("Reconcile: %v", err)
	}
	if got, want := ask(t, conn, count, 1), []string{`["COUNT","c",{"count":500}]`}; !slices.Equal(got, want) {
		t.Errorf("after a reconcile: got %q, want %q", got, want)
	}
}

// TestTheCommandLogsCountsAndNothingAClientSent: what the command writes holds what it served, as counts, once an
// hour, and nothing a client sent: not the address the client came from, nor its network or site; no word of a
// query, place, key, tag, subscription or event of its messages, whether the relay answered them or refused them; and
// no ID, signature, author, place or identifier of the events it searched.
func TestTheCommandLogsCountsAndNothingAClientSent(t *testing.T) {
	const (
		word         = "zanzibarquux"
		cell         = "u4pru"
		tag          = "quuxtag"
		subscription = "subzanzibar"
		content      = "quuxcontent"
		client       = "2001:db8:5:6::7" // as the front gives it
	)
	key := strings.Repeat("e7", 32)
	stored := testEvents(t)
	c := newCommand(t, newRawRelay(0), stored...)
	clock := waits{ManualClock: testkit.NewManualClock(start), set: make(chan time.Duration, 1024)}
	r := c.start(c.args(), clock, nil)
	clock.waitFor(t, time.Hour) // the counts' first hour has begun
	conn := dialFrom(t, r.address, client)
	event := strings.Replace(string(stored[0]), `"content":"`, `"content":"`+content+` `, 1)
	queries := []string{word + ` near:` + cell, word, word + " quuxone quuxtwo quuxthree quuxfour"}
	for _, message := range []string{
		`["REQ","` + subscription + `",{"search":"` + queries[0] + `","authors":["` + key + `"],` +
			`"#t":["` + tag + `"]}]`,
		`["COUNT","` + subscription + `",{"search":"` + queries[1] + `"}]`,
		`["REQ","` + subscription + `",{"search":"` + queries[2] + `"}]`,
		`["EVENT",` + event + `]`,
		`["AUTH","` + word + `"]`,
	} {
		ask(t, conn, message, 1)
	}
	clock.Advance(time.Hour)
	clock.waitFor(t, time.Hour) // the hour's line is written, and the next hour begun
	r.cancel()
	if _, _, err := conn.Read(); !isClose(err, ws.GoingAway) {
		t.Errorf("got %v, want a close going away", err)
	}
	if code := r.wait(); code != 0 {
		t.Errorf("exited %d", code)
	}
	logged := r.stderr.String()
	never := &testkit.Never{}
	never.Address("the client's address", netip.MustParseAddr(client))
	for index, query := range queries {
		// The words a person typed, and the place near: names: near is the search's own word, which its counts name,
		// as refused.search.near.
		never.Text(fmt.Sprintf("query %d", index+1), strings.ReplaceAll(query, "near:", ""))
	}
	never.Cell("the place a query names", cell)
	never.Key("the author a filter names", key)
	never.Text("the tag a filter names", tag)
	never.Text("the subscription", subscription)
	sent := eventOf(t, []byte(event))
	never.Event("the event the client sent", sent.ID, sent.Sig, sent.PubKey, sent.Tags, sent.Content)
	for index, each := range stored {
		e, name := eventOf(t, each), fmt.Sprintf("stored event %d", index+1)
		never.Key(name+"'s ID", e.ID)
		never.Key(name+"'s signature", e.Sig)
		never.Key(name+"'s author", e.PubKey)
		for _, tag := range e.Tags {
			switch {
			case len(tag) > 1 && tag[0] == "g":
				never.Cell(name+"'s place", tag[1])
			case len(tag) > 1 && tag[0] == "d":
				never.Text(name+"'s identifier", tag[1])
			}
		}
	}
	never.Check(t, logged)
	var line string
	for each := range strings.Lines(logged) {
		if strings.HasPrefix(each, "search-relay: counts seconds=3600 ") {
			line = each
		}
	}
	for _, count := range []string{" connections=1 ", " requests=1 ", " counted=1 ", " refused.search.words=1 ",
		" put.added=6 "} {
		if !strings.Contains(line, count) {
			t.Errorf("the hour's counts hold no%s: %q", count, line)
		}
	}
}

// eventOf reads an event from its JSON.
func eventOf(t *testing.T, data []byte) nostr.Event {
	t.Helper()
	var e nostr.Event
	if err := json.Unmarshal(data, &e); err != nil {
		t.Fatal(err)
	}
	return e
}

func TestTheCommandReadsARelayWithNoScanOverItsSocket(t *testing.T) {
	socket := newRawRelay(0)
	socket.storeJSON(t, testEvents(t)...)
	c := newCommand(t, socket)
	r := c.start(c.args("-socket-only"), testkit.NewManualClock(start), nil)
	if got, want := ask(t, r.dial(t), `["COUNT","c1",{"search":"drill"}]`, 1),
		[]string{`["COUNT","c1",{"count":3}]`}; !slices.Equal(got, want) {
		t.Errorf("got %q, want %q", got, want)
	}
	if len(storedReads(socket)) == 0 {
		t.Error("the relay's stored events weren't read over its socket")
	}
}

func TestTheCommandRefusesWhatItCantRun(t *testing.T) {
	c := newCommand(t, newRawRelay(0), testEvents(t)...)
	noSearch := writeInstance(t, `{"module":"policy","data":"/var/lib/sample/policy","profile":"profiles/policy.json"}`)
	noRelay := writeInstance(t, searchModule)
	refusedProfile := newCommand(t, newRawRelay(0), testEvents(t)...)
	edited := testProfile(t)
	edited["v"] = 2
	refusedProfile.profile(edited)
	tooSmall := newCommand(t, newRawRelay(0), testEvents(t)...)
	edited = testProfile(t)
	edited["index"] = map[string]any{"docs": 3, "tombstones": 100, "postings": 5}
	tooSmall.profile(edited)
	without := func(flag string) []string {
		args := c.args()
		at := slices.Index(args, flag)
		return slices.Delete(args, at, at+2)
	}
	with := func(flag, value string) []string {
		args := c.args()
		args[slices.Index(args, flag)+1] = value
		return args
	}
	tests := []struct {
		name  string
		args  []string
		taken bool // the port is taken
		code  int
		wrote string
	}{
		{"no instance", without("-instance"), false, 2, "search-relay: -instance is required\n" + usage + "\n"},
		{"no control socket", without("-control"), false, 2, "search-relay: -control is required\n" + usage + "\n"},
		{"no ban list", without("-bans"), false, 2, "search-relay: -bans is required\n" + usage + "\n"},
		{"no message limit", without("-relay-max-message"), false, 2, "search-relay: -relay-max-message is " +
			"required: the relay's max_message_length, in bytes\n" + usage + "\n"},
		{"neither a scan nor -socket-only", without("-scan"), false, 2, "search-relay: -scan is required, unless " +
			"-socket-only says the relay has none\n" + usage + "\n"},
		{"a scan and -socket-only", append(c.args(), "-socket-only"), false, 2, "search-relay: -scan and " +
			"-socket-only together: a relay with a scan is read through it\n" + usage + "\n"},
		{"a scan that isn't a JSON list", with("-scan", "/usr/local/bin/relay scan"), false, 2, "search-relay: " +
			"-scan is a JSON list: the scan's binary, by its absolute path, then its arguments\n" + usage + "\n"},
		{"a scan's binary on a relative path", with("-scan", `["relay","scan"]`), false, 2, "search-relay: -scan " +
			"is a JSON list: the scan's binary, by its absolute path, then its arguments\n" + usage + "\n"},
		{"no client address header", without("-client-address-header"), false, 2, "search-relay: " +
			"-client-address-header is required: the header the relay's front gives each client's address in\n" +
			usage + "\n"},
		{"a client address header that isn't a header's name", with("-client-address-header", "x client"), false, 2,
			"search-relay: -client-address-header is a header's name: letters, digits and !#$%&'*+-.^_`|~\n" +
				usage + "\n"},
		{"a client address header with the colon that ends its name", with("-client-address-header", "x-client:"),
			false, 2, "search-relay: -client-address-header is a header's name: letters, digits and " +
				"!#$%&'*+-.^_`|~\n" + usage + "\n"},
		{"an argument that isn't a flag", append(c.args(), "more"), false, 2,
			"search-relay: an argument that isn't a flag\n" + usage + "\n"},
		{"a flag it doesn't take", append(c.args(), "-config", c.path), false, 2,
			"search-relay: flag provided but not defined: -config\n" + usage + "\n"},
		{"an instance that isn't there", with("-instance", c.path+".gone"), false, 1,
			"search-relay: open " + c.path + ".gone: no such file or directory\n"},
		{"an instance that runs no search relay", with("-instance", noSearch), false, 1,
			"search-relay: the instance runs no search relay\n"},
		{"an instance that runs no relay", with("-instance", noRelay), false, 1,
			"search-relay: the instance runs no relay for its search relay to follow\n"},
		{"a profile it refuses", refusedProfile.args(), false, 1,
			"search-relay: the profile is refused: $.v: " + string(unknownVersion) + "\n"},
		{"a ban list that isn't there", with("-bans", c.bans+".gone"), false, 1,
			"search-relay: the ban list is refused: open " + c.bans + ".gone: no such file or directory\n"},
		{"an index that can't hold every listing its relay holds", tooSmall.args(), false, 1,
			"search-relay: " + string(errFull) + "\n"},
		{"a port it can't listen on", c.args(), true, 1, "search-relay: the port is taken\n"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			listen := func(string, string) (net.Listener, error) {
				if !test.taken {
					t.Error("it listened")
				}
				return nil, errors.New("the port is taken")
			}
			var stderr bytes.Buffer
			code := run(t.Context(), test.args, &stderr, host{clock: testkit.NewManualClock(start), listen: listen,
				random: testkit.Random("command")})
			if code != test.code {
				t.Errorf("exited %d, want %d", code, test.code)
			}
			if got := ownLines(stderr.String()); got != test.wrote {
				t.Errorf("wrote\n%s\nwant\n%s", got, test.wrote)
			}
		})
	}
}
