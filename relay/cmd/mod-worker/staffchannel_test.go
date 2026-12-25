package main

import (
	"bufio"
	"context"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/staff"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// shortSocket is a socket's path in a new folder of the system's temporary one: short enough for a Unix socket,
// whose path the system bounds at about a hundred bytes.
func shortSocket(t *testing.T) string {
	t.Helper()
	dir, err := os.MkdirTemp("", "mw")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.RemoveAll(dir) })
	return filepath.Join(dir, "staff", "s.sock")
}

// withControl serves the staff channel on socket.
func withControl(socket string) edit {
	return edit{"mod-worker.json", []string{`"drafts": `, `"control": {"socket": "` + socket + `"}, "drafts": `}}
}

// TestAMembersSessionCarriesTheirOrdersOverTheChannel: the bridge opens a session for the member it names on the
// worker's socket, which only the services' user may use, and carries the member's requests to the worker and its
// answers back, in order, until its input ends: here the queue, a move, made in the case journal by that member, and
// the case as it then stands. The session is counted.
func TestAMembersSessionCarriesTheirOrdersOverTheChannel(t *testing.T) {
	socket := shortSocket(t)
	r := openTestWorker(t, withControl(socket))
	file := openCase(t, r, report(t, r, "report-session", listing()), cases.Acknowledged)
	r.start()
	ticket := file.Number.String()
	requests := `{"v":1,"op":"queue"}` + "\n" + `{"v":1,"op":"ticket","ticket":"` + ticket + `","to":"reviewing"}` + "\n" +
		`{"v":1,"op":"show","ticket":"` + ticket + `"}` + "\n"
	var out strings.Builder
	if err := bridge(t.Context(), socket, "7f3a", strings.NewReader(requests), &out); err != nil {
		t.Fatalf("bridge: %v", err)
	}
	answers := strings.Split(strings.TrimSpace(out.String()), "\n")
	if len(answers) != 3 || !strings.HasPrefix(answers[0], `{"v":1,"ok":true,"queue":[{"ticket":"`+ticket+`"`) ||
		answers[1] != `{"v":1,"ok":true}` || !strings.Contains(answers[2], `{"state":"reviewing","at":`) {
		t.Fatalf("answered %q; want the queue, the move done, and the case under review", answers)
	}
	if line := lastLine(t, filepath.Join(r.dir, "data", casesFolder, casesFile)); line.Actor != member ||
		line.Op != "move" {
		t.Errorf("the journal's last change is a %q by %q, want the move by %s", line.Op, line.Actor, member)
	}
	if r.tally.of("staff.sessions") != 1 {
		t.Errorf("counted %d sessions, want one", r.tally.of("staff.sessions"))
	}
}

// TestASessionForNoMemberIsRefused: a connection whose first line doesn't open a session for a member of staff, by
// an identity the case journal's rule takes, is answered with its refusal and closed, before any request is read.
func TestASessionForNoMemberIsRefused(t *testing.T) {
	socket := shortSocket(t)
	r := openTestWorker(t, withControl(socket))
	r.start()
	tests := []struct {
		opening string
		want    string
	}{
		{`{"v":1,"staff":"7f 3a"}`, string(notAMember)},
		{`{"v":1,"staff":""}`, string(notAMember)},
		{`{"v":1}`, string(notAMember)},
		{`{"v":2,"staff":"7f3a"}`, "$.v: " + string(staff.UnsupportedVersion)},
		{`{"v":1,"staff":"7f3a","as":"system:executor"}`, "$.as: " + string(strict.UnknownKey)},
		{`{"v":1,"op":"queue"}`, "$.op: " + string(strict.UnknownKey)},
	}
	for _, test := range tests {
		conn, err := control.DialSocket(t.Context(), socket)
		if err != nil {
			t.Fatal(err)
		}
		_, err = conn.Write([]byte(test.opening + "\n"))
		answer, readErr := io.ReadAll(conn)
		_ = conn.Close()
		if err != nil || readErr != nil {
			t.Fatalf("for %s: %v, %v", test.opening, err, readErr)
		}
		var refusal struct {
			V     int    `json:"v"`
			OK    bool   `json:"ok"`
			Error string `json:"error"`
		}
		if lines := strings.Split(strings.TrimSpace(string(answer)), "\n"); len(lines) != 1 ||
			strict.Decode([]byte(lines[0]), &refusal) != nil || refusal.OK || refusal.Error != test.want {
			t.Errorf("for %s, answered %q; want the refusal %q alone", test.opening, answer, test.want)
		}
	}
	if r.tally.of("staff.sessions") != 0 {
		t.Errorf("counted %d sessions, want none", r.tally.of("staff.sessions"))
	}
}

