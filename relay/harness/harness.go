// Package harness runs strfry, the relay the module's parts are built around, for a test: built in Docker from the
// release Dockerfile.strfry pins, with the files package render renders for an instance of one relay, and with the
// relay's write policy, relay-policy, built for Linux and mounted in as strfry's plugin. It builds the module's other
// commands too, into a folder of the test's, as programs the test runs as subprocesses.
//
// Docker runs the relay on Linux alone: strfry listens on the host's IPv6 loopback, where the render binds it, and
// the container shares the host's network to listen there. Start skips a test where Docker can't run the relay,
// saying why, or fails it when RequireDocker is 1, as CI's harness job sets it, so a run without Docker can't pass
// unseen. The tests that run strfry carry the harness build tag, so go test runs them only when asked:
//
//	go test -tags harness -count=1 -timeout 40m -v ./relay/harness/...
//
// StartFake starts the same relay on a fake of strfry, with the real relay-policy, and no Docker, on any system: a flow
// written for a Relay runs on it in every run of go test, and on strfry itself behind the tag.
//
// The harness keeps nothing: a relay's files sit in a folder of the test's, which goes once its container does, when
// the test ends; strfry's image stays in Docker's cache. It reads no secret, and logs no event and no request.
//
// Level: organism.
// Test support.
package harness

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/render"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// RequireDocker is the environment variable that, set to 1, has Start fail a test where Docker can't run the relay,
// rather than skip it.
const RequireDocker = "RELAY_HARNESS_REQUIRE_DOCKER"

// Error is a refusal of this package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// The harness's refusals.
const (
	// ErrNoPin is a Dockerfile.strfry that doesn't pin strfry's release, each of its two arguments once, as written:
	// ARG STRFRY_VERSION=<a plain name> and ARG STRFRY_COMMIT=<the commit's full ID>.
	ErrNoPin Error = "harness: Dockerfile.strfry doesn't pin strfry as ARG STRFRY_VERSION=<version> and " +
		"ARG STRFRY_COMMIT=<the commit's full ID>, each once"
	// ErrNoSource is a harness built without the paths of its source, as -trimpath builds one, so it can't find
	// Dockerfile.strfry beside it.
	ErrNoSource Error = "harness: the package was built without its source's paths, as -trimpath builds it, so " +
		"Dockerfile.strfry can't be found"
)

// Release is one release of strfry: its version, and the commit it's built from.
type Release struct {
	// Version names the release, as a plain name (config.IsName), such as 1.1.3.
	Version string `json:"version"`
	// Commit is the full ID git gives the release's commit: 40 lower-case hexadecimal digits.
	Commit string `json:"commit"`
}

// The arguments of Dockerfile.strfry that pin strfry's release.
const (
	versionPin = "STRFRY_VERSION"
	commitPin  = "STRFRY_COMMIT"
)

// Pinned is the release of strfry the harness builds: the one Dockerfile.strfry, beside the package's source, pins.
func Pinned() (Release, error) {
	dockerfile, err := readDockerfile()
	if err != nil {
		return Release{}, err
	}
	return pinnedIn(dockerfile)
}

// readDockerfile reads Dockerfile.strfry from the folder of the package's source.
func readDockerfile() ([]byte, error) {
	_, file, _, found := runtime.Caller(0)
	if !found || !filepath.IsAbs(file) {
		return nil, ErrNoSource
	}
	return os.ReadFile(filepath.Join(filepath.Dir(file), "Dockerfile.strfry"))
}

// pinnedIn reads the release a Dockerfile pins, refusing with ErrNoPin one that doesn't give each pin once, on a line
// of its own, as ARG <pin>=<value>: the version a plain name, the commit its full ID.
func pinnedIn(dockerfile []byte) (Release, error) {
	pins := map[string][]string{}
	for line := range strings.Lines(string(dockerfile)) {
		if rest, isArg := strings.CutPrefix(strings.TrimSpace(line), "ARG "); isArg {
			name, value, _ := strings.Cut(strings.TrimSpace(rest), "=")
			pins[name] = append(pins[name], value)
		}
	}
	versions, commits := pins[versionPin], pins[commitPin]
	if len(versions) != 1 || len(commits) != 1 || !config.IsName(versions[0]) || !isCommit(commits[0]) {
		return Release{}, ErrNoPin
	}
	return Release{Version: versions[0], Commit: commits[0]}, nil
}

