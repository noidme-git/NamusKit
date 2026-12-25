package main

import (
	"encoding/json"
	"os"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/staff"
)

// TestTheSSHCommandCarriesTheSession: the configured ssh command, run as a process, carries the session: its standard
// input takes the requests, its standard output gives the answers, and the session ends as its input does. A command
// that ends before it answers fails the run, saying the session ended before the worker answered, and how the command
// ended. The test binary stands in for ssh and the worker behind it.
func TestTheSSHCommandCarriesTheSession(t *testing.T) {
	program, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	command, err := json.Marshal([]string{program, "-test.run=^$"})
	if err != nil {
		t.Fatal(err)
	}
	f := newFixture(t, &fakeDesk{})
	f.config = configured(t, `{"v":1,"ssh":`+string(command)+`,"key":"member.key"}`)
	var sshSays strings.Builder

	t.Setenv(standInVariable, "worker")
	got := f.runWith(t, sshDial(&sshSays), "approve", number.String())
	if got.status != 0 || normalized(got.stdout) != number.String()+": approved" {
		t.Errorf("exited %d, saying %q and %q; want 0, saying the case is approved", got.status, got.stdout,
			got.stderr)
	}

	t.Setenv(standInVariable, "broken")
	broken := f.runWith(t, sshDial(&sshSays), "approve", number.String())
	if broken.status != 1 || !strings.Contains(broken.stderr, string(staff.NoAnswer)) ||
		!strings.Contains(broken.stderr, "exit status 255") {
		t.Errorf("with a command that ends first, exited %d, saying %q; want 1, saying the session ended, and how",
			broken.status, broken.stderr)
	}
}
