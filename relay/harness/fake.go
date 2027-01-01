package harness

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// curl is the program a fake docker's command sends its arguments and its input on with, at the path macOS and
// Ubuntu keep it at, as a command beside a relay runs with no environment, and so no PATH.
const curl = "/usr/bin/curl"

// deletion is a deletion's kind (NIP-09).
const deletion nostr.Kind = 5

// StartFake runs a fake strfry for the test, where Start would run strfry in Docker, and gives the relay Start would:
// laid out and started as Start does, but on a fake docker, so a flow written for a Relay runs on both, here with no
// Docker and on CI against strfry itself. The fake serves WebSockets at the relay's URL, and an information document
// (NIP-11) of its own to a request that asks for no WebSocket; runs the real relay-policy, built for the test's
// machine, by the plugin the render wrote; and takes strfry's import, delete and scan (Run, Command). What it does
// with an event is what testdata/strfry-facts.json records of strfry, and what the pinned release's source says of a
// duplicate (src/apps/relay/RelayIngester.cpp:188-196):
//
//   - an event the relay holds is answered as a duplicate before the write policy reads it;
//   - an import is checked and stored, and never reaches the write policy;
//   - of an address's versions the newest is kept, and an older one is refused as replaced;
//   - a deletion that names an address of its author's takes down the versions dated at or before it, and keeps each
//     such version out from then on (deletion-by-address);
//   - it keeps its events over a stop, and has none once its database is wiped.
//
// It keeps its events in a followtest.Source, so it serves the events of one second lowest ID first, where strfry
// serves the one written later first; and it gives each event in the bytes it came in, where strfry writes its JSON
// again. It refuses a deletion (NIP-09) that names an event by its ID with an error, rather than take it and delete
// nothing, and sweeps out no expired event. It follows a request only when its limit is 0, as package follow's do; any
// other ends once it's sent what the relay holds.
//
// It skips the test where the machine has no IPv6 loopback or no curl.
func StartFake(t testing.TB, o Options) *Relay {
	t.Helper()
	if _, err := os.Stat(curl); err != nil {
		t.Skipf("harness: the fake's command line needs curl: %v", err)
		return nil
	}
	fake := &fakeDocker{source: followtest.NewSource(), stored: map[string][]byte{}, conns: map[*ws.Conn]bool{}}
	commands := httptest.NewServer(http.HandlerFunc(fake.serveCommand))
	t.Cleanup(commands.Close)
	program := filepath.Join(t.TempDir(), "docker")
	script := "#!/bin/sh\n" +
		"# A fake docker: it sends each argument on as a header, in order, and its input as the body.\n" +
		"for word; do set -- \"$@\" --header \"Argument: $word\"; shift; done\n" +
		"exec " + curl + " --silent --fail --data-binary @- \"$@\" " + commands.URL + "\n"
	if err := writeFile(program, []byte(script), 0o755); err != nil {
		t.Fatalf("harness: %v", err)
		return nil
	}
	return start(t, o, host{run: fake, goos: "linux", docker: program})
}

// fakeDocker is a fake docker, as Start and a Relay run it, whose one container runs a fake strfry, as StartFake says.
// It's a runner: it answers each docker command itself, and runs go, for the test's own platform.
type fakeDocker struct {
	source *followtest.Source
	server *httptest.Server // the relay's socket, from docker run until docker rm
	root   string           // the folder the container's mounts come from
	plugin string           // the plugin's path in the container; "" for none
	// database is the path, on the test's machine, of the file that stands for strfry's database: the events are in
	// source, and go once the file has.
	database string

	lock    sync.Mutex
	policy  *fakePlugin // the plugin, running since the first event it was asked about; nil before it
	stopped bool
	// Bound: fixed, the events one test sends.
	stored map[string][]byte // each event's bytes as it came, by its ID
	// Bound: fixed, the connections one test opens.
	conns map[*ws.Conn]bool
}

// fakePlugin is the relay's plugin, running: its input, its output, and its process.
type fakePlugin struct {
	in      io.WriteCloser
	out     *bufio.Reader
	process *exec.Cmd
	errs    *tail
}

// output answers c as docker does, or runs it, for go.
func (f *fakeDocker) output(ctx context.Context, c command) ([]byte, error) {
	if c.name == "go" {
		c.env = slices.Concat(c.env, []string{"GOOS=" + runtime.GOOS, "GOARCH=" + runtime.GOARCH})
		return execRunner{}.output(ctx, c)
	}
	return f.run(c.args, c.input)
}