// isCommit reports whether text is the full ID git gives a commit: 40 lower-case hexadecimal digits.
func isCommit(text string) bool {
	return len(text) == 40 && strings.Trim(text, "0123456789abcdef") == ""
}

// Platform is a system and a processor Go builds programs for, as GOOS and GOARCH name them.
type Platform struct {
	// OS is the system, as GOOS names it, such as linux.
	OS string
	// Arch is the processor, as GOARCH names it, such as amd64.
	Arch string
}

// Native is the platform the test runs on.
func Native() Platform {
	return Platform{OS: runtime.GOOS, Arch: runtime.GOARCH}
}

// How long the harness waits on what it runs.
const (
	askWithin    = 30 * time.Second // for docker to answer a question, or remove a container
	buildWithin  = 10 * time.Minute // for go build
	startWithin  = 30 * time.Minute // to build relay-policy and strfry's image, from strfry's source, and start it
	answerWithin = time.Minute      // for the relay to answer on its port, and to answer an event
	retryAfter   = 250 * time.Millisecond
	closeWithin  = 5 * time.Second
	maxMessage   = 1 << 20 // the most a message from the relay may take, as its configuration bounds what it sends
	logLines     = "40"    // how much of strfry's log a failure shows
	errorTail    = 4 << 10 // how much of what a program writes to its standard error a failure shows
)

// commands is the import path of the folder of the module's commands.
const commands = "github.com/noidme-git/NamusKit/relay/cmd/"

// Build builds each of the module's commands named, by its folder in relay/cmd such as relay-policy, for the
// platform given, into a folder of the test's own, and gives the folder, which holds each program under its command's
// name. It builds with cgo off, so a Linux program needs no C library, and with -trimpath, so no program holds a path
// of the machine it was built on. It fails the test, saying why, for a name that isn't a plain name
// (config.IsName), and for a build that fails, with the end of what go build wrote.
func Build(t testing.TB, p Platform, names ...string) string {
	t.Helper()
	for _, name := range names {
		if !config.IsName(name) {
			t.Fatalf("harness: %q doesn't name one of the module's commands", name)
			return ""
		}
	}
	folder := t.TempDir()
	ctx, cancel := context.WithTimeout(context.Background(), buildWithin)
	defer cancel()
	if err := build(ctx, execRunner{}, p, folder, names...); err != nil {
		t.Fatalf("harness: %v", err)
		return ""
	}
	return folder
}

// build builds the commands named, by their folders in relay/cmd, for p, into folder.
func build(ctx context.Context, run runner, p Platform, folder string, names ...string) error {
	args := []string{"build", "-trimpath", "-o", folder + string(filepath.Separator)}
	for _, name := range names {
		args = append(args, commands+name)
	}
	c := command{name: "go", args: args, env: []string{"CGO_ENABLED=0", "GOOS=" + p.OS, "GOARCH=" + p.Arch}}
	if _, err := run.output(ctx, c); err != nil {
		return fmt.Errorf("building %s for %s/%s: %w", strings.Join(names, ", "), p.OS, p.Arch, err)
	}
	return nil
}

// Options say what relay Start runs.
type Options struct {
	// Profile is the write policy's profile, as relay-policy reads one, which strfry runs as its plugin; nil runs the
	// relay with no write policy, so it takes every event its own bounds take.
	Profile []byte
	// Files are the files beside the profile, by their paths from its folder (config.IsRelativePath), such as
	// lists/screen.json: the lists and the screens its rules name, and the catalogue in force.
	//
	// Bound: fixed, the files the test gives.
	Files map[string][]byte
	// Catalogue is the path among Files of the catalogue in force, which the profile's catalogue and price rules check
	// listings against; empty for none.
	Catalogue string
}

