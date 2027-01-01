package harness

import (
	"context"
	"debug/elf"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/ws"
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
	if err := layOut(root, 4848, release, Options{Profile: profile}); err != nil {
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
	bans := "var/lib/harness/relay/bans/bans.jsonl"
	if want := "--bans '/" + bans + "'"; !strings.Contains(plugin, want) {
		t.Errorf("the plugin is %q, want it to read %s", plugin, want)
	}
	if info, err := os.Stat(filepath.Join(root, bans)); err != nil || info.Size() != 0 || info.Mode().Perm() != 0o600 {
		t.Errorf("the ban list: %v, %v; want it empty, 0600, as relay-policy doesn't start without it", info, err)
	}
	for _, folder := range []string{"var/lib/harness/relay/db", "var/lib/harness/policy", "opt/relay/harness/bin"} {
		if info, err := os.Stat(filepath.Join(root, folder)); err != nil || !info.IsDir() {
			t.Errorf("%s: %v, %v; want a folder", folder, info, err)
		}
	}
}

// authorsListed is a write policy that takes documents from listed keys alone, and checks listings against the
// catalogue in force.
const authorsListed = `{"v":1,"rules":[
	{"rule":"authors","options":{"authors":[{"kinds":[30078],"allow":"@lists/staff"}]}},
	{"rule":"catalogue","options":{"kinds":[30402]}}]}`

func TestLayOutPutsTheProfilesFilesBesideItAndNamesTheCatalogueInForce(t *testing.T) {
	files := map[string][]byte{"lists/staff": []byte(strings.Repeat("ab", 32) + "\n"),
		"catalogue.json": []byte(`{"v":1,"version":1,"namespace":"shop","categories":[{"id":"tools"}]}`)}
	release := Release{Version: "1.1.3", Commit: strings.Repeat("a", 40)}
	root := t.TempDir()
	err := layOut(root, 4848, release, Options{Profile: []byte(authorsListed), Files: files, Catalogue: "catalogue.json"})
	if err != nil {
		t.Fatal(err)
	}
	for path, want := range files {
		if got := readFile(t, root, "etc/relay/harness/"+path); got != string(want) {
			t.Errorf("%s is %q, want %q", path, got, want)
		}
	}
	plugin := readFile(t, root, "opt/relay/harness/policy-plugin")
	for _, want := range []string{"--catalogue '/etc/relay/harness/catalogue.json'",
		"--drafts '/var/lib/harness/relay/drafts'"} {
		if !strings.Contains(plugin, want) {
			t.Errorf("the plugin is %q, want it to name %s", plugin, want)
		}
	}
	err = layOut(t.TempDir(), 4848, release, Options{Profile: []byte(authorsListed),
		Files: map[string][]byte{"../outside": nil}})
	if err == nil || !strings.Contains(err.Error(), "../outside") {
		t.Errorf("a file outside the profile's folder: got %v, want it refused by its path", err)
	}
}

func TestLayOutWithoutAProfileRunsNoPolicy(t *testing.T) {
	root := t.TempDir()
	if err := layOut(root, 4848, Release{Version: "1.1.3", Commit: strings.Repeat("a", 40)}, Options{}); err != nil {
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

func TestRunRunsStrfrysCommandLineInTheRelaysContainer(t *testing.T) {
	runner := &fakeRunner{answers: map[string]fakeAnswer{"docker exec": {out: []byte("written\n")}}}
	relay := &Relay{container: "relay-harness-4848", host: host{run: runner}}
	events := []byte("{\"kind\":1}\n")
	if out := relay.Run(t, events, "import"); string(out) != "written\n" {
		t.Errorf("Run gave %q, want what strfry wrote", out)
	}
	relay.Run(t, nil, "delete", `--filter={"kinds":[1]}`)
	want := []command{
		{name: "docker", args: []string{"exec", "--interactive", "relay-harness-4848", "/usr/local/bin/strfry",
			"--config=/opt/relay/harness/strfry.conf", "import"}, input: events},
		{name: "docker", args: []string{"exec", "relay-harness-4848", "/usr/local/bin/strfry",
			"--config=/opt/relay/harness/strfry.conf", "delete", `--filter={"kinds":[1]}`}},
	}
	if !reflect.DeepEqual(runner.ran, want) {
		t.Errorf("ran %+v\nwant %+v", runner.ran, want)
	}
}

func TestAProgramOfTheTestsReachesTheRelaysStoreAndItsFiles(t *testing.T) {
	bin := t.TempDir()
	docker := filepath.Join(bin, "docker")
	if err := os.WriteFile(docker, []byte("#!/bin/sh\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", bin)
	relay := &Relay{container: "relay-harness-4848", root: "/tmp/relay-harness-1"}
	want := []string{docker, "exec", "--interactive", "relay-harness-4848", "/usr/local/bin/strfry",
		"--config=/opt/relay/harness/strfry.conf"}
	if got := relay.Command(t); !slices.Equal(got, want) {
		t.Errorf("Command gave %q\nwant %q", got, want)
	}
	if got, want := relay.BanList(), "/tmp/relay-harness-1/var/lib/harness/relay/bans/bans.jsonl"; got != want {
		t.Errorf("BanList gave %q, want %q", got, want)
	}
	if got, want := relay.Facts(), "/tmp/relay-harness-1/var/lib/harness/policy"; got != want {
		t.Errorf("Facts gave %q, want %q", got, want)
	}
}

func TestCommandFailsTheTestWithoutDocker(t *testing.T) {
	t.Setenv("PATH", t.TempDir())
	r := &recorder{TB: t}
	if got := (&Relay{}).Command(r); got != nil || len(r.failed) != 1 || !strings.Contains(r.failed[0], "docker") {
		t.Errorf("got %q and failures %q, want nothing and one failure naming docker", got, r.failed)
	}
}

func TestWhileStoppedStopsTheContainerRunsTheWorkAndStartsItAgain(t *testing.T) {
	url, _ := scriptedRelay(t)
	refused := fakeAnswer{err: errors.New("exit status 1: no such container")}
	tests := []struct {
		name    string
		answers map[string]fakeAnswer
		works   bool
		want    string // what the failure names; "" for none
	}{
		{"it stops and starts", map[string]fakeAnswer{"docker stop": {}, "docker start": {}}, true, ""},
		{"it doesn't stop", map[string]fakeAnswer{"docker stop": refused}, false, "stopping strfry"},
		{"it doesn't start", map[string]fakeAnswer{"docker stop": {}, "docker start": refused}, true,
			"starting strfry again"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			runner := &fakeRunner{answers: test.answers}
			r := &recorder{TB: t}
			var ranBefore []command // what docker had run as the work ran
			(&Relay{url: url, container: "relay-harness-4848", host: host{run: runner}}).WhileStopped(r, func() {
				ranBefore = slices.Clone(runner.ran)
			})
			stop := []command{{name: "docker", args: []string{"stop", "relay-harness-4848"}}}
			if test.works && !reflect.DeepEqual(ranBefore, stop) || !test.works && ranBefore != nil {
				t.Errorf("the work ran after %+v, want it after the stop alone: %v", ranBefore, test.works)
			}
			if test.want == "" && len(r.failed) != 0 || test.want != "" && (len(r.failed) != 1 ||
				!strings.Contains(r.failed[0], test.want)) {
				t.Errorf("failures %q, want one naming %q", r.failed, test.want)
			}
		})
	}
}

func TestRunFailsTheTestWhenStrfryFails(t *testing.T) {
	runner := &fakeRunner{answers: map[string]fakeAnswer{"docker exec": {
		err: errors.New("docker exec: exit status 1: a filter that doesn't read")}}}
	r := &recorder{TB: t}
	relay := &Relay{container: "relay-harness-4848", host: host{run: runner}}
	if out := relay.Run(r, nil, "delete", "--filter={"); out != nil || len(r.failed) != 1 ||
		!strings.Contains(r.failed[0], "strfry delete") || !strings.Contains(r.failed[0], "a filter that doesn't read") {
		t.Errorf("got %q and failures %q, want nothing and one failure naming strfry delete and its error", out,
			r.failed)
	}
}

// scriptedRelay serves a relay in the test's process, on loopback, that reads one message from each connection, a
// client's, and answers it with the messages given, in order, then hangs up; and gives its URL, and the messages it
// reads, each as it reads it. It ends when the test does.
func scriptedRelay(t *testing.T, answers ...string) (string, <-chan string) {
	t.Helper()
	read := make(chan string, 1)
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		conn, err := ws.Accept(w, r, ws.Options{MaxMessage: maxMessage})
		if err != nil {
			return
		}
		defer conn.Close(ws.NormalClosure, "", time.Now().Add(closeWithin))
		_, message, err := conn.Read()
		if err != nil {
			return
		}
		read <- string(message)
		for _, answer := range answers {
			if conn.Write(ws.Text, []byte(answer)) != nil {
				return
			}
		}
	}))
	t.Cleanup(server.Close)
	return "ws" + strings.TrimPrefix(server.URL, "http"), read
}