// serveCommand answers one run of the fake docker's program: its arguments in the request's Argument headers, its
// input in the body, and what it writes in the answer.
func (f *fakeDocker) serveCommand(w http.ResponseWriter, r *http.Request) {
	input, err := io.ReadAll(r.Body)
	if err != nil {
		return
	}
	out, err := f.run(r.Header.Values("Argument"), input)
	if err != nil {
		http.Error(w, err.Error(), http.StatusInternalServerError)
		return
	}
	_, _ = w.Write(out)
}

// run answers docker's command line.
func (f *fakeDocker) run(args []string, input []byte) ([]byte, error) {
	switch args[0] {
	case "version":
		return []byte(runtime.GOARCH), nil
	case "build", "logs":
		return nil, nil
	case "inspect":
		return []byte("running"), nil
	case "run":
		return nil, f.start(args)
	case "stop":
		f.stop()
		return nil, nil
	case "start":
		return nil, f.startAgain()
	case "rm":
		f.stop()
		if f.server != nil {
			f.server.Close()
		}
		return nil, nil
	case "exec":
		at := slices.Index(args, "--config="+strfryConf)
		if at < 0 || at+1 >= len(args) {
			return nil, errors.New("the fake docker runs strfry alone, on the relay's configuration")
		}
		return f.strfry(args[at+1:], input)
	}
	return nil, fmt.Errorf("the fake docker has no %s", args[0])
}

// start runs the container docker run's arguments give: a fake strfry, on the configuration in the folder they mount,
// whose address, port and plugin it reads from it as strfry does.
func (f *fakeDocker) start(args []string) error {
	for _, arg := range args {
		mount := strings.TrimPrefix(arg, "type=bind,source=")
		if source, isMount := strings.CutSuffix(mount, ",target=/var/lib/harness"); isMount {
			f.root = strings.TrimSuffix(source, "/var/lib/harness")
		}
	}
	conf, err := os.ReadFile(f.path(strfryConf))
	if err != nil {
		return err
	}
	setting := func(name string) string {
		found := regexp.MustCompile(`(?m)^ *` + name + ` = "?([^"\n]*)"?$`).FindSubmatch(conf)
		if found == nil {
			return ""
		}
		return string(found[1])
	}
	listener, err := net.Listen("tcp", net.JoinHostPort(setting("bind"), setting("port")))
	if err != nil {
		return err
	}
	f.plugin = setting("plugin")
	f.database = filepath.Join(f.path(setting("db")), "data.mdb")
	if err := os.WriteFile(f.database, nil, 0o600); err != nil {
		_ = listener.Close()
		return err
	}
	f.server = httptest.NewUnstartedServer(http.HandlerFunc(f.serveSocket))
	_ = f.server.Listener.Close()
	f.server.Listener = listener
	f.server.Start()
	return nil
}

// startAgain starts the container once it was stopped: the relay holds what it held, or nothing once its database was
// wiped.
func (f *fakeDocker) startAgain() error {
	f.lock.Lock()
	defer f.lock.Unlock()
	if _, err := os.Stat(f.database); errors.Is(err, os.ErrNotExist) {
		held, err := f.read(nostr.Filter{})
		if err != nil {
			return err
		}
		for _, event := range held {
			f.source.Remove(event.ID)
		}
		if err := os.WriteFile(f.database, nil, 0o600); err != nil {
			return err
		}
	}
	f.stopped = false
	return nil
}

// path is where the file at path in the container is on the test's machine.
func (f *fakeDocker) path(path string) string {
	return filepath.Join(f.root, filepath.FromSlash(path))
}

// stop stops the relay: it takes no connection from now on, hangs up those it has, and ends its plugin.
func (f *fakeDocker) stop() {
	f.lock.Lock()
	defer f.lock.Unlock()
	f.stopped = true
	for conn := range f.conns {
		_ = conn.Close(ws.GoingAway, "", time.Now())
	}
	if f.policy != nil {
		_ = f.policy.in.Close()
		_ = f.policy.process.Wait()
		f.policy = nil
	}
}