// Relay is strfry, running for a test: its URL, and its container, on the host that runs it, which runs strfry's
// command line beside it (Run); and the folder its files are laid out in.
type Relay struct {
	url       string
	container string
	root      string
	host      host
}

// URL is the relay's WebSocket URL, on the host's IPv6 loopback, as ws.Dial takes it.
func (r *Relay) URL() string {
	return r.url
}

// BanList is the path, on the test's machine, of the relay's ban list (package banfile), which its write policy reads
// and the services beside it share. It's empty as the relay starts.
func (r *Relay) BanList() string {
	return filepath.Join(r.root, filepath.FromSlash(banList))
}

// Facts is the folder, on the test's machine, the relay's write policy keeps its facts in (package facts), the events
// it holds for review among them. The policy alone uses it while the relay runs, so a test opens it only while the
// relay is stopped (WhileStopped).
func (r *Relay) Facts() string {
	return filepath.Join(r.root, filepath.FromSlash(policyData))
}

// Drafts is the folder, on the test's machine, of the spool of ticket drafts (package spool) the relay's write policy
// puts drafts in, and a moderation worker beside it takes them from.
func (r *Relay) Drafts() string {
	return filepath.Join(r.root, filepath.FromSlash(relayData), "drafts")
}

// Database is the folder, on the test's machine, strfry keeps the relay's events in. A test changes it only while the
// relay is stopped (WhileStopped), as one that loses it does: the relay starts again with no events once it's empty.
func (r *Relay) Database() string {
	return filepath.Join(r.root, filepath.FromSlash(database))
}

// Command is strfry's command line on the relay, as a program beside it runs it, such as the executor's Strfry or a
// search relay's scan: the program, by its absolute path, then the arguments it takes before strfry's own command.
func (r *Relay) Command(t testing.TB) []string {
	t.Helper()
	docker := r.host.docker
	if docker == "" {
		found, err := exec.LookPath("docker")
		if err != nil {
			t.Fatalf("harness: strfry's command line runs in docker: %v", err)
			return nil
		}
		docker = found
	}
	return append([]string{docker}, execArguments(r.container, true)...)
}

// WhileStopped stops the relay, its write policy with it, runs do, and starts the relay again, on the files and the
// store it had, returning once it answers. It fails the test, saying why, when the relay doesn't stop or start.
func (r *Relay) WhileStopped(t testing.TB, do func()) {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), answerWithin)
	defer cancel()
	if _, err := r.host.run.output(ctx, command{name: "docker", args: []string{"stop", r.container}}); err != nil {
		t.Fatalf("harness: stopping strfry: %v", err)
		return
	}
	do()
	_, err := r.host.run.output(ctx, command{name: "docker", args: []string{"start", r.container}})
	if err == nil {
		err = r.host.awaitAnswer(ctx, r.container, r.url)
	}
	if err != nil {
		t.Fatalf("harness: starting strfry again: %v", err)
	}
}

// Start runs strfry for the test, and returns once it answers on its port. It renders an instance of one relay, with
// a write policy when o gives a profile; lays its files out in a folder of the test's, each at its path on the host;
// builds relay-policy, for a write policy, for the processor Docker runs on; builds strfry's image from
// Dockerfile.strfry; and runs it on the host's network, as the test's user, with the programs and the profile
// read-only. The container goes when the test ends.
//
// It skips the test, saying why, where Docker can't run the relay: on a system other than Linux, where docker or its
// daemon can't be reached, and where the host has no IPv6 loopback; or fails it, when RequireDocker is 1. Anything
// else that fails fails the test, saying what failed, with the end of strfry's log once it has one.
func Start(t testing.TB, o Options) *Relay {
	t.Helper()
	return start(t, o, host{run: execRunner{}, goos: runtime.GOOS, required: os.Getenv(RequireDocker) == "1"})
}

