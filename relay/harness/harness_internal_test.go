package harness

import (
	"context"
	"debug/elf"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

// recorder is a test that records how the harness ends it, rather than ending: the harness returns after each.
type recorder struct {
	testing.TB
	skipped, failed []string
}

func (r *recorder) Helper() {}

func (r *recorder) Skipf(format string, args ...any) {
	r.skipped = append(r.skipped, fmt.Sprintf(format, args...))
}

func (r *recorder) Fatalf(format string, args ...any) {
	r.failed = append(r.failed, fmt.Sprintf(format, args...))
}

// fakeRunner stands in for the programs the harness runs: it answers each by its name and first argument, and
// records each command it's given.
type fakeRunner struct {
	answers map[string]fakeAnswer // by "name first-argument"
	ran     []command
}

// fakeAnswer is what a fake program writes, or the error it fails with.
type fakeAnswer struct {
	out []byte
	err error
}

func (f *fakeRunner) output(_ context.Context, c command) ([]byte, error) {
	f.ran = append(f.ran, c)
	key := c.name
	if len(c.args) > 0 {
		key += " " + c.args[0]
	}
	answer, found := f.answers[key]
	if !found {
		return nil, fmt.Errorf("the fake runs no %q", key)
	}
	return answer.out, answer.err
}

func TestPinnedReadsTheReleaseTheDockerfileBuilds(t *testing.T) {
	release, err := Pinned()
	if err != nil {
		t.Fatal(err)
	}
	if !isCommit(release.Commit) || release.Version == "" {
		t.Errorf("Pinned gave %+v, want a version and a full commit ID", release)
	}
}

func TestPinnedInTakesEachPinOnceAndAsWritten(t *testing.T) {
	const commit = "16c00df04e264f4d68db5e10a48127f015c7824b"
	const pins = "FROM base\nARG STRFRY_VERSION=1.1.3\nARG STRFRY_COMMIT=" + commit + "\nRUN make\n"
	tests := []struct {
		name       string
		dockerfile string
		want       Release
		wantErr    bool
	}{
		{"both pins", pins, Release{Version: "1.1.3", Commit: commit}, false},
		{"indented, in the other order", "  ARG STRFRY_COMMIT=" + commit + "\n\tARG STRFRY_VERSION=1.1.3\n",
			Release{Version: "1.1.3", Commit: commit}, false},
		{"no version", "ARG STRFRY_COMMIT=" + commit + "\n", Release{}, true},
		{"no commit", "ARG STRFRY_VERSION=1.1.3\n", Release{}, true},
		{"a version twice", pins + "ARG STRFRY_VERSION=1.1.4\n", Release{}, true},
		{"a commit twice", pins + "ARG STRFRY_COMMIT=" + commit + "\n", Release{}, true},
		{"a short commit", "ARG STRFRY_VERSION=1.1.3\nARG STRFRY_COMMIT=16c00df\n", Release{}, true},
		{"a commit in upper case", "ARG STRFRY_VERSION=1.1.3\nARG STRFRY_COMMIT=" + strings.ToUpper(commit) + "\n",
			Release{}, true},
		{"a quoted commit", "ARG STRFRY_VERSION=1.1.3\nARG STRFRY_COMMIT=\"" + commit + "\"\n", Release{}, true},
		{"a version that isn't a plain name", "ARG STRFRY_VERSION=1.1.3 latest\nARG STRFRY_COMMIT=" + commit + "\n",
			Release{}, true},
		{"a pin with no value", "ARG STRFRY_VERSION\nARG STRFRY_COMMIT=" + commit + "\n", Release{}, true},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := pinnedIn([]byte(test.dockerfile))
			if (err != nil) != test.wantErr || got != test.want {
				t.Errorf("got %+v, %v; want %+v, an error %v", got, err, test.want, test.wantErr)
			}
			if err != nil && !errors.Is(err, ErrNoPin) {
				t.Errorf("got %v, want ErrNoPin", err)
			}
		})
	}
}

