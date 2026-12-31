package main

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"io/fs"
	"net/netip"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/seal"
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

// staffSeed works out the key that signs the requests of the member the tests' sessions are for, 7f3a.
const staffSeed = "staff member"

// npubOf is the npub of the key seed works out, as the staff channel's configuration names a member's key.
func npubOf(t *testing.T, seed string) string {
	t.Helper()
	npub, err := seal.EncodeNPub(nostrtest.NewSigner(seed).PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	return npub
}

// withControl serves the staff channel on socket, to one member, 7f3a, whose requests staffSeed's key signs.
func withControl(t *testing.T, socket string) edit {
	t.Helper()
	return edit{"mod-worker.json", []string{`"drafts": `, `"control": {"socket": "` + socket +
		`", "members": {"7f3a": "` + npubOf(t, staffSeed) + `"}}, "drafts": `}}
}

// signedBy is request as a line of the staff channel gives it: the content of an event of the channel's kind, made at
// the worker's time, signed by the key seed works out.
func signedBy(t *testing.T, r *running, seed, request string) string {
	t.Helper()
	event, err := nostrtest.NewSigner(seed).Sign(t.Context(), nostr.Event{CreatedAt: r.clock.Now().Unix(),
		Kind: staff.RequestKind, Content: request})
	if err != nil {
		t.Fatal(err)
	}
	raw, err := json.Marshal(event)
	if err != nil {
		t.Fatal(err)
	}
	return string(raw)
}

// staffLines are requests as the member 7f3a sends them on the staff channel: each signed by their key, a line each.
func staffLines(t *testing.T, r *running, requests ...string) string {
	t.Helper()
	var lines strings.Builder
	for _, request := range requests {
		lines.WriteString(signedBy(t, r, staffSeed, request) + "\n")
	}
	return lines.String()
}

// TestAMembersSessionCarriesTheirOrdersOverTheChannel: the bridge opens a session for the member it names on the
// worker's socket, which only the services' user may use, and carries the member's requests to the worker and its
// answers back, in order, until its input ends: here the queue, a move, made in the case journal by that member, and
// the case as it then stands. The session is counted.
func TestAMembersSessionCarriesTheirOrdersOverTheChannel(t *testing.T) {
	socket := shortSocket(t)
	r := openTestWorker(t, withControl(t, socket))
	file := openCase(t, r, report(t, r, "report-session", listing()), cases.Acknowledged)
	r.start()
	ticket := file.Number.String()
	requests := staffLines(t, r, `{"v":1,"op":"queue"}`, `{"v":1,"op":"ticket","ticket":"`+ticket+`","to":"reviewing"}`,
		`{"v":1,"op":"show","ticket":"`+ticket+`"}`)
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

// TestAMemberSignsTheirOwnRequests: the worker carries out a member's request only when the key the staff channel's
// configuration gives for them signed it: one signed by another key, even another member's, is refused, in words,
// and the session goes on.
func TestAMemberSignsTheirOwnRequests(t *testing.T) {
	socket := shortSocket(t)
	r := openTestWorker(t, withControl(t, socket))
	file := openCase(t, r, report(t, r, "report-signed", listing()), cases.Acknowledged)
	r.start()
	move := `{"v":1,"op":"ticket","ticket":"` + file.Number.String() + `","to":"reviewing"}`
	requests := signedBy(t, r, "another member", move) + "\n" + staffLines(t, r, `{"v":1,"op":"queue"}`)
	var out strings.Builder
	if err := bridge(t.Context(), socket, "7f3a", strings.NewReader(requests), &out); err != nil {
		t.Fatalf("bridge: %v", err)
	}
	answers := strings.Split(strings.TrimSpace(out.String()), "\n")
	refused := `{"v":1,"ok":false,"error":"$.pubkey: ` + string(staff.NotTheMembers) + `"}`
	if len(answers) != 2 || answers[0] != refused || !strings.HasPrefix(answers[1], `{"v":1,"ok":true`) {
		t.Fatalf("answered %q; want the move refused, then the queue", answers)
	}
	if got, _ := r.opened.book.Get(file.Number); got.Case.State() != cases.Acknowledged {
		t.Errorf("the case stands %s, want acknowledged: the move signed by another key ran", got.Case.State())
	}
}

// TestASessionForNoMemberIsRefused: a connection whose first line doesn't open a session for a member of staff, by
// an identity the case journal's rule takes and the staff channel's configuration lists, is answered with its refusal
// and closed, before any request is read.
func TestASessionForNoMemberIsRefused(t *testing.T) {
	socket := shortSocket(t)
	r := openTestWorker(t, withControl(t, socket))
	r.start()
	tests := []struct {
		opening string
		want    string
	}{
		{`{"v":1,"staff":"7f 3a"}`, string(notAMember)},
		{`{"v":1,"staff":"9b2c"}`, string(notListed)},
		{`{"v":1,"staff":""}`, string(notAMember)},
		{`{"v":1}`, string(notAMember)},
		{`{"v":2,"staff":"7f3a"}`, "$.v: " + string(staff.UnsupportedVersion)},
		{`{"v":1,"staff":"7f3a","as":"system:executor"}`, "$.as: " + string(strict.UnknownKey)},
		{`{"v":1,"op":"queue"}`, "$.op: " + string(strict.UnknownKey)},
	}
	for _, test := range tests {
		testkit.CheckSeeds(t, "FuzzOpenSession", []byte(test.opening+"\n"))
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
	r := openTestWorker(t, withControl(t, socket))
	r.start()
	var stdout, stderr strings.Builder
	if code := run(t.Context(), []string{"-config", r.path, "-control", "-staff", "7f3a"},
		strings.NewReader(staffLines(t, r, `{"v":1,"op":"queue"}`)), &stdout, &stderr); code != 0 ||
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
	r := openTestWorker(t, withControl(t, socket))
	r.start()
	in, feed := io.Pipe()
	answers, written := io.Pipe()
	defer feed.Close()
	ended := make(chan error, 1)
	go func() { ended <- bridge(context.Background(), socket, "7f3a", in, written) }()
	if _, err := feed.Write([]byte(staffLines(t, r, `{"v":1,"op":"queue"}`))); err != nil {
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

// listening gives the sockets the test's process listens on, by descriptor, each as its kind and address, such as
// "unix /tmp/s.sock", "tcp 192.0.2.1:8080" or "udp [::1]:53": a stream socket bound to an address with no peer, as a
// listener is (SO_ACCEPTCONN, which would say so, doesn't read on every system), and a datagram socket bound to an
// address.
func listening(t *testing.T) map[int]string {
	t.Helper()
	var limit syscall.Rlimit
	if err := syscall.Getrlimit(syscall.RLIMIT_NOFILE, &limit); err != nil {
		t.Fatal(err)
	}
	found := map[int]string{}
	for fd := range int(min(limit.Cur, 1<<16)) {
		address, err := syscall.Getsockname(fd)
		if err != nil {
			continue // not a socket, or not open
		}
		kind, err := syscall.GetsockoptInt(fd, syscall.SOL_SOCKET, syscall.SO_TYPE)
		if err != nil {
			continue
		}
		var network, at string
		switch a := address.(type) {
		case *syscall.SockaddrUnix:
			network, at = "unix", a.Name
		case *syscall.SockaddrInet4:
			network, at = "tcp", netip.AddrPortFrom(netip.AddrFrom4(a.Addr), uint16(a.Port)).String()
		case *syscall.SockaddrInet6:
			network, at = "tcp", netip.AddrPortFrom(netip.AddrFrom16(a.Addr), uint16(a.Port)).String()
		default:
			network, at = fmt.Sprintf("%T", address), "?"
		}
		if at == "" || strings.HasSuffix(at, ":0") {
			continue // bound to nothing, as a connection's own end is
		}
		if kind == syscall.SOCK_STREAM {
			if _, err := syscall.Getpeername(fd); err != syscall.ENOTCONN {
				continue // a connection
			}
		} else {
			network = map[string]string{"unix": "unixgram", "tcp": "udp"}[network]
		}
		found[fd] = network + " " + at
	}
	return found
}

// TestTheStaffChannelListensOnItsSocketAlone: the staff channel, which a member's modctl reaches through SSH and the
// bridge, listens on the worker's Unix socket alone, which package control makes its owner's alone (mode 0600), in a
// folder its owner's alone (0700): while a member's session runs over the bridge, neither the worker nor the bridge
// listens on any other socket, or on a network port.
func TestTheStaffChannelListensOnItsSocketAlone(t *testing.T) {
	before := listening(t)
	socket := shortSocket(t)
	r := openTestWorker(t, withControl(t, socket))
	r.start()
	in, feed := io.Pipe()
	answers, written := io.Pipe()
	ended := make(chan error, 1)
	go func() { ended <- bridge(context.Background(), socket, "7f3a", in, written) }()
	if _, err := feed.Write([]byte(staffLines(t, r, `{"v":1,"op":"queue"}`))); err != nil {
		t.Fatal(err)
	}
	read := bufio.NewReader(answers)
	if line, err := read.ReadString('\n'); err != nil || line != `{"v":1,"ok":true}`+"\n" {
		t.Fatalf("the session answered %q (%v), want the empty queue", line, err)
	}
	go func() { _, _ = io.Copy(io.Discard, read) }()

	var opened []string
	for fd, address := range listening(t) {
		if before[fd] != address {
			opened = append(opened, address)
		}
	}
	slices.Sort(opened)
	if want := []string{"unix " + socket}; !slices.Equal(opened, want) {
		t.Errorf("as a session runs, the worker and the bridge listen on %q, want %q alone", opened, want)
	}
	for path, want := range map[string]fs.FileMode{socket: 0o600, filepath.Dir(socket): 0o700} {
		if info, err := os.Lstat(path); err != nil || info.Mode().Perm() != want {
			t.Errorf("%s: %v (%v), want mode %04o", filepath.Base(path), info.Mode(), err, want)
		}
	}
	_ = feed.Close()
	if err := <-ended; err != nil {
		t.Errorf("the bridge ended with %v, want the session over", err)
	}
}