// host is what the harness runs a relay on: the programs it runs, the system it's on, whether a test fails, rather
// than skips, where Docker can't run the relay, and the path of the docker program a command beside the relay runs, or
// "" for the one on the test's PATH.
type host struct {
	run      runner
	goos     string
	required bool
	docker   string
}

// start runs strfry on h for the test, as Start says.
func start(t testing.TB, o Options, h host) *Relay {
	t.Helper()
	arch, why := h.dockerArch()
	if why != "" {
		refuse(t, h.required, why)
		return nil
	}
	port, err := freePort()
	if err != nil {
		refuse(t, h.required, "the host has no IPv6 loopback to listen on, where the relay binds: "+err.Error())
		return nil
	}
	dockerfile, err := readDockerfile()
	if err != nil {
		t.Fatalf("harness: %v", err)
		return nil
	}
	release, err := pinnedIn(dockerfile)
	if err != nil {
		t.Fatalf("harness: %v", err)
		return nil
	}
	root, err := os.MkdirTemp("", "relay-harness-")
	if err != nil {
		t.Fatalf("harness: %v", err)
		return nil
	}
	t.Cleanup(func() { _ = os.RemoveAll(root) })
	if !isPlainFolder(root) {
		t.Fatalf("harness: the temporary folder holds more than ASCII letters, digits, \"/\", \".\", \"_\" and \"-\", " +
			"which Docker's mounts can't name as it's written")
		return nil
	}
	if err := layOut(root, port, release, o); err != nil {
		t.Fatalf("harness: laying the relay out: %v", err)
		return nil
	}
	ctx, cancel := context.WithTimeout(context.Background(), startWithin)
	defer cancel()
	if o.Profile != nil {
		bin := filepath.Join(root, filepath.FromSlash(programs))
		if err := build(ctx, h.run, Platform{OS: "linux", Arch: arch}, bin, "relay-policy"); err != nil {
			t.Fatalf("harness: %v", err)
			return nil
		}
	}
	image := "relay-harness/strfry:" + release.Version
	building := command{name: "docker", args: []string{"build", "--tag", image, "--progress", "plain", "-"},
		input: dockerfile}
	if _, err := h.run.output(ctx, building); err != nil {
		t.Fatalf("harness: building strfry's image: %v", err)
		return nil
	}
	container := "relay-harness-" + strconv.Itoa(port)
	running := command{name: "docker", args: runArguments(container, image, root, os.Getuid(), os.Getgid())}
	if _, err := h.run.output(ctx, running); err != nil {
		h.remove(container)
		t.Fatalf("harness: starting strfry: %v", err)
		return nil
	}
	t.Cleanup(func() {
		if err := h.remove(container); err != nil {
			t.Errorf("harness: removing strfry's container: %v", err)
		}
	})
	relay := &Relay{url: "ws://[::1]:" + strconv.Itoa(port), container: container, root: root, host: h}
	if err := h.awaitAnswer(ctx, container, relay.url); err != nil {
		t.Fatalf("harness: %v", err)
		return nil
	}
	return relay
}

// refuse ends a test Docker can't run the relay for: it skips it, saying why, or fails it when required.
func refuse(t testing.TB, required bool, why string) {
	t.Helper()
	if required {
		t.Fatalf("harness: %s; %s is 1, so the test fails rather than skips", why, RequireDocker)
		return
	}
	t.Skipf("harness: %s; the test runs strfry in Docker on Linux, as CI's harness job does, which sets %s to 1 so "+
		"it fails rather than skips", why, RequireDocker)
}

// dockerArch is the processor Docker's server runs on, as GOARCH names it; or, where Docker can't run the relay,
// why not.
func (h host) dockerArch() (arch, why string) {
	if h.goos != "linux" {
		return "", "Docker shares the host's network, where the relay listens, on Linux alone, and this is " + h.goos
	}
	ctx, cancel := context.WithTimeout(context.Background(), askWithin)
	defer cancel()
	out, err := h.run.output(ctx, command{name: "docker", args: []string{"version", "--format", "{{.Server.Arch}}"}})
	if err != nil {
		return "", "Docker can't be reached: " + err.Error()
	}
	arch = strings.TrimSpace(string(out))
	if arch == "" || strings.Trim(arch, "abcdefghijklmnopqrstuvwxyz0123456789") != "" {
		return "", fmt.Sprintf("Docker's server names no processor architecture Go builds for: %q", arch)
	}
	return arch, ""
}

