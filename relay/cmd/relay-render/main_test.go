package main

import (
	"bytes"
	"context"
	"errors"
	"go/ast"
	"go/parser"
	"go/token"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/render"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// runVariable is the environment variable that makes the test binary run the program, with the arguments it's given,
// rather than the tests.
const runVariable = "RELAY_RENDER_TEST_RUN"

// TestMain runs the tests, or, in a process a test starts with runVariable set, the program itself, so each test runs
// the program as an operator's script does: its flags, its output, its exit status and the folders it writes.
func TestMain(m *testing.M) {
	if os.Getenv(runVariable) == "1" {
		main()
	}
	os.Exit(m.Run())
}

// guard is how long a program a test starts may run before it's stopped, which fails the test: far longer than any
// render takes.
const guard = 2 * time.Minute

// ran is what a run of the program gave: its exit status, and what it wrote to standard output and standard error.
type ran struct {
	status         int
	stdout, stderr string
}

// runRender runs the program in a process of its own with args, stopping it at the guard.
func runRender(t *testing.T, args ...string) ran {
	t.Helper()
	running, stop := context.WithTimeout(t.Context(), guard)
	defer stop()
	command := exec.CommandContext(running, os.Args[0], args...)
	command.Env = append(os.Environ(), runVariable+"=1")
	var stdout, stderr bytes.Buffer
	command.Stdout, command.Stderr = &stdout, &stderr
	if err := command.Run(); err != nil {
		if _, exited := errors.AsType[*exec.ExitError](err); !exited {
			t.Fatal(err)
		}
	}
	return ran{command.ProcessState.ExitCode(), stdout.String(), stderr.String()}
}

// The instance the tests render, and its write policy's profile: a relay on one hostname, which prunes gift wraps
// after a week, and the policy, which takes text notes alone.
const (
	miniInstance = `{"v":1,"name":"mini","host":{"provider":"p","region":"r","size":"s"},` +
		`"hostnames":["relay.example.org"],"modules":[` +
		`{"module":"relay","data":"/var/lib/mini/relay","port":7777,` +
		`"route":{"hostname":"relay.example.org","path":"/"},` +
		`"retention":{"events":[{"kinds":[1059],"after":"7d"}]}},` +
		`{"module":"policy","data":"/var/lib/mini/policy","profile":"profiles/policy.json"}]}`
	policyProfile = `{"v":1,"rules":[{"rule":"kinds","options":{"accept":[1]}}]}`
)

// instanceFile writes an instance file holding text, and the policy's profile beside it, in a folder of their own,
// and gives the instance file's path.
func instanceFile(t *testing.T, text string) string {
	t.Helper()
	return instanceWith(t, text, policyProfile)
}

// instanceWith writes an instance file holding text, and beside it the policy's profile, holding profile, in a folder
// of their own, and gives the instance file's path.
func instanceWith(t *testing.T, text, profile string) string {
	t.Helper()
	folder := testkit.TempDir(t, map[string]string{"mini.json": text, "profiles/policy.json": profile})
	return filepath.Join(folder, "mini.json")
}

// rendered is what package render gives for the instance in the file at path, read from its folder.
func rendered(t *testing.T, path string) []render.File {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	in, err := instance.Parse(data)
	if err != nil {
		t.Fatal(err)
	}
	files, err := render.Render(in, os.DirFS(filepath.Dir(path)))
	if err != nil {
		t.Fatal(err)
	}
	return files
}

// filesIn reads every file under folder, sorted by path: its path under folder, with slashes, its permissions and
// what it holds.
func filesIn(t *testing.T, folder string) []render.File {
	t.Helper()
	var files []render.File
	err := filepath.WalkDir(folder, func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() {
			return err
		}
		info, err := entry.Info()
		if err != nil {
			return err
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		name, err := filepath.Rel(folder, path)
		files = append(files, render.File{Path: filepath.ToSlash(name), Mode: info.Mode().Perm(), Data: data})
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	slices.SortFunc(files, func(a, b render.File) int { return strings.Compare(a.Path, b.Path) })
	return files
}

// writeFiles writes files under folder, each at its path with its permissions, making the folders on the way.
func writeFiles(t *testing.T, folder string, files []render.File) {
	t.Helper()
	for _, file := range files {
		path := filepath.Join(folder, filepath.FromSlash(file.Path))
		if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, file.Data, file.Mode); err != nil {
			t.Fatal(err)
		}
		if err := os.Chmod(path, file.Mode); err != nil { // whatever the umask
			t.Fatal(err)
		}
	}
}

// checkSameFiles fails the test unless got and want, each sorted by path, are the same files: each path, its
// permissions and its bytes. It shows how they differ as render.Diff gives it.
func checkSameFiles(t *testing.T, got, want []render.File) {
	t.Helper()
	same := len(got) == len(want)
	for index := 0; same && index < len(got); index++ {
		same = got[index].Path == want[index].Path && got[index].Mode == want[index].Mode &&
			bytes.Equal(got[index].Data, want[index].Data)
	}
	if !same {
		t.Errorf("the files differ from those wanted:\n%s", render.Diff(want, got))
	}
}

func TestWritesTheRenderToAFolder(t *testing.T) {
	tests := []struct {
		name string
		out  func(t *testing.T) string
	}{
		{"one that isn't there yet, with the folders on its way", func(t *testing.T) string {
			return filepath.Join(t.TempDir(), "renders", "mini")
		}},
		{"an empty one", func(t *testing.T) string { return t.TempDir() }},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			path, out := instanceFile(t, miniInstance), test.out(t)
			got := runRender(t, "-instance", path, "-out", out)
			if got.status != 0 || got.stdout != "" || got.stderr != "" {
				t.Fatalf("status %d, output %q, errors %q; want 0 and none", got.status, got.stdout, got.stderr)
			}
			want := rendered(t, path)
			checkSameFiles(t, filesIn(t, out), want)
			if !slices.ContainsFunc(want, func(f render.File) bool { return f.Mode == 0o755 }) {
				t.Error("the render the test checks has no program in it, so it shows no mode but 0644 kept")
			}
		})
	}
}

