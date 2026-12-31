package main

import (
	"encoding/json"
	"go/build"
	"os"
	"path/filepath"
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

// TestTheCommandOpensNoSocket: modctl reaches the worker's staff channel through the ssh program alone,
// which it runs with the session on the program's standard input and output (sshDial), so the member's machine opens
// no port for the channel, nor any socket of its own: no package the command is built from, its own, the module's or
// the standard library's, imports package net, which every socket of Go's goes through.
func TestTheCommandOpensNoSocket(t *testing.T) {
	const module = "github.com/noidme-git/NamusKit/relay"
	root, err := filepath.Abs(filepath.Join("..", ".."))
	if err != nil {
		t.Fatal(err)
	}
	importer := map[string]string{module + "/cmd/modctl": ""}
	for queue := []string{module + "/cmd/modctl"}; len(queue) > 0; queue = queue[1:] {
		path := queue[0]
		if path == "net" {
			t.Errorf("%s imports net, so the command may open a socket", importer[path])
			continue
		}
		var p *build.Package
		switch rest, isModules := strings.CutPrefix(path, module); {
		case isModules:
			p, err = build.Default.ImportDir(filepath.Join(root, filepath.FromSlash(rest)), 0)
		case path == "C" || strings.Contains(strings.Split(path, "/")[0], "."):
			continue // cgo's, and a module's the standard library holds in its vendor folder
		default:
			p, err = build.Default.Import(path, "", 0)
		}
		if err != nil {
			t.Fatalf("%s: %v", path, err)
		}
		for _, imported := range p.Imports {
			if _, seen := importer[imported]; !seen {
				importer[imported] = path
				queue = append(queue, imported)
			}
		}
	}
	if _, read := importer["os/exec"]; !read || len(importer) < 50 {
		t.Errorf("read %d packages, not os/exec among them, so the walk missed the command's own", len(importer))
	}
}