// freePort is a port on the host's IPv6 loopback that nothing listens on as it asks.
func freePort() (int, error) {
	listener, err := net.Listen("tcp", "[::1]:0")
	if err != nil {
		return 0, err
	}
	defer listener.Close()
	return listener.Addr().(*net.TCPAddr).Port, nil
}

// isPlainFolder reports whether folder is an absolute path of ASCII letters, digits, "/", ".", "_" and "-" alone,
// which a Docker mount names as it's written.
func isPlainFolder(folder string) bool {
	for _, c := range []byte(folder) {
		if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '/' || c == '.' || c == '_' ||
			c == '-') {
			return false
		}
	}
	return filepath.IsAbs(folder)
}

// The instance the harness renders: its name, its profile's path in its folder, and where its files sit on the host,
// as the container sees them.
const (
	instanceName = "harness"
	profileName  = "policy.json"
	programs     = "/opt/relay/harness/bin"
	relayData    = "/var/lib/harness/relay"
	database     = relayData + "/db"
	policyData   = "/var/lib/harness/policy"
	moderation   = "/var/lib/harness/moderation"
	banList      = relayData + "/bans/bans.jsonl"
	strfryConf   = "/opt/relay/harness/strfry.conf"
	strfry       = "/usr/local/bin/strfry" // where Dockerfile.strfry installs strfry in its image
)

// mount is a folder the container mounts from the relay's folder, at its own path, and whether read-only.
type mount struct {
	path     string
	readOnly bool
}

// mounts are the folders the container mounts: the programs and the files rendered for them, and the instance's
// folder with its profile, read-only; and the modules' data.
func mounts() []mount {
	return []mount{{path: "/opt/relay/harness", readOnly: true}, {path: "/etc/relay/harness", readOnly: true},
		{path: "/var/lib/harness"}}
}

// layOut writes, under root, the files of an instance of one relay on port, pinned to release, with the write policy
// o gives, if any: the files the render gives the host, each at its path on the host; the profile, and the files beside
// it, in the instance's folder; the folders the container mounts and its modules keep their data in; and, for a write
// policy, an empty ban list, which relay-policy doesn't start without.
func layOut(root string, port int, release Release, o Options) error {
	in, err := instanceOf(port, release, o)
	if err != nil {
		return err
	}
	folder := filepath.Join(root, "etc", "relay", instanceName)
	if err := os.MkdirAll(folder, 0o755); err != nil {
		return err
	}
	folders := []string{programs, database}
	if o.Profile != nil {
		if err := writeFile(filepath.Join(folder, profileName), o.Profile, 0o644); err != nil {
			return err
		}
		for path, data := range o.Files {
			if !config.IsRelativePath(path) {
				return fmt.Errorf("%q isn't a path from the profile's folder", path)
			}
			if err := writeFile(filepath.Join(folder, filepath.FromSlash(path)), data, 0o644); err != nil {
				return err
			}
		}
		if err := writeFile(filepath.Join(root, filepath.FromSlash(banList)), nil, 0o600); err != nil {
			return err
		}
		folders = append(folders, policyData)
	}
	files, err := render.Render(in, os.DirFS(folder))
	if err != nil {
		return err
	}
	for _, f := range files {
		if path, onHost := strings.CutPrefix(f.Path, "host/"); onHost {
			if err := writeFile(filepath.Join(root, filepath.FromSlash(path)), f.Data, f.Mode); err != nil {
				return err
			}
		}
	}
	for _, data := range folders {
		if err := os.MkdirAll(filepath.Join(root, filepath.FromSlash(data)), 0o755); err != nil {
			return err
		}
	}
	return nil
}