func TestBuildMakesACommandForLinuxThatNeedsNoCLibrary(t *testing.T) {
	folder := Build(t, Platform{OS: "linux", Arch: "amd64"}, "relay-policy")
	program, err := elf.Open(filepath.Join(folder, "relay-policy"))
	if err != nil {
		t.Fatalf("relay-policy isn't a Linux program: %v", err)
	}
	defer program.Close()
	if program.Machine != elf.EM_X86_64 {
		t.Errorf("relay-policy is built for %v, want x86-64", program.Machine)
	}
	if slices.ContainsFunc(program.Progs, func(p *elf.Prog) bool { return p.Type == elf.PT_INTERP }) {
		t.Error("relay-policy names a dynamic loader, so it needs a C library a container may not hold")
	}
}

func TestBuildMakesCommandsThatRunAsSubprocesses(t *testing.T) {
	folder := Build(t, Native(), "relay-policy")
	out, err := exec.Command(filepath.Join(folder, "relay-policy")).CombinedOutput()
	var exit *exec.ExitError
	if !errors.As(err, &exit) || exit.ExitCode() != 2 || !strings.Contains(string(out), "usage: relay-policy") {
		t.Errorf("relay-policy with no flags: got %v and %q, want exit status 2 and its usage", err, out)
	}
}

func TestBuildRefusesANameThatIsntACommands(t *testing.T) {
	for _, name := range []string{"", "../relay-policy", "cmd/relay-policy", "relay policy", ".hidden", "-x"} {
		t.Run(name, func(t *testing.T) {
			r := &recorder{TB: t}
			if folder := Build(r, Native(), name); folder != "" || len(r.failed) != 1 {
				t.Errorf("got %q and failures %q, want no folder and one failure", folder, r.failed)
			}
		})
	}
}

func TestStartSkipsWithoutDockerOnLinuxAndFailsWhenDockerIsRequired(t *testing.T) {
	unreachable := fakeAnswer{err: errors.New("exit status 1: Cannot connect to the Docker daemon")}
	tests := []struct {
		name    string
		goos    string
		version fakeAnswer
		want    string // what the refusal names
		asks    int    // how many commands the harness runs before it refuses
	}{
		{"another system", "darwin", fakeAnswer{out: []byte("amd64\n")}, "darwin", 0},
		{"no docker", "linux", fakeAnswer{err: exec.ErrNotFound}, "Docker", 1},
		{"no daemon", "linux", unreachable, "Cannot connect", 1},
		{"a server Go builds for no platform of", "linux", fakeAnswer{out: []byte("\n")}, "architecture", 1},
	}
	for _, test := range tests {
		for _, required := range []bool{false, true} {
			t.Run(fmt.Sprintf("%s, required %v", test.name, required), func(t *testing.T) {
				runner := &fakeRunner{answers: map[string]fakeAnswer{"docker version": test.version}}
				r := &recorder{TB: t}
				relay := start(r, Options{}, host{run: runner, goos: test.goos, required: required})
				ended := r.skipped
				if required {
					ended = r.failed
				}
				if relay != nil || len(ended) != 1 || len(r.skipped)+len(r.failed) != 1 {
					t.Fatalf("got a relay %v, skips %q and failures %q", relay != nil, r.skipped, r.failed)
				}
				if !strings.Contains(ended[0], test.want) || !strings.Contains(ended[0], RequireDocker) {
					t.Errorf("the refusal %q names neither %q nor %s", ended[0], test.want, RequireDocker)
				}
				if len(runner.ran) != test.asks {
					t.Errorf("ran %v, want %d commands", runner.ran, test.asks)
				}
			})
		}
	}
}

