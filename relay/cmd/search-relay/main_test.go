package main

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"slices"
	"syscall"
	"testing"

	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// searchModule is the tests' instance's search relay: the test profile, in profiles/, on port 7779 at /search, with
// the instance's account of it, as the tests' opener gives it.
const searchModule = `{"module":"search","data":"/var/lib/sample/search","profile":"profiles/search.json",
 "port":7779,"route":{"hostname":"relay.example.org","path":"/search"},
 "nip11":{"name":"Search","description":"Finds listings.","contact":"mailto:operator@example.org"}}`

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

func TestTheCommandServesItsInstancesSearchRelayUntilStopped(t *testing.T) {
	path := writeInstance(t, searchModule)
	hangups := make(chan os.Signal, 1)
	listening := make(chan net.Listener, 1)
	h := host{clock: testkit.NewManualClock(start), hangups: hangups,
		listen: func(network, address string) (net.Listener, error) {
			if network != "tcp" || address != loopback(7779) {
				return nil, fmt.Errorf("listening on %s %s, not on port 7779 on loopback", network, address)
			}
			listener, err := net.Listen("tcp", loopback(0))
			if err == nil {
				listening <- listener
			}
			return listener, err
		}}
	ctx, cancel := context.WithCancel(t.Context())
	defer cancel()
	var stderr bytes.Buffer // read once run has returned
	exited := make(chan int, 1)
	go func() { exited <- run(ctx, []string{"-instance", path}, &stderr, h) }()
	var address string
	select {
	case listener := <-listening:
		address = listener.Addr().String()
	case code := <-exited:
		t.Fatalf("exited %d:\n%s", code, stderr.String())
	}
	if got, want := information(t, address), bytes.TrimSpace(readTestdata(t, "nip11.json")); !bytes.Equal(got, want) {
		t.Errorf("the document is\n%s\nwant\n%s", got, want)
	}
	// The index starts empty: the command doesn't follow its relay yet.
	conn, err := ws.Dial(t.Context(), "ws://"+address+"/search", ws.DialOptions{Options: ws.Options{MaxMessage: 1 << 20}})
	if err != nil {
		t.Fatal(err)
	}
	send(t, conn, ws.Text, `["COUNT","c1",{"search":"drill"}]`)
	if got, want := receive(t, conn, 1), []string{`["COUNT","c1",{"count":0}]`}; !slices.Equal(got, want) {
		t.Errorf("got %q, want %q", got, want)
	}
	// A hangup loads the profile again: here one that serves each filter at most two events.
	edited := testProfile(t)
	edited["budget"] = map[string]any{"maxLimit": 2}
	writeFile(t, filepath.Join(filepath.Dir(path), "profiles", "search.json"), written(t, edited))
	hangups <- syscall.SIGHUP
	if got := information(t, address); !bytes.Contains(got, []byte(`"default_limit":2,"max_limit":2,`)) {
		t.Errorf("the document loaded again is\n%s", got)
	}
	// SIGINT or SIGTERM ends ctx: the relay closes its connections as going away, and the command exits 0.
	cancel()
	if _, _, err := conn.Read(); !isClose(err, ws.GoingAway) {
		t.Errorf("got %v, want a close going away", err)
	}
	if code := <-exited; code != 0 {
		t.Errorf("exited %d", code)
	}
	want := "search-relay: serving\n" +
		"search-relay: reload search.json: loaded again\n" +
		"search-relay: the index is rebuilt by the profile loaded again: 0 documents taken, 0 left out\n" +
		"search-relay: stopped\n"
	if got := stderr.String(); got != want {
		t.Errorf("wrote\n%s\nwant\n%s", got, want)
	}
}

func TestTheCommandRefusesWhatItCantRun(t *testing.T) {
	path := writeInstance(t, searchModule)
	noSearch := writeInstance(t, `{"module":"policy","data":"/var/lib/sample/policy","profile":"profiles/policy.json"}`)
	refusedProfile := writeInstance(t, searchModule)
	edited := testProfile(t)
	edited["v"] = 2
	writeFile(t, filepath.Join(filepath.Dir(refusedProfile), "profiles", "search.json"), written(t, edited))
	tests := []struct {
		name  string
		args  []string
		taken bool // the port is taken
		code  int
		wrote string
	}{
		{"no instance", nil, false, 2, "search-relay: -instance is required\n" + usage + "\n"},
		{"an argument that isn't a flag", []string{"-instance", path, "more"}, false, 2,
			"search-relay: an argument that isn't a flag\n" + usage + "\n"},
		{"a flag it doesn't take", []string{"-config", path}, false, 2,
			"search-relay: flag provided but not defined: -config\n" + usage + "\n"},
		{"an instance that isn't there", []string{"-instance", path + ".gone"}, false, 1,
			"search-relay: open " + path + ".gone: no such file or directory\n"},
		{"an instance that runs no search relay", []string{"-instance", noSearch}, false, 1,
			"search-relay: the instance runs no search relay\n"},
		{"a profile it refuses", []string{"-instance", refusedProfile}, false, 1,
			"search-relay: the profile is refused: $.v: " + string(unknownVersion) + "\n"},
		{"a port it can't listen on", []string{"-instance", path}, true, 1, "search-relay: the port is taken\n"},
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
			code := run(t.Context(), test.args, &stderr, host{clock: testkit.NewManualClock(start), listen: listen})
			if code != test.code {
				t.Errorf("exited %d, want %d", code, test.code)
			}
			if got := stderr.String(); got != test.wrote {
				t.Errorf("wrote\n%s\nwant\n%s", got, test.wrote)
			}
		})
	}
}