// instanceOf is the instance of one relay on port, pinned to release, with a write policy when o gives its profile, as
// instance.Parse reads its file, so the harness renders only an instance the format takes. Beside a write policy it
// names a moderation worker, which the harness doesn't run: the render gives the plugin a spool for ticket drafts only
// for an instance that has one, and a profile whose content rule flags needs the spool.
func instanceOf(port int, release Release, o Options) (instance.Instance, error) {
	modules := []map[string]any{{"module": instance.Relay, "data": relayData, "port": port, "software": release}}
	if o.Profile != nil {
		policy := map[string]any{"module": instance.Policy, "data": policyData, "profile": profileName}
		if o.Catalogue != "" {
			policy["catalogue"] = o.Catalogue
		}
		modules = append(modules, policy, map[string]any{"module": instance.Moderation, "data": moderation,
			"profile": "moderation.json", "retention": map[string]string{"cases": "30d", "evidence": "30d"}})
	}
	file, err := json.Marshal(map[string]any{
		"v": instance.Version, "name": instanceName, "hostnames": []string{"relay.example.com"},
		"host":    map[string]string{"provider": "harness", "region": "local", "size": "test"},
		"modules": modules,
	})
	if err != nil {
		return instance.Instance{}, err
	}
	return instance.Parse(file)
}

// writeFile writes data to the file at path, with its folders, and gives it mode, whatever the process's umask.
func writeFile(path string, data []byte, mode os.FileMode) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	if err := os.WriteFile(path, data, mode); err != nil {
		return err
	}
	return os.Chmod(path, mode)
}

// runArguments are docker's arguments to run strfry's image as the container named, from the relay's files under
// root, as the user and group given: on the host's network, with no capabilities, and with the folders mounts names.
func runArguments(container, image, root string, user, group int) []string {
	args := []string{"run", "--detach", "--name", container, "--network", "host",
		"--user", strconv.Itoa(user) + ":" + strconv.Itoa(group),
		"--cap-drop", "ALL", "--security-opt", "no-new-privileges"}
	for _, m := range mounts() {
		spec := "type=bind,source=" + filepath.Join(root, filepath.FromSlash(m.path)) + ",target=" + m.path
		if m.readOnly {
			spec += ",readonly"
		}
		args = append(args, "--mount", spec)
	}
	return append(args, image, "--config="+strfryConf, "relay")
}

// awaitAnswer waits until the relay at url, in the container named, answers a WebSocket's opening handshake, trying
// again a while after each try that fails, until the container stops, or ctx ends, or answerWithin passes.
func (h host) awaitAnswer(ctx context.Context, container, url string) error {
	ctx, cancel := context.WithTimeout(ctx, answerWithin)
	defer cancel()
	for {
		conn, err := ws.Dial(ctx, url, ws.DialOptions{Options: ws.Options{MaxMessage: maxMessage}})
		if err == nil {
			_ = conn.Close(ws.NormalClosure, "", time.Now().Add(closeWithin))
			return nil
		}
		asking := command{name: "docker", args: []string{"inspect", "--format", "{{.State.Status}}", container}}
		if state, err := h.run.output(ctx, asking); err == nil {
			if status := strings.TrimSpace(string(state)); status == "exited" || status == "dead" {
				return fmt.Errorf("strfry stopped before it answered; %s", h.logs(container))
			}
		}
		select {
		case <-ctx.Done():
			return fmt.Errorf("strfry didn't answer on %s within %v; %s", url, answerWithin, h.logs(container))
		case <-time.After(retryAfter):
		}
	}
}

// logs is the end of the container's log, as a failure shows it.
func (h host) logs(container string) string {
	ctx, cancel := context.WithTimeout(context.Background(), askWithin)
	defer cancel()
	out, err := h.run.output(ctx, command{name: "docker", args: []string{"logs", "--tail", logLines, container},
		merged: true})
	if err != nil {
		return "its log can't be read: " + err.Error()
	}
	return "its log ends:\n" + string(out)
}