func TestLayOutWritesTheRenderedRelayAsTheContainerMountsIt(t *testing.T) {
	profile := []byte(`{"v":1,"rules":[{"rule":"kinds","options":{"accept":[1]}}]}`)
	release := Release{Version: "1.1.3", Commit: "16c00df04e264f4d68db5e10a48127f015c7824b"}
	root := t.TempDir()
	if err := layOut(root, 4848, release, profile); err != nil {
		t.Fatal(err)
	}
	conf := readFile(t, root, "opt/relay/harness/strfry.conf")
	for _, want := range []string{`bind = "::1"`, "port = 4848", `db = "/var/lib/harness/relay/db/"`,
		`plugin = "/opt/relay/harness/policy-plugin"`} {
		if !strings.Contains(conf, want) {
			t.Errorf("strfry.conf doesn't hold %s", want)
		}
	}
	plugin := readFile(t, root, "opt/relay/harness/policy-plugin")
	if want := "exec '/opt/relay/harness/bin/relay-policy' --profile '/etc/relay/harness/policy.json' " +
		"--state '/var/lib/harness/policy'"; !strings.Contains(plugin, want) {
		t.Errorf("the plugin is %q, want it to run %s", plugin, want)
	}
	if info, err := os.Stat(filepath.Join(root, "opt/relay/harness/policy-plugin")); err != nil ||
		info.Mode().Perm() != 0o755 {
		t.Errorf("the plugin: %v, %v; want it executable, 0755", info, err)
	}
	if got := readFile(t, root, "etc/relay/harness/policy.json"); got != string(profile) {
		t.Errorf("the profile is %q, want %q", got, profile)
	}
	for _, folder := range []string{"var/lib/harness/relay/db", "var/lib/harness/policy", "opt/relay/harness/bin"} {
		if info, err := os.Stat(filepath.Join(root, folder)); err != nil || !info.IsDir() {
			t.Errorf("%s: %v, %v; want a folder", folder, info, err)
		}
	}
}

func TestLayOutWithoutAProfileRunsNoPolicy(t *testing.T) {
	root := t.TempDir()
	if err := layOut(root, 4848, Release{Version: "1.1.3", Commit: strings.Repeat("a", 40)}, nil); err != nil {
		t.Fatal(err)
	}
	if conf := readFile(t, root, "opt/relay/harness/strfry.conf"); !strings.Contains(conf, `plugin = ""`) {
		t.Error("strfry.conf names a plugin, with no policy to run")
	}
	for _, gone := range []string{"opt/relay/harness/policy-plugin", "var/lib/harness/policy"} {
		if _, err := os.Stat(filepath.Join(root, gone)); !errors.Is(err, os.ErrNotExist) {
			t.Errorf("%s: %v, want none", gone, err)
		}
	}
	for _, folder := range []string{"etc/relay/harness", "var/lib/harness/relay/db"} {
		if info, err := os.Stat(filepath.Join(root, folder)); err != nil || !info.IsDir() {
			t.Errorf("%s: %v, %v; want a folder, which the container mounts", folder, info, err)
		}
	}
}

func TestRunArgumentsMountTheProgramsReadOnlyAndRunAsTheCaller(t *testing.T) {
	args := runArguments("relay-harness-1", "relay-harness/strfry:1.1.3", "/tmp/box", 1001, 127)
	joined := " " + strings.Join(args, " ") + " "
	for _, want := range []string{
		" run --detach --name relay-harness-1 ",
		" --network host ",
		" --user 1001:127 ",
		" --cap-drop ALL ",
		" --security-opt no-new-privileges ",
		" --mount type=bind,source=/tmp/box/opt/relay/harness,target=/opt/relay/harness,readonly ",
		" --mount type=bind,source=/tmp/box/etc/relay/harness,target=/etc/relay/harness,readonly ",
		" --mount type=bind,source=/tmp/box/var/lib/harness,target=/var/lib/harness ",
		" relay-harness/strfry:1.1.3 --config=/opt/relay/harness/strfry.conf relay ",
	} {
		if !strings.Contains(joined, want) {
			t.Errorf("docker %s\nholds no%s", joined, want)
		}
	}
	if image := slices.Index(args, "relay-harness/strfry:1.1.3"); image != len(args)-3 {
		t.Errorf("the image is argument %d of %d: every option comes before it", image, len(args))
	}
}

func TestPlainFolderTakesWhatAMountNamesAsWritten(t *testing.T) {
	for folder, want := range map[string]bool{
		"/tmp/relay-harness-123": true, "/var/folders/x_y/T/relay-harness.1": true,
		"/tmp/a,b": false, "/tmp/a b": false, "/tmp/a=b": false, "/tmp/a\"b": false, "relative": false, "": false,
	} {
		if got := isPlainFolder(folder); got != want {
			t.Errorf("isPlainFolder(%q) = %v, want %v", folder, got, want)
		}
	}
}

// readFile reads the file at path under root, failing the test when it can't.
func readFile(t *testing.T, root, path string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(root, path))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}