func TestASecondRenderAgainstTheFirstShowsNoDiff(t *testing.T) {
	// The dry run of an instance that hasn't changed shows no diff: the render is the same in another process, its
	// files are written as they're read back, and the folder compared with is read as it's written.
	path, first, second := instanceFile(t, miniInstance), t.TempDir(), t.TempDir()
	if got := runRender(t, "-instance", path, "-out", first); got.status != 0 {
		t.Fatalf("the first render: status %d, errors %q", got.status, got.stderr)
	}
	got := runRender(t, "-instance", path, "-out", second, "-against", first)
	if got.status != 0 || got.stdout != "" || got.stderr != "" {
		t.Errorf("status %d, output %q, errors %q; want 0 and none", got.status, got.stdout, got.stderr)
	}
	checkSameFiles(t, filesIn(t, second), filesIn(t, first))
}

func TestPrintsHowTheRenderDiffersFromAFolder(t *testing.T) {
	path := instanceFile(t, miniInstance)
	const (
		conf   = "host/opt/relay/mini/strfry.conf"
		plugin = "host/opt/relay/mini/policy-plugin"
		routes = "tunnel/routes.json"
		old    = "host/etc/systemd/system/mini-old.service"
	)
	// The files as they are: the render, but strfry.conf on another port, the plugin not a program, no routes, and
	// a unit the instance no longer runs.
	var existing []render.File
	for _, file := range rendered(t, path) {
		switch file.Path {
		case conf:
			file.Data = bytes.Replace(file.Data, []byte("port = 7777"), []byte("port = 7000"), 1)
		case plugin:
			file.Mode = 0o644
		case routes:
			continue
		}
		existing = append(existing, file)
	}
	existing = append(existing, render.File{Path: old, Mode: 0o644, Data: []byte("[Unit]\n")})
	against, out := t.TempDir(), t.TempDir()
	writeFiles(t, against, existing)
	held := filesIn(t, against)

	got := runRender(t, "-instance", path, "-out", out, "-against", against)
	if got.status != 1 || got.stderr != "" {
		t.Fatalf("status %d, errors %q; want 1 and none", got.status, got.stderr)
	}
	if want := string(render.Diff(held, rendered(t, path))); got.stdout != want {
		t.Errorf("output\n%s\nwant render.Diff's\n%s", got.stdout, want)
	}
	if strings.Contains(got.stdout, "[Unit]") {
		t.Errorf("output shows what a file only the folder holds has in it:\n%s", got.stdout)
	}
	for _, part := range []string{
		"diff a/" + conf + " b/" + conf + "\n--- a/" + conf + "\n+++ b/" + conf + "\n",
		"\n-    port = 7000\n+    port = 7777\n",
		"diff a/" + plugin + " b/" + plugin + "\nold mode 0644\nnew mode 0755\n",
		"diff a/" + routes + " b/" + routes + "\nnew file mode 0644\n--- /dev/null\n+++ b/" + routes + "\n",
		"diff a/" + old + " b/" + old + "\ndeleted file mode 0644\n",
	} {
		if !strings.Contains(got.stdout, part) {
			t.Errorf("output has no %q:\n%s", part, got.stdout)
		}
	}
	checkSameFiles(t, filesIn(t, against), held) // read, never written
	checkSameFiles(t, filesIn(t, out), rendered(t, path))
}