// remove removes the container named, running or not.
func (h host) remove(container string) error {
	ctx, cancel := context.WithTimeout(context.Background(), askWithin)
	defer cancel()
	_, err := h.run.output(ctx, command{name: "docker", args: []string{"rm", "--force", container}})
	return err
}

// Publish sends event to the relay as a client does, and gives the relay's answer: its OK for the event. It fails
// the test, saying why, when the relay can't be reached, sends a message that doesn't read, or doesn't answer within
// a while.
func (r *Relay) Publish(t testing.TB, event nostr.Event) nostr.RelayMessage {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), answerWithin)
	defer cancel()
	answer, err := publish(ctx, r.url, event)
	if err != nil {
		t.Fatalf("harness: publishing an event: %v", err)
	}
	return answer
}

// publish sends event to the relay at url, and gives its OK for the event, as converse reads the relay's messages.
func publish(ctx context.Context, url string, event nostr.Event) (nostr.RelayMessage, error) {
	message, err := nostr.EventMessage(event)
	if err != nil {
		return nostr.RelayMessage{}, err
	}
	var answer nostr.RelayMessage
	err = converse(ctx, url, message, func(m nostr.RelayMessage) bool {
		answer = m
		return m.Type == nostr.MessageOK && m.EventID == event.ID
	})
	if err != nil {
		return nostr.RelayMessage{}, err
	}
	return answer, nil
}

// Answer is the relay's answer to a request (Read): the stored events it serves, in the order it sends them, until it
// says it has sent them all (EOSE); or, when it refuses the request, its reason, as it closes the request (CLOSED) or
// sends a notice in an answer's place (NOTICE), with the events it sent before.
type Answer struct {
	// Events are the events the relay serves, in the order it sends them, as nostr reads them, not verified.
	Events []nostr.Event
	// Refusal is the relay's reason, in its own words, when it refuses the request; "" when it serves it.
	Refusal string
}

// readSubscription is the ID of the subscription Read asks for: each read is a connection of its own, so one ID
// serves them all.
const readSubscription = "harness"

// Read sends the relay a request with the filters given, as a client does, and gives its answer: the stored events
// it serves, or its refusal. It fails the test, saying why, when the relay can't be reached, sends a message that
// doesn't read, hangs up before it answers, or doesn't answer within a while.
func (r *Relay) Read(t testing.TB, filters ...nostr.Filter) Answer {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), answerWithin)
	defer cancel()
	answer, err := read(ctx, r.url, filters)
	if err != nil {
		t.Fatalf("harness: reading the relay: %v", err)
		return Answer{}
	}
	return answer
}

// read sends a request with filters to the relay at url, and gives its answer, as converse reads the relay's
// messages: its events until EOSE, or its refusal; another subscription's messages, and an OK, aren't the answer's.
func read(ctx context.Context, url string, filters []nostr.Filter) (Answer, error) {
	request, err := nostr.RequestMessage(readSubscription, filters...)
	if err != nil {
		return Answer{}, err
	}
	var answer Answer
	err = converse(ctx, url, request, func(m nostr.RelayMessage) bool {
		switch {
		case m.Type == nostr.MessageNotice:
		case m.Subscription != readSubscription:
			return false
		case m.Type == nostr.MessageEvent:
			answer.Events = append(answer.Events, m.Event)
			return false
		case m.Type == nostr.MessageEndOfStored:
			return true
		case m.Type != nostr.MessageClosed:
			return false
		}
		answer.Refusal = m.Text
		return true
	})
	if err != nil {
		return Answer{}, err
	}
	return answer, nil
}