// TestTheCommandBridgesASessionForAMember: "mod-worker -config <file> -control -staff <member>" carries a session
// between its standard input and output and the staff channel its configuration serves, exit 0; -control and -staff
// go together, with a member's identity, or it's a usage error, exit 2; and a configuration that serves no staff
// channel stops it, exit 1, saying why.
func TestTheCommandBridgesASessionForAMember(t *testing.T) {
	socket := shortSocket(t)
	r := openTestWorker(t, withControl(socket))
	r.start()
	var stdout, stderr strings.Builder
	if code := run(t.Context(), []string{"-config", r.path, "-control", "-staff", "7f3a"},
		strings.NewReader(`{"v":1,"op":"queue"}`+"\n"), &stdout, &stderr); code != 0 ||
		stdout.String() != `{"v":1,"ok":true}`+"\n" {
		t.Errorf("run = %d, wrote %q (%q); want 0 and the empty queue", code, stdout.String(), stderr.String())
	}
	for _, args := range [][]string{{"-config", r.path, "-control"}, {"-config", r.path, "-staff", "7f3a"},
		{"-config", r.path, "-control", "-staff", "7f 3a"}, {"-config", r.path, "-control", "-staff", ""}} {
		var out strings.Builder
		if code := run(t.Context(), args, strings.NewReader(""), io.Discard, &out); code != 2 ||
			!strings.Contains(out.String(), "usage: mod-worker -config <file>") {
			t.Errorf("run(%q) = %d, %q; want 2 and the usage", args, code, out.String())
		}
	}
	plain := writeSetting(t, testkit.TempDir(t, nil))
	var out strings.Builder
	if code := run(t.Context(), []string{"-config", plain, "-control", "-staff", "7f3a"}, strings.NewReader(""),
		io.Discard, &out); code != 1 || out.String() != "mod-worker: "+errNoChannel.Error()+"\n" {
		t.Errorf("run with no staff channel = %d, %q; want 1 and why", code, out.String())
	}
}

// TestAWorkerThatStopsEndsItsSessions: a session still open as the worker stops is ended, so the bridge returns,
// and the worker closes its stores.
func TestAWorkerThatStopsEndsItsSessions(t *testing.T) {
	socket := shortSocket(t)
	r := openTestWorker(t, withControl(socket))
	r.start()
	in, feed := io.Pipe()
	answers, written := io.Pipe()
	defer feed.Close()
	ended := make(chan error, 1)
	go func() { ended <- bridge(context.Background(), socket, "7f3a", in, written) }()
	if _, err := feed.Write([]byte(`{"v":1,"op":"queue"}` + "\n")); err != nil {
		t.Fatal(err)
	}
	if line, err := bufio.NewReader(answers).ReadString('\n'); err != nil || line != `{"v":1,"ok":true}`+"\n" {
		t.Fatalf("the session answered %q (%v), want the empty queue", line, err)
	}
	r.stop()
	select {
	case <-ended:
	case <-time.After(10 * time.Second):
		t.Fatal("the session outlived the worker")
	}
	if _, err := os.Lstat(socket); !os.IsNotExist(err) {
		t.Errorf("the socket is still there once the worker stopped: %v", err)
	}
}
