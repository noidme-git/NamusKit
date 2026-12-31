package control_test

import (
	"bufio"
	"context"
	"errors"
	"io/fs"
	"net"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// The client gives each op as the seam that does it.
var (
	_ contract.Evicter        = (*control.Client)(nil)
	_ contract.BlobRemover    = (*control.Client)(nil)
	_ contract.Reconciler     = (*control.Client)(nil)
	_ contract.HealthReporter = (*control.Client)(nil)
)

// The events, addresses, keys and blobs the tests name, made up for them.
var (
	listingID = "e1" + strings.Repeat("0", 62)
	seller    = "a7" + strings.Repeat("0", 62)
	photo     = "9f" + strings.Repeat("0", 62)
	listing   = "30402:" + seller + ":bike-42"
)

// privateFolder makes a folder only its owner may use, which goes when the test ends. Its path is short, since a
// socket's path must fit in about a hundred bytes, which a test's own temporary folder may not leave room for.
func privateFolder(t *testing.T) string {
	t.Helper()
	dir, err := os.MkdirTemp("", "control")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.RemoveAll(dir) })
	return dir
}

// service is the fakes a test's socket routes its ops to, all recording into one Calls.
type service struct {
	calls      contracttest.Calls
	evicter    contracttest.Evicter
	blobs      contracttest.BlobRemover
	reconciler contracttest.Reconciler
	health     contracttest.HealthReporter
}

// newService makes the fakes, with every one recording into the service's Calls.
func newService() *service {
	s := &service{}
	s.evicter.Calls = &s.calls
	s.blobs.Calls = &s.calls
	s.reconciler.Calls = &s.calls
	s.health.Calls = &s.calls
	return s
}

// mux routes every op to the service's fakes.
func (s *service) mux() control.Mux {
	return control.Mux{Evicter: &s.evicter, BlobRemover: &s.blobs, Reconciler: &s.reconciler,
		HealthReporter: &s.health}
}

// serve listens at path with mux and serves until the test ends.
func serve(t *testing.T, path string, mux control.Mux) {
	t.Helper()
	server, err := control.Listen(path, mux, control.Options{})
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	served := make(chan error, 1)
	go func() { served <- server.Serve(ctx) }()
	t.Cleanup(func() {
		cancel()
		if err := <-served; err != nil {
			t.Errorf("serve: %v", err)
		}
	})
}

// exchange sends line, and a newline, on a connection of its own to the socket at path, and returns the answer's
// line, without its newline. FuzzRespond's seeds hold each line it sends.
func exchange(t *testing.T, path, line string) string {
	t.Helper()
	testkit.CheckSeeds(t, "FuzzRespond", []byte(line))
	conn, err := net.Dial("unix", path)
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	if _, err := conn.Write([]byte(line + "\n")); err != nil {
		t.Fatal(err)
	}
	answer, err := bufio.NewReader(conn).ReadString('\n')
	if err != nil {
		t.Fatalf("reading the answer to %s: %v", line, err)
	}
	return strings.TrimSuffix(answer, "\n")
}