// converse sends message to the relay at url, as a client does, over a connection of its own, and hands each message
// the relay sends to answered, in order, until answered says the relay has answered, the connection fails, a message
// doesn't read, or ctx ends.
func converse(ctx context.Context, url string, message []byte, answered func(nostr.RelayMessage) bool) error {
	conn, err := ws.Dial(ctx, url, ws.DialOptions{Options: ws.Options{MaxMessage: maxMessage}})
	if err != nil {
		return err
	}
	hangUp := func() { _ = conn.Close(ws.NormalClosure, "", time.Now().Add(closeWithin)) }
	defer hangUp()
	defer context.AfterFunc(ctx, hangUp)()
	if err := conn.Write(ws.Text, message); err != nil {
		return errors.Join(err, ctx.Err())
	}
	for {
		kind, data, err := conn.Read()
		if err != nil {
			return errors.Join(err, ctx.Err())
		}
		if kind != ws.Text {
			continue
		}
		relayMessage, err := nostr.ParseRelayMessage(data)
		if err != nil {
			return err
		}
		if answered(relayMessage) {
			return nil
		}
	}
}

// Run runs strfry's command line in the relay's container, on the relay's configuration and database, as an operator
// runs it beside the relay: strfry import, say, which reads events from its input, one JSON object a line, or strfry
// delete --filter=<filter>, which deletes the events the filter matches. It hands input to strfry's standard input
// when it isn't nil, and gives what strfry wrote to its standard output. It fails the test, saying why, with the end
// of what strfry wrote to its standard error, when strfry fails or doesn't end within a while.
func (r *Relay) Run(t testing.TB, input []byte, args ...string) []byte {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), answerWithin)
	defer cancel()
	out, err := r.host.run.output(ctx, command{name: "docker", args: execArguments(r.container, input != nil, args...),
		input: input})
	if err != nil {
		what := "strfry"
		if len(args) > 0 {
			what += " " + args[0]
		}
		t.Fatalf("harness: running %s: %v", what, err)
		return nil
	}
	return out
}

// execArguments are docker's arguments to run strfry's command line, with args, in the container named, on the
// relay's configuration: with its standard input open, when it's given input.
func execArguments(container string, withInput bool, args ...string) []string {
	arguments := []string{"exec"}
	if withInput {
		arguments = append(arguments, "--interactive")
	}
	return append(append(arguments, container, strfry, "--config="+strfryConf), args...)
}

// command is a program the harness runs: its name and arguments, what it adds to the test's environment, its input,
// the folder it runs in, the test's own when it's empty, and whether its standard error is merged into what it gives.
type command struct {
	name   string
	args   []string
	env    []string
	input  []byte
	dir    string
	merged bool
}

// runner runs the programs the harness drives: go, docker and the tree's checks. The harness's own tests give it a
// fake.
type runner interface {
	// output runs c until it exits or ctx ends, and gives what it wrote to its standard output; or an error that
	// gives the end of what it wrote to its standard error, or of all it wrote when c merges the two, when it fails.
	output(ctx context.Context, c command) ([]byte, error)
}

// execRunner runs programs on the test's machine.
type execRunner struct{}

// output runs c on the test's machine, as runner says.
func (execRunner) output(ctx context.Context, c command) ([]byte, error) {
	run := exec.CommandContext(ctx, c.name, c.args...)
	run.Env, run.Dir = append(os.Environ(), c.env...), c.dir
	if c.input != nil {
		run.Stdin = bytes.NewReader(c.input)
	}
	var out bytes.Buffer
	errs := &tail{most: errorTail}
	run.Stdout, run.Stderr = &out, errs
	if c.merged {
		both := io.MultiWriter(&out, errs)
		run.Stdout, run.Stderr = both, both
	}
	if err := run.Run(); err != nil {
		what := c.name
		if len(c.args) > 0 {
			what += " " + c.args[0]
		}
		return nil, fmt.Errorf("%s: %w: %s", what, err, bytes.TrimSpace(errs.kept))
	}
	return out.Bytes(), nil
}

// tail keeps the last bytes written to it, at most most of them.
type tail struct {
	most int
	kept []byte
}

// Write keeps p's end, as tail says.
func (t *tail) Write(p []byte) (int, error) {
	t.kept = append(t.kept, p...)
	if extra := len(t.kept) - t.most; extra > 0 {
		t.kept = append(t.kept[:0], t.kept[extra:]...)
	}
	return len(p), nil
}