func TestRefuses(t *testing.T) {
	tests := []struct {
		name string
		// args gives the command line, from the instance file's path, a folder for -out that isn't there yet, and
		// a folder that holds the render as it is; it may write in the last two.
		args  func(t *testing.T, path, out, as string) []string
		names string // what the program's words name
		kept  bool   // the folder -out names was there, and holds what it held
	}{
		{"no instance", func(t *testing.T, path, out, as string) []string { return []string{"-out", out} },
			"-instance is required", false},
		{"no folder to write to", func(t *testing.T, path, out, as string) []string {
			return []string{"-instance", path}
		}, "-out is required", false},
		{"an argument that isn't a flag", func(t *testing.T, path, out, as string) []string {
			return []string{"-instance", path, "-out", out, "deploy"}
		}, "usage: relay-render", false},
		{"a flag it doesn't know", func(t *testing.T, path, out, as string) []string {
			return []string{"-instance", path, "-out", out, "-approved", "today"}
		}, "usage: relay-render", false},
		{"a folder to write to that holds a file", func(t *testing.T, path, out, as string) []string {
			writeFiles(t, out, []render.File{{Path: "notes.txt", Mode: 0o600, Data: []byte("mine\n")}})
			return []string{"-instance", path, "-out", out}
		}, "-out", true},
		{"an instance the format refuses", func(t *testing.T, path, out, as string) []string {
			return []string{"-instance", instanceFile(t, `{"v":1}`), "-out", out}
		}, "$.name", false},
		{"a profile its folder doesn't hold", func(t *testing.T, path, out, as string) []string {
			return []string{"-instance", instanceFile(t, strings.Replace(miniInstance, "profiles/policy.json",
				"profiles/elsewhere.json", 1)), "-out", out}
		}, "profiles/elsewhere.json", false},
		{"a folder to compare with that isn't there", func(t *testing.T, path, out, as string) []string {
			return []string{"-instance", path, "-out", out, "-against", filepath.Join(as, "missing")}
		}, "-against", false},
		{"a folder to compare with that holds a link", func(t *testing.T, path, out, as string) []string {
			if err := os.Symlink("/etc/hosts", filepath.Join(as, "host", "hosts")); err != nil {
				t.Fatal(err)
			}
			return []string{"-instance", path, "-out", out, "-against", as}
		}, `"host/hosts"`, false},
		{"a folder to compare with that holds a file larger than any a render writes",
			func(t *testing.T, path, out, as string) []string {
				writeFiles(t, as, []render.File{{Path: "host/big", Mode: 0o644, Data: make([]byte, 1<<20+1)}})
				return []string{"-instance", path, "-out", out, "-against", as}
			}, `"host/big"`, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			path, out, as := instanceFile(t, miniInstance), filepath.Join(t.TempDir(), "out"), t.TempDir()
			writeFiles(t, as, rendered(t, path))
			args := test.args(t, path, out, as)
			var held []render.File
			if test.kept {
				held = filesIn(t, out)
			}
			got := runRender(t, args...)
			if got.status != 2 || got.stdout != "" || !strings.Contains(got.stderr, test.names) {
				t.Errorf("status %d, output %q, errors %q; want 2, none, and words naming %q", got.status, got.stdout,
					got.stderr, test.names)
			}
			if test.kept {
				checkSameFiles(t, filesIn(t, out), held)
			} else if _, err := os.Stat(out); !errors.Is(err, fs.ErrNotExist) {
				t.Errorf("it made the folder -out names: %v", err)
			}
		})
	}
}

func TestTheProgramStartsNothingAndReachesNoNetwork(t *testing.T) {
	// It never copies, restarts or deploys: it imports nothing that starts a program or reaches the network, and
	// calls none of package os's functions that start a process or find one to signal.
	forbidden := []string{"os/exec", "net", "net/http", "syscall", "golang.org/x/sys/unix"}
	files, err := filepath.Glob("*.go")
	if err != nil {
		t.Fatal(err)
	}
	set := token.NewFileSet()
	for _, name := range files {
		if strings.HasSuffix(name, "_test.go") {
			continue
		}
		parsed, err := parser.ParseFile(set, name, nil, 0)
		if err != nil {
			t.Fatal(err)
		}
		for _, spec := range parsed.Imports {
			if path, _ := strconv.Unquote(spec.Path.Value); slices.Contains(forbidden, path) {
				t.Errorf("%s imports %s", name, path)
			}
		}
		ast.Inspect(parsed, func(node ast.Node) bool {
			if call, isSelector := node.(*ast.SelectorExpr); isSelector {
				if pkg, isName := call.X.(*ast.Ident); isName && pkg.Name == "os" &&
					(call.Sel.Name == "StartProcess" || call.Sel.Name == "FindProcess") {
					t.Errorf("%s uses os.%s", set.Position(call.Pos()), call.Sel.Name)
				}
			}
			return true
		})
	}
}