func TestARequestReachesItsHandler(t *testing.T) {
	takedown := contract.Eviction{IDs: []string{listingID}, Addresses: []string{listing}, Keys: []string{seller},
		Hashes: []string{photo}}
	tests := []struct {
		name  string
		call  func(ctx context.Context, client *control.Client) error
		want  contracttest.Call
		check func(t *testing.T, s *service)
	}{
		{"evict", func(ctx context.Context, client *control.Client) error {
			return client.Evict(ctx, takedown)
		}, contracttest.Call{Fake: "evicter", Method: "Evict"}, func(t *testing.T, s *service) {
			if got := s.evicter.Evicted(); len(got) != 1 || !reflect.DeepEqual(got[0], takedown) {
				t.Errorf("evicted %v, want %v", got, takedown)
			}
		}},
		{"delete-blob", func(ctx context.Context, client *control.Client) error {
			return client.DeleteBlob(ctx, photo)
		}, contracttest.Call{Fake: "blob-remover", Method: "DeleteBlob"}, func(t *testing.T, s *service) {
			if got := s.blobs.Deleted(); !slices.Equal(got, []string{photo}) {
				t.Errorf("deleted %v", got)
			}
		}},
		{"quarantine", func(ctx context.Context, client *control.Client) error {
			return client.Quarantine(ctx, photo)
		}, contracttest.Call{Fake: "blob-remover", Method: "Quarantine"}, func(t *testing.T, s *service) {
			if got := s.blobs.Quarantined(); !slices.Equal(got, []string{photo}) {
				t.Errorf("quarantined %v", got)
			}
		}},
		{"reconcile", func(ctx context.Context, client *control.Client) error {
			return client.Reconcile(ctx)
		}, contracttest.Call{Fake: "reconciler", Method: "Reconcile"}, func(t *testing.T, s *service) {
			if s.reconciler.Runs() != 1 {
				t.Errorf("reconciled %d times", s.reconciler.Runs())
			}
		}},
		{"health", func(ctx context.Context, client *control.Client) error {
			health, err := client.Health(ctx)
			if err == nil && health != (contract.Health{State: "rebuilding"}) {
				t.Errorf("health %v, want the reporter's", health)
			}
			return err
		}, contracttest.Call{Fake: "health", Method: "Health"}, func(t *testing.T, s *service) {
			if s.health.Asked() != 1 {
				t.Errorf("asked %d times", s.health.Asked())
			}
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			s := newService()
			s.health.Answer = func() (contract.Health, error) { return contract.Health{State: "rebuilding"}, nil }
			path := filepath.Join(privateFolder(t), "search.sock")
			serve(t, path, s.mux())
			if err := test.call(t.Context(), control.NewClient(path)); err != nil {
				t.Fatal(err)
			}
			if got := s.calls.List(); !slices.Equal(got, []contracttest.Call{test.want}) {
				t.Errorf("calls %v, want %v", got, test.want)
			}
			test.check(t, s)
		})
	}
}

func TestAnUnknownOpIsRefused(t *testing.T) {
	s := newService()
	path := filepath.Join(privateFolder(t), "search.sock")
	serve(t, path, control.Mux{Evicter: &s.evicter})
	refused := `{"v":1,"ok":false,"error":"not an op this socket takes"}`
	for _, line := range []string{`{"v":1,"op":"purge-everything"}`, `{"v":1,"op":"EVICT","ids":["` + listingID + `"]}`,
		`{"v":1,"op":""}`, `{"v":1}`, `{"v":1,"op":"quarantine","hash":"` + photo + `"}`} {
		if got := exchange(t, path, line); got != refused {
			t.Errorf("%s: answered %s, want %s", line, got, refused)
		}
	}

	client := control.NewClient(path)
	ctx := t.Context()
	errs := []error{client.DeleteBlob(ctx, photo), client.Quarantine(ctx, photo), client.Reconcile(ctx)}
	_, err := client.Health(ctx)
	for index, err := range append(errs, err) {
		if !errors.Is(err, control.UnknownOp) {
			t.Errorf("op %d on a socket that doesn't route it: %v, want %q", index, err, control.UnknownOp)
		}
	}
	if got := s.calls.List(); len(got) != 0 {
		t.Errorf("a refused op reached a handler: %v", got)
	}
	if err := client.Evict(ctx, contract.Eviction{IDs: []string{listingID}}); err != nil {
		t.Errorf("an op the socket routes: %v", err)
	}
}

