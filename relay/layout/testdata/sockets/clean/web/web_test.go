package web

import (
	"net"
	"path/filepath"
	"testing"
)

// A test listens as it likes: the rule reads only a package's non-test files.
func TestListen(t *testing.T) {
	listener, err := net.Listen("unix", filepath.Join(t.TempDir(), "web.sock"))
	if err != nil {
		t.Fatal(err)
	}
	listener.Close()
}
