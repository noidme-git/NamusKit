package control_test

import (
	"bufio"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"testing"

	"github.com/noidme-git/NamusKit/relay/control"
)

// TestAPrivateSocketCarriesAProtocolOfItsOwn: ListenSocket makes a socket only its owner may use, as Listen does, for
// a service that speaks a protocol of its own over it, and DialSocket reaches it, once it has checked the socket and
// its folder as a Client does; the connection carries bytes both ways. Each refuses what Listen and a Client refuse:
// a folder others may use, a socket a server answers on, a socket others may reach, and a file that isn't a socket.
func TestAPrivateSocketCarriesAProtocolOfItsOwn(t *testing.T) {
	path := filepath.Join(privateFolder(t), "run", "worker.sock")
	listener, err := control.ListenSocket(path)
	if err != nil {
		t.Fatalf("ListenSocket: %v", err)
	}
	defer listener.Close()
	for _, check := range []struct {
		path string
		want fs.FileMode
	}{{filepath.Dir(path), fs.ModeDir | 0o700}, {path, fs.ModeSocket | 0o600}} {
		info, err := os.Lstat(check.path)
		if err != nil {
			t.Fatal(err)
		}
		if got := info.Mode() & (fs.ModeType | fs.ModePerm); got != check.want {
			t.Errorf("%s: mode %v, want %v", check.path, got, check.want)
		}
	}
	echoed := make(chan error, 1)
	go func() {
		conn, err := listener.Accept()
		if err != nil {
			echoed <- err
			return
		}
		defer conn.Close()
		line, err := bufio.NewReader(conn).ReadString('\n')
		if err == nil {
			_, err = conn.Write([]byte("echo " + line))
		}
		echoed <- err
	}()
	conn, err := control.DialSocket(t.Context(), path)
	if err != nil {
		t.Fatalf("DialSocket: %v", err)
	}
	defer conn.Close()
	if _, err := conn.Write([]byte("hello\n")); err != nil {
		t.Fatal(err)
	}
	answer, err := bufio.NewReader(conn).ReadString('\n')
	if err != nil || answer != "echo hello\n" || <-echoed != nil {
		t.Errorf("the connection carried %q (%v), want the line echoed", answer, err)
	}

	if _, err := control.ListenSocket(path); !errors.Is(err, control.InUse) {
		t.Errorf("ListenSocket on a socket a server answers on = %v, want %q", err, control.InUse)
	}
	if err := os.Chmod(path, 0o660); err != nil {
		t.Fatal(err)
	}
	if _, err := control.DialSocket(t.Context(), path); !errors.Is(err, control.OpenSocket) {
		t.Errorf("DialSocket to a socket of mode 0660 = %v, want %q", err, control.OpenSocket)
	}
	if err := os.Chmod(filepath.Dir(path), 0o711); err != nil {
		t.Fatal(err)
	}
	if _, err := control.DialSocket(t.Context(), path); !errors.Is(err, control.OpenFolder) {
		t.Errorf("DialSocket in a folder of mode 0711 = %v, want %q", err, control.OpenFolder)
	}
	if _, err := control.ListenSocket(filepath.Join(filepath.Dir(path), "other.sock")); !errors.Is(err,
		control.OpenFolder) {
		t.Errorf("ListenSocket in a folder of mode 0711 = %v, want %q", err, control.OpenFolder)
	}
	plain := filepath.Join(privateFolder(t), "plain.sock")
	if err := os.WriteFile(plain, nil, 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := control.DialSocket(t.Context(), plain); !errors.Is(err, control.NotASocket) {
		t.Errorf("DialSocket to a plain file = %v, want %q", err, control.NotASocket)
	}
}