// serveSocket serves one connection, as StartFake says, until it ends.
func (f *fakeDocker) serveSocket(w http.ResponseWriter, r *http.Request) {
	f.lock.Lock()
	stopped := f.stopped
	f.lock.Unlock()
	if stopped {
		http.Error(w, "stopped", http.StatusServiceUnavailable)
		return
	}
	if r.Header.Get("Upgrade") == "" {
		w.Header().Set("Content-Type", "application/nostr+json")
		_, _ = io.WriteString(w, `{"name":"A fake relay","supported_nips":[1,11]}`)
		return
	}
	conn, err := ws.Accept(w, r, ws.Options{MaxMessage: maxMessage})
	if err != nil {
		return
	}
	f.lock.Lock()
	f.conns[conn] = true
	f.lock.Unlock()
	ctx, cancel := context.WithCancel(context.Background())
	defer func() {
		cancel()
		f.lock.Lock()
		defer f.lock.Unlock()
		delete(f.conns, conn)
		_ = conn.Close(ws.NormalClosure, "", time.Now())
	}()
	reads := map[string]context.CancelFunc{}
	for {
		_, data, err := conn.Read()
		if err != nil {
			return
		}
		message, err := nostr.ParseClientMessage(data)
		if err != nil {
			_ = conn.Write(ws.Text, []byte(`["NOTICE","ERROR: bad msg"]`))
			continue
		}
		if stop, open := reads[message.Subscription]; open {
			stop()
			delete(reads, message.Subscription)
		}
		switch message.Type {
		case nostr.MessageEvent:
			var sent []json.RawMessage
			if json.Unmarshal(data, &sent) != nil {
				return
			}
			accepted, text := f.take(message.Event, sent[1])
			answer, _ := json.Marshal([]any{"OK", message.Event.ID, accepted, text})
			_ = conn.Write(ws.Text, answer)
		case nostr.MessageRequest:
			var read context.Context
			read, reads[message.Subscription] = context.WithCancel(ctx)
			f.answer(read, conn, message)
		}
	}
}

// answer sends conn what the relay holds of the request's filters, then an EOSE, and, for a filter whose limit is 0,
// the events that arrive from then on, until ctx ends.
func (f *fakeDocker) answer(ctx context.Context, conn *ws.Conn, request nostr.ClientMessage) {
	send := func(event nostr.Event) {
		f.lock.Lock()
		raw := f.stored[event.ID]
		f.lock.Unlock()
		if message, err := nostr.StoredEventMessage(request.Subscription, raw); err == nil {
			_ = conn.Write(ws.Text, message)
		}
	}
	for _, filter := range request.Filters {
		follows := filter.Limit != nil && *filter.Limit == 0
		if follows {
			filter.Limit = nil
		}
		events, err := f.source.Events(ctx, filter, follows)
		if err != nil {
			return
		}
		if follows {
			go func() {
				for event, err := range events {
					if err != nil {
						return
					}
					send(event)
				}
			}()
			continue
		}
		for event, err := range events {
			if err == nil {
				send(event)
			}
		}
	}
	if end, err := nostr.EndOfStoredMessage(request.Subscription); err == nil {
		_ = conn.Write(ws.Text, end)
	}
}

// take takes an event a client sent, as it came, and gives the relay's answer: whether it says OK, and its words.
func (f *fakeDocker) take(event nostr.Event, raw []byte) (accepted bool, words string) {
	f.lock.Lock()
	defer f.lock.Unlock()
	switch {
	case event.Verify() != nil:
		return false, "invalid: bad signature"
	case event.Kind == deletion && len(event.TagValues("e")) > 0:
		return false, "error: the fake relay deletes by address alone"
	case f.holds(event.ID):
		return true, "duplicate: have this event"
	}
	if f.plugin != "" {
		if accepted, words, err := f.ask(raw, event.ID); err != nil {
			return false, "error: the write policy's plugin failed: " + err.Error()
		} else if !accepted {
			return false, words
		}
	}
	return f.write(event, raw)
}

// holds reports whether the relay holds the event with the ID given.
func (f *fakeDocker) holds(id string) bool {
	held, err := f.read(nostr.Filter{IDs: []string{id}})
	return err == nil && len(held) > 0
}

// read is the events the relay holds that filter matches.
func (f *fakeDocker) read(filter nostr.Filter) ([]nostr.Event, error) {
	events, err := f.source.Events(context.Background(), filter, false)
	if err != nil {
		return nil, err
	}
	var held []nostr.Event
	for event, err := range events {
		if err != nil {
			return nil, err
		}
		held = append(held, event)
	}
	return held, nil
}