// signed is an event a test's author signs with the content given, and its JSON.
func signed(t *testing.T, content string) (nostr.Event, string) {
	t.Helper()
	event, err := nostrtest.NewSigner("harness-author").Sign(context.Background(), nostr.Event{CreatedAt: 1767225600,
		Kind: 1, Content: content})
	if err != nil {
		t.Fatal(err)
	}
	data, err := event.MarshalJSON()
	if err != nil {
		t.Fatal(err)
	}
	return event, string(data)
}

func TestReadGivesTheStoredEventsTheRelayServesOrItsRefusal(t *testing.T) {
	first, firstJSON := signed(t, "first")
	second, secondJSON := signed(t, "second")
	_, otherJSON := signed(t, "another subscription's")
	tests := []struct {
		name    string
		answers []string
		want    Answer
	}{
		{"the events it serves, until EOSE", []string{`["EVENT","harness",` + firstJSON + `]`,
			`["EVENT","another",` + otherJSON + `]`, `["OK","` + first.ID + `",true,""]`,
			`["EVENT","harness",` + secondJSON + `]`, `["EOSE","harness"]`, `["EVENT","harness",` + otherJSON + `]`},
			Answer{Events: []nostr.Event{first, second}}},
		{"none", []string{`["EOSE","harness"]`}, Answer{}},
		{"another subscription's end and refusal", []string{`["EOSE","another"]`, `["CLOSED","another","error: x"]`,
			`["EVENT","harness",` + firstJSON + `]`, `["EOSE","harness"]`}, Answer{Events: []nostr.Event{first}}},
		{"the request closed", []string{`["CLOSED","harness","ERROR: bad req: arr too big"]`},
			Answer{Refusal: "ERROR: bad req: arr too big"}},
		{"the request closed after an event", []string{`["EVENT","harness",` + firstJSON + `]`,
			`["CLOSED","harness","error: shutting down"]`}, Answer{Events: []nostr.Event{first},
			Refusal: "error: shutting down"}},
		{"a notice in an answer's place", []string{`["NOTICE","ERROR: bad msg: too few array elements"]`},
			Answer{Refusal: "ERROR: bad msg: too few array elements"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			url, read := scriptedRelay(t, test.answers...)
			relay := &Relay{url: url}
			got := relay.Read(t, nostr.Filter{Kinds: []nostr.Kind{1}}, nostr.Filter{Tags: map[string][]string{"t": {"x"}}})
			if !reflect.DeepEqual(got, test.want) {
				t.Errorf("got %+v\nwant %+v", got, test.want)
			}
			if request := <-read; request != `["REQ","harness",{"kinds":[1]},{"#t":["x"]}]` {
				t.Errorf("the relay was sent %s", request)
			}
		})
	}
}