func TestTheModesAreChecked(t *testing.T) {
	t.Run("Listen makes a private folder and a private socket", func(t *testing.T) {
		path := filepath.Join(privateFolder(t), "run", "relay", "search.sock")
		serve(t, path, control.Mux{})
		for _, check := range []struct {
			path string
			want fs.FileMode
		}{{filepath.Dir(path), fs.ModeDir | 0o700}, {filepath.Dir(filepath.Dir(path)), fs.ModeDir | 0o700},
			{path, fs.ModeSocket | 0o600}} {
			info, err := os.Lstat(check.path)
			if err != nil {
				t.Fatal(err)
			}
			if got := info.Mode() & (fs.ModeType | fs.ModePerm); got != check.want {
				t.Errorf("%s: mode %v, want %v", check.path, got, check.want)
			}
		}
	})

	for _, mode := range []fs.FileMode{0o750, 0o755, 0o710, 0o701, 0o707, 0o777} {
		t.Run("Listen refuses a folder of mode "+mode.String(), func(t *testing.T) {
			dir := filepath.Join(privateFolder(t), "run")
			if err := os.Mkdir(dir, 0o700); err != nil {
				t.Fatal(err)
			}
			if err := os.Chmod(dir, mode); err != nil {
				t.Fatal(err)
			}
			path := filepath.Join(dir, "search.sock")
			if _, err := control.Listen(path, control.Mux{}, control.Options{}); !errors.Is(err, control.OpenFolder) {
				t.Errorf("listened in a folder of mode %v: %v, want %q", mode, err, control.OpenFolder)
			}
			if _, err := os.Lstat(path); !errors.Is(err, fs.ErrNotExist) {
				t.Errorf("made a socket in a folder it refused: %v", err)
			}
		})
	}

	t.Run("Listen refuses a link in the folder's place", func(t *testing.T) {
		root := privateFolder(t)
		if err := os.Mkdir(filepath.Join(root, "real"), 0o700); err != nil {
			t.Fatal(err)
		}
		if err := os.Symlink(filepath.Join(root, "real"), filepath.Join(root, "run")); err != nil {
			t.Fatal(err)
		}
		_, err := control.Listen(filepath.Join(root, "run", "search.sock"), control.Mux{}, control.Options{})
		if !errors.Is(err, control.OpenFolder) {
			t.Errorf("listened through a link: %v, want %q", err, control.OpenFolder)
		}
	})

	t.Run("the client refuses a socket others may reach", func(t *testing.T) {
		s := newService()
		dir := filepath.Join(privateFolder(t), "run")
		path := filepath.Join(dir, "search.sock")
		serve(t, path, s.mux())
		client := control.NewClient(path)

		if err := os.Chmod(path, 0o660); err != nil {
			t.Fatal(err)
		}
		if err := client.Reconcile(t.Context()); !errors.Is(err, control.OpenSocket) {
			t.Errorf("a socket of mode 0660: %v, want %q", err, control.OpenSocket)
		}
		if err := os.Chmod(path, 0o600); err != nil {
			t.Fatal(err)
		}
		if err := os.Chmod(dir, 0o711); err != nil {
			t.Fatal(err)
		}
		if err := client.Reconcile(t.Context()); !errors.Is(err, control.OpenFolder) {
			t.Errorf("a folder of mode 0711: %v, want %q", err, control.OpenFolder)
		}
		if err := os.Chmod(dir, 0o700); err != nil {
			t.Fatal(err)
		}
		if err := client.Reconcile(t.Context()); err != nil {
			t.Errorf("both private again: %v", err)
		}
		if s.reconciler.Runs() != 1 {
			t.Errorf("reconciled %d times, want once: the client sent to a socket it refused", s.reconciler.Runs())
		}
	})

	t.Run("a folder and a socket another user owns are refused", func(t *testing.T) {
		// A test can't make a file another user owns, so it takes another user to be the program's: to it, the
		// program's own folder and socket are another user's, as an impostor's would be to the program. Root, which
		// the modes let past, is such a user too.
		someoneElse := os.Geteuid() + 1
		dir := filepath.Join(privateFolder(t), "run")
		path := filepath.Join(dir, "search.sock")
		if _, err := control.ListenAs(path, control.Mux{}, control.Options{}, someoneElse); !errors.Is(err,
			control.ForeignOwner) {
			t.Errorf("listened in a folder another user owns: %v, want %q", err, control.ForeignOwner)
		}
		if _, err := os.Lstat(path); !errors.Is(err, fs.ErrNotExist) {
			t.Errorf("made a socket in a folder it refused: %v", err)
		}
		s := newService()
		serve(t, path, s.mux())
		if err := control.NewClientAs(path, someoneElse).Reconcile(t.Context()); !errors.Is(err, control.ForeignOwner) {
			t.Errorf("a socket another user owns: %v, want %q", err, control.ForeignOwner)
		}
		if err := control.NewClient(path).Reconcile(t.Context()); err != nil {
			t.Errorf("the program's own socket: %v", err)
		}
		if s.reconciler.Runs() != 1 {
			t.Errorf("reconciled %d times, want once: the client sent to a socket it refused", s.reconciler.Runs())
		}
	})

	t.Run("the client refuses a file that isn't a socket", func(t *testing.T) {
		path := filepath.Join(privateFolder(t), "search.sock")
		if err := os.WriteFile(path, nil, 0o600); err != nil {
			t.Fatal(err)
		}
		if err := control.NewClient(path).Reconcile(t.Context()); !errors.Is(err, control.NotASocket) {
			t.Errorf("a plain file: %v, want %q", err, control.NotASocket)
		}
	})
}