// write stores the event, unless a deletion the relay holds keeps it out, takes down what it deletes, and gives the
// relay's answer.
func (f *fakeDocker) write(event nostr.Event, raw []byte) (written bool, words string) {
	if address, isAddressed := event.Address(); isAddressed && event.Kind.Class() == nostr.Addressable {
		deletions, err := f.read(nostr.Filter{Kinds: []nostr.Kind{deletion}, Authors: []string{event.PubKey},
			Tags: map[string][]string{"a": {address.String()}}, Since: &event.CreatedAt})
		if err != nil {
			return false, "error: " + err.Error()
		}
		if len(deletions) > 0 {
			return false, "deleted: user requested deletion"
		}
	}
	if event.Kind == deletion {
		if err := f.takeDown(event); err != nil {
			return false, "error: " + err.Error()
		}
	}
	f.stored[event.ID] = bytes.Clone(raw)
	f.source.Publish(event)
	if event.Kind.Class() != nostr.Ephemeral && !f.holds(event.ID) {
		return false, "replaced: have newer event"
	}
	return true, ""
}

// takeDown removes the versions the deletion names by an address of its author's, dated at or before it.
func (f *fakeDocker) takeDown(deletion nostr.Event) error {
	for _, named := range deletion.TagValues("a") {
		address, err := nostr.ParseAddress(named)
		if err != nil || address.PubKey != deletion.PubKey || address.Kind.Class() != nostr.Addressable {
			continue
		}
		versions, err := f.read(nostr.Filter{Kinds: []nostr.Kind{address.Kind}, Authors: []string{address.PubKey},
			Tags: map[string][]string{"d": {address.Identifier}}, Until: &deletion.CreatedAt})
		if err != nil {
			return err
		}
		for _, version := range versions {
			f.source.Remove(version.ID)
		}
	}
	return nil
}

// ask asks the relay's plugin about the event, starting it when it isn't running, and gives its answer.
func (f *fakeDocker) ask(raw []byte, id string) (accepted bool, words string, err error) {
	if f.policy == nil {
		if f.policy, err = f.startPlugin(); err != nil {
			return false, "", err
		}
	}
	request, err := json.Marshal(map[string]any{"type": "new", "event": json.RawMessage(raw),
		"receivedAt": time.Now().Unix(), "sourceType": "IP6", "sourceInfo": "::1"})
	if err != nil {
		return false, "", err
	}
	_, err = f.policy.in.Write(append(request, '\n'))
	line, readErr := f.policy.out.ReadBytes('\n')
	if err := errors.Join(err, readErr); err != nil {
		failed := f.policy
		f.policy = nil
		_ = failed.in.Close()
		_ = failed.process.Wait()
		return false, "", fmt.Errorf("%w: %s", err, bytes.TrimSpace(failed.errs.kept))
	}
	var reply struct{ ID, Action, Msg string }
	if err := json.Unmarshal(line, &reply); err != nil || reply.ID != id {
		return false, "", fmt.Errorf("a reply that isn't the event's: %v", err)
	}
	return reply.Action == "accept", reply.Msg, nil
}

// startPlugin starts the plugin the render wrote, each path it names in the container read on the test's machine.
func (f *fakeDocker) startPlugin() (*fakePlugin, error) {
	script, err := os.ReadFile(f.path(f.plugin))
	if err != nil {
		return nil, err
	}
	p := &fakePlugin{process: exec.Command("/bin/sh", "-c", strings.ReplaceAll(string(script), " '/", " '"+f.root+"/")),
		errs: &tail{most: errorTail}}
	p.process.Stderr = p.errs
	if p.in, err = p.process.StdinPipe(); err != nil {
		return nil, err
	}
	out, err := p.process.StdoutPipe()
	if err != nil {
		return nil, err
	}
	p.out = bufio.NewReader(out)
	return p, p.process.Start()
}

// strfry answers strfry's command line: import, delete --filter=<filter> and scan <filter>.
func (f *fakeDocker) strfry(args []string, input []byte) ([]byte, error) {
	f.lock.Lock()
	defer f.lock.Unlock()
	if args[0] == "import" {
		for line := range bytes.Lines(input) {
			raw := bytes.TrimSpace(line)
			event, err := nostr.ParseEvent(raw)
			if err != nil || event.Verify() != nil || f.holds(event.ID) {
				continue // strfry skips a line it can't take, and an event it holds, and imports the rest
			}
			f.write(event, raw)
		}
		return nil, nil
	}
	if len(args) != 2 || args[0] != "delete" && args[0] != "scan" {
		return nil, fmt.Errorf("the fake strfry has no %s like this", args[0])
	}
	filter, err := nostr.ParseFilter([]byte(strings.TrimPrefix(args[1], "--filter=")))
	if err != nil {
		return nil, err
	}
	events, err := f.read(filter)
	if err != nil {
		return nil, err
	}
	var lines []byte
	for _, event := range events {
		if args[0] == "delete" {
			f.source.Remove(event.ID)
			continue
		}
		lines = append(append(lines, f.stored[event.ID]...), '\n')
	}
	return lines, nil
}