func TestReadFailsTheTestWithoutAnAnswer(t *testing.T) {
	_, firstJSON := signed(t, "first")
	tests := []struct {
		name    string
		answers []string
		want    string // what the failure names
	}{
		{"a hang-up before EOSE", []string{`["EVENT","harness",` + firstJSON + `]`}, "harness: reading the relay"},
		{"a message that doesn't read", []string{`["EVENT","harness",{}]`}, "$[2]"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			url, _ := scriptedRelay(t, test.answers...)
			r := &recorder{TB: t}
			got := (&Relay{url: url}).Read(r, nostr.Filter{})
			if !reflect.DeepEqual(got, Answer{}) || len(r.failed) != 1 || !strings.Contains(r.failed[0], test.want) {
				t.Errorf("got %+v and failures %q, want no answer and one failure naming %s", got, r.failed, test.want)
			}
		})
	}
}

func TestPublishGivesTheRelaysOKForTheEvent(t *testing.T) {
	first, firstJSON := signed(t, "first")
	other, _ := signed(t, "another")
	url, read := scriptedRelay(t, `["NOTICE","slow down"]`, `["OK","`+other.ID+`",true,""]`,
		`["OK","`+first.ID+`",false,"blocked: kind 1 is not accepted by this relay"]`)
	got := (&Relay{url: url}).Publish(t, first)
	want := nostr.RelayMessage{Type: nostr.MessageOK, EventID: first.ID,
		Text: "blocked: kind 1 is not accepted by this relay"}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("got %+v\nwant %+v", got, want)
	}
	if sent := <-read; sent != `["EVENT",`+firstJSON+`]` {
		t.Errorf("the relay was sent %s", sent)
	}
}
