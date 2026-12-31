package main

import (
	"bytes"
	"context"
	"crypto/x509"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"sync/atomic"
	"syscall"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/monitor"
	"github.com/noidme-git/NamusKit/relay/monitor/monitortest"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/seal"
	"github.com/noidme-git/NamusKit/relay/wrap"
)

// The child: this test binary, run again with childAddress set, runs the program as main does, with the arguments
// it's given, but reaches every host at the fakes' address on loopback, over TLS that trusts their certificate
// alone, which childCertificate gives in base64.
const (
	childAddress     = "RELAY_MONITOR_TEST_ADDRESS"
	childCertificate = "RELAY_MONITOR_TEST_CERTIFICATE"
)

func TestMain(m *testing.M) {
	if address := os.Getenv(childAddress); address != "" {
		os.Exit(child(address, os.Getenv(childCertificate)))
	}
	os.Exit(m.Run())
}

// child runs the program as main does, reaching the fakes at address, whose certificate is certificate, its DER in
// base64. It exits 3 for a certificate it can't read.
func child(address, certificate string) int {
	der, err := base64.StdEncoding.DecodeString(certificate)
	if err != nil {
		return 3
	}
	parsed, err := x509.ParseCertificate(der)
	if err != nil {
		return 3
	}
	reach := monitortest.NewReach(address, parsed)
	return serve(os.Args[1:], os.Stderr, network{tls: reach.TLS, dial: reach.Dial, transport: reach.Transport()})
}

// patience is how long a test waits for what the program does: far longer than its start and a round of checks
// take on a loaded machine.
const patience = time.Minute

// canaryBlob is the SHA-256 of the blob the blob server's canary asks for. The tests' blob server keeps no blob, so
// that canary fails, and its alert goes.
const canaryBlob = "b1674191a88ec5cdd733e4240a81803105dc412d6c6708d53ab94fc248f4f553"

// refusal is the reason the tests' relay refuses the instance's refused kind, 4, with, as its policy profile gives
// it.
const refusal = "blocked: not on this relay [kinds]"

// hiddenWord stands in the value of each secret but the monitor's key, so a test can tell that the program writes
// none.
const hiddenWord = "hidden-word"

// canaryKinds are the tests' instance's canaries but its key and alerts: a round every hour, so a test sees one, and
// a canary for each of the instance's modules.
const canaryKinds = `"every":"1h","accepted":1,"refused":4,` +
	`"listing":{"kind":30402,"category":"canary-reserved","tags":[["g","u4pruy"]]}`

// webhookAlerts are alerts that go by webhook, to the URL in one secret, with the credential in the other.
const webhookAlerts = `{"webhook":{"url":"#secret:alerts-webhook","authorization":"#secret:alerts-token"}}`

// canaries are the tests' instance's canaries, which name the monitor's key, with their alerts going by alerts.
func canaries(alerts string) string {
	return `{` + canaryKinds + `,"key":"#secret:monitor-key","alerts":` + alerts + `}`
}

// keyText is the monitor's key, as its key file holds it.
func keyText() string {
	return hex.EncodeToString(nostrtest.SecretKey("monitor"))
}

// operator is the mailbox of the operator's key, which the alerts may go to by gift wrap.
func operator() *contracttest.Mailbox {
	return contracttest.NewMailbox("operator", nil, time.Now, wrap.Options{})
}

// files are the files the program reads, in a folder of the test's, and the told journal it keeps there, which
// isn't there until it makes it.
type files struct {
	instance, push, key, webhook, state string
}

// writeFile writes text to the file at path, with mode.
func writeFile(t *testing.T, path, text string, mode os.FileMode) {
	t.Helper()
	if err := os.WriteFile(path, []byte(text), mode); err != nil {
		t.Fatal(err)
	}
	if err := os.Chmod(path, mode); err != nil {
		t.Fatal(err)
	}
}

// writeFiles writes the tests' instance file, with canaries when they aren't empty, the files of the secrets it
// names, which only their owner may read, and the push relay's list of keys and labels, and gives them.
func writeFiles(t *testing.T, canaries string) files {
	t.Helper()
	dir := t.TempDir()
	f := files{instance: filepath.Join(dir, "instance.json"), push: filepath.Join(dir, "push.json"),
		key: filepath.Join(dir, "monitor.key"), webhook: filepath.Join(dir, "alerts-webhook"),
		state: filepath.Join(dir, "told")}
	token := filepath.Join(dir, "alerts-token")
	writeFile(t, f.key, keyText()+"\n", 0o600)
	writeFile(t, f.webhook, "https://hooks.example.org/alerts?token="+hiddenWord+"\n", 0o600)
	writeFile(t, token, "Bearer "+hiddenWord+"\n", 0o600)
	key, labels := monitortest.PushKey().ServerKey(), monitortest.PushLabels()
	writePush(t, f.push, fmt.Sprintf(`{"v":1,"apps":{"sample":{"keyID":%d,"key":"%x","request":%s,"answer":%s}}}`,
		key.ID, key.Key, monitortest.Quoted(string(labels.Request)), monitortest.Quoted(string(labels.Answer))))
	if canaries != "" {
		canaries = `"canaries":` + canaries + `,`
	}
	apps := `[{"name":"sample","profile":"profiles/sample.json"}]`
	route := func(hostname, path string) string { return `{"hostname":"` + hostname + `","path":"` + path + `"}` }
	writeFile(t, f.instance, `{"v":1,"name":"sample",
 "host":{"provider":"example-cloud","region":"region-1","size":"small"},
 "hostnames":["relay.example.org","blobs.example.org"],
 "modules":[
  {"module":"relay","data":"/var/lib/sample/relay","port":7777,"nip11":{"name":"Sample relay"}},
  {"module":"gate","data":"/var/lib/sample/gate","profile":"profiles/gate.json","port":7778,
   "route":`+route("relay.example.org", "/")+`},
  {"module":"policy","data":"/var/lib/sample/policy","profile":"profiles/policy.json"},
  {"module":"search","data":"/var/lib/sample/search","profile":"profiles/search.json","port":7779,
   "route":`+route("relay.example.org", "/search")+`,"clientAddressHeader":"x-client-address"},
  {"module":"blob","data":"/var/lib/sample/blob","port":7780,"route":`+route("blobs.example.org", "/")+`,
   "apps":`+apps+`},
  {"module":"push","data":"/var/lib/sample/push","port":7781,"route":`+route("relay.example.org", "/push/v1")+`,
   "apps":`+apps+`}],
 `+canaries+`
 "secrets":{"monitor-key":"`+f.key+`","alerts-webhook":"`+f.webhook+`","alerts-token":"`+token+`"}}`, 0o644)
	return f
}

// webhookPost is what the tests' webhook service was sent.
type webhookPost struct {
	path, query, authorization string
	body                       []byte
}

// modules are the fakes of the tests' instance's modules, served over TLS on loopback as its tunnel serves them,
// whichever host a request names: relay.example.org's requests go to search or the push relay by their paths, and
// the rest to the gate in front of the relay, which asks for logins; blobs.example.org's go to a blob server that
// keeps no blob. Beside them, hooks.example.org's go to the webhook service the alerts may go to, which answers with
// hookStatus where a test sets one, and messages.example.org's to a relay the instance doesn't run, which the
// operator reads private messages on, and which the alerts may go to by gift wrap.
type modules struct {
	relay, search, messages *monitortest.Relay
	posts                   chan webhookPost
	hookStatus              atomic.Int32
	address                 string
	certificate             *x509.Certificate
}

// serveModules serves the fakes until the test ends.
func serveModules(t *testing.T) *modules {
	t.Helper()
	m := &modules{relay: monitortest.NewRelay(), messages: monitortest.NewRelay(), posts: make(chan webhookPost, 4)}
	m.messages.URL = "wss://messages.example.org/"
	m.search = monitortest.NewRelay()
	search, push := m.search, &monitortest.PushRelay{Status: http.StatusOK, Answer: `{"result":"ok"}`}
	m.relay.Challenge = "a challenge"
	m.relay.Document = `{"name":"Sample relay"}`
	m.relay.Refusals[4] = refusal
	m.relay.URL = "wss://relay.example.org/"
	search.URL = "wss://relay.example.org/search"
	search.Indexes = m.relay
	relaying, searching, pushing, messaging := m.relay.Handler(t), search.Handler(t), push.Handler(), m.messages.Handler(t)
	reach, certificate := monitortest.ServeTLS(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.Host == "messages.example.org":
			messaging.ServeHTTP(w, r)
		case r.Host == "hooks.example.org":
			body, _ := io.ReadAll(r.Body)
			select {
			case m.posts <- webhookPost{path: r.URL.Path, query: r.URL.RawQuery,
				authorization: r.Header.Get("Authorization"), body: body}:
			default:
			}
			if status := m.hookStatus.Load(); status != 0 {
				w.WriteHeader(int(status))
			}
		case r.Host == "blobs.example.org":
			w.WriteHeader(http.StatusNotFound)
		case r.URL.Path == "/search":
			searching.ServeHTTP(w, r)
		case r.URL.Path == "/push/v1":
			pushing.ServeHTTP(w, r)
		default:
			relaying.ServeHTTP(w, r)
		}
	}))
	m.address, m.certificate = reach.Address, certificate
	return m
}

// program is the program, running as the child in a process of its own.
type program struct {
	cmd    *exec.Cmd
	stderr bytes.Buffer
	exited chan struct{} // closed once the process has exited and all it wrote is in stderr
}

// startProgram starts the program with args, reaching m's modules. The test kills it as it ends, if it still runs.
func startProgram(t *testing.T, m *modules, args ...string) *program {
	t.Helper()
	self, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	p := &program{cmd: exec.Command(self, args...), exited: make(chan struct{})}
	p.cmd.Env = append(os.Environ(), childAddress+"="+m.address,
		childCertificate+"="+base64.StdEncoding.EncodeToString(m.certificate.Raw))
	p.cmd.Stderr = &p.stderr
	if err := p.cmd.Start(); err != nil {
		t.Fatal(err)
	}
	go func() {
		_ = p.cmd.Wait()
		close(p.exited)
	}()
	t.Cleanup(func() {
		_ = p.cmd.Process.Kill()
		<-p.exited
	})
	return p
}

// fail ends the test with what, once it has killed the program, and what the program wrote.
func (p *program) fail(t *testing.T, what string) {
	t.Helper()
	_ = p.cmd.Process.Kill()
	<-p.exited
	t.Fatalf("%s; the program wrote:\n%s", what, p.stderr.String())
}

// stop stops the program with SIGTERM, as a service manager does, and gives its exit status and what it wrote.
func (p *program) stop(t *testing.T) (int, string) {
	t.Helper()
	if err := p.cmd.Process.Signal(syscall.SIGTERM); err != nil {
		t.Fatal(err)
	}
	select {
	case <-p.exited:
	case <-time.After(patience):
		p.fail(t, "the program didn't stop")
	}
	return p.cmd.ProcessState.ExitCode(), p.stderr.String()
}

// postedAlert waits for the alert the webhook service is posted, checks that it went to the URL, with the credential,
// that the instance's secrets hold, and gives its text.
func postedAlert(t *testing.T, m *modules, p *program) string {
	t.Helper()
	select {
	case post := <-m.posts:
		if post.path != "/alerts" || post.query != "token="+hiddenWord || post.authorization != "Bearer "+hiddenWord {
			t.Errorf("the alert was posted to %s?%s with Authorization %q, want the secrets' URL and credential",
				post.path, post.query, post.authorization)
		}
		var body struct {
			Text string `json:"text"`
		}
		if err := json.Unmarshal(post.body, &body); err != nil {
			t.Fatalf("the alert isn't JSON: %v", err)
		}
		return body.Text
	case <-p.exited:
		p.fail(t, "the program exited")
	case <-time.After(patience):
		p.fail(t, "the webhook service was posted no alert")
	}
	return ""
}

// wrappedAlert waits for the alert the operator's relay is given, opens it with the operator's key, checks that the
// monitor's key sealed it and that the instance's relay was given none, and gives its text.
func wrappedAlert(t *testing.T, m *modules, p *program) string {
	t.Helper()
	deadline := time.After(patience)
	for {
		select {
		case event := <-m.messages.Kept:
			for _, kept := range m.relay.Events() {
				if kept.Kind == 1059 {
					t.Error("the instance's relay was given an alert, want the operator's relay alone")
				}
			}
			opened, err := operator().Unwrap(context.Background(), event)
			if err != nil {
				t.Fatalf("the operator can't open the alert: %v", err)
			}
			if opened.Seal.PubKey != nostrtest.NewSigner("monitor").PublicKey() ||
				opened.Rumor.Kind != monitor.DefaultAlertKind {
				t.Errorf("the alert is of kind %d, sealed by %s: want the monitor's kind, from the monitor's key",
					opened.Rumor.Kind, opened.Seal.PubKey)
			}
			return opened.Rumor.Content
		case <-p.exited:
			p.fail(t, "the program exited")
		case <-deadline:
			p.fail(t, "the relay was given no alert")
		}
	}
}

func TestTheProgramChecksAnInstancesModulesAndAlertsItsOperatorUntilStopped(t *testing.T) {
	npub, err := seal.EncodeNPub(operator().PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		name   string
		alerts string
		alert  func(t *testing.T, m *modules, p *program) string
	}{
		{"alerts by webhook", webhookAlerts, postedAlert},
		{"alerts by gift wrap", `{"giftWrap":{"to":"` + npub + `","relay":"wss://messages.example.org/"}}`,
			wrappedAlert},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			m := serveModules(t)
			f := writeFiles(t, canaries(test.alerts))
			p := startProgram(t, m, "-instance", f.instance, "-state", f.state, "-refusal", refusal, "-blob", canaryBlob,
				"-push", f.push)

			// The blob server keeps no blob, and every other module answers as it should: so an alert of
			// blob.head alone shows that the program made each canary the instance asks for, and reached its
			// module as the instance says.
			if text := test.alert(t, m, p); strings.Contains(text, "\n") ||
				!strings.HasPrefix(text, "blob.head is failing since ") {
				t.Errorf("alerted %q, want blob.head failing, alone", text)
			}
			status, stderr := p.stop(t)
			if status != 0 {
				t.Errorf("exited %d once stopped, want 0; it wrote:\n%s", status, stderr)
			}
			for _, want := range []string{"relay-monitor: checking 7 canaries every 1h0m0s\n",
				"relay-monitor: monitor: blob.head is failing\n", "relay-monitor: stopped\n"} {
				if !strings.Contains(stderr, want) {
					t.Errorf("wrote %q, want a line %q", stderr, want)
				}
			}
			if strings.Contains(stderr, hiddenWord) || strings.Contains(stderr, keyText()) {
				t.Error("the program wrote a secret's value")
			}
			want := map[string]monitor.State{"relay.nip11": monitor.Passing, "relay.accepted": monitor.Passing,
				"relay.refused": monitor.Passing, "gate.login": monitor.Passing, "search.listing": monitor.Passing,
				"blob.head": monitor.Failing, "push.hello.sample": monitor.Passing}
			if got := toldIn(t, f.state); !reflect.DeepEqual(got, want) {
				t.Errorf("the program kept %v as told, want %v", got, want)
			}
		})
	}
}

// keepTold keeps told in the told journal at path, as an earlier run of the program left it.
func keepTold(t *testing.T, path string, told map[string]monitor.State) {
	t.Helper()
	journal, err := monitor.OpenToldJournal(path, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer journal.Close()
	if err := journal.Save(told); err != nil {
		t.Fatal(err)
	}
}

// toldIn is what the told journal at path holds.
func toldIn(t *testing.T, path string) map[string]monitor.State {
	t.Helper()
	journal, err := monitor.OpenToldJournal(path, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer journal.Close()
	told, err := journal.Load()
	if err != nil {
		t.Fatal(err)
	}
	return told
}

// The program tells what changed while it was stopped: its last run told the operator that relay.nip11 was failing,
// and it passes now, so the first alert says so, beside the blob server's canary, which fails.
func TestTheProgramTellsWhatChangedWhileItWasStopped(t *testing.T) {
	m := serveModules(t)
	f := writeFiles(t, canaries(webhookAlerts))
	keepTold(t, f.state, map[string]monitor.State{"relay.nip11": monitor.Failing})
	p := startProgram(t, m, "-instance", f.instance, "-state", f.state, "-refusal", refusal, "-blob", canaryBlob,
		"-push", f.push)

	lines := strings.Split(postedAlert(t, m, p), "\n")
	if len(lines) != 2 || !strings.HasPrefix(lines[0], "relay.nip11 is passing since ") ||
		!strings.HasPrefix(lines[1], "blob.head is failing since ") {
		t.Errorf("alerted %q, want relay.nip11 passing, then blob.head failing", lines)
	}
	if status, stderr := p.stop(t); status != 0 {
		t.Errorf("exited %d once stopped, want 0; it wrote:\n%s", status, stderr)
	}
	if got := toldIn(t, f.state); got["relay.nip11"] != monitor.Passing || got["blob.head"] != monitor.Failing {
		t.Errorf("the program kept %v as told, want relay.nip11 passing and blob.head failing", got)
	}
}

func TestTheProgramStartsOnlyWithWhatItNeeds(t *testing.T) {
	args := func(f files, refusal string) []string {
		return []string{"-instance", f.instance, "-state", f.state, "-refusal", refusal, "-blob", canaryBlob,
			"-push", f.push}
	}
	tests := []struct {
		name       string
		canaries   string
		edit       func(t *testing.T, f files) []string
		wantStatus int
		wantWords  string
	}{
		{"no arguments", canaries(webhookAlerts), func(*testing.T, files) []string { return nil },
			2, "relay-monitor: -instance is required\n"},
		{"a flag it doesn't take", canaries(webhookAlerts), func(_ *testing.T, f files) []string {
			return []string{"-instance", f.instance, "-every", "5m"}
		}, 2, "relay-monitor: flag provided but not defined: -every\n"},
		{"an argument that isn't a flag", canaries(webhookAlerts), func(_ *testing.T, f files) []string {
			return []string{"-instance", f.instance, "now"}
		}, 2, "relay-monitor: an argument that isn't a flag\n"},
		{"no told journal", canaries(webhookAlerts), func(_ *testing.T, f files) []string {
			return []string{"-instance", f.instance, "-refusal", refusal, "-blob", canaryBlob, "-push", f.push}
		}, 2, "relay-monitor: -state is required\n"},
		{"a refusal written as no relay writes one", canaries(webhookAlerts), func(_ *testing.T, f files) []string {
			return args(f, "not on this relay")
		}, 2, "relay-monitor: -refusal isn't a reason as a relay writes one\n"},
		{"an instance file that isn't there", canaries(webhookAlerts), func(_ *testing.T, f files) []string {
			return []string{"-instance", f.instance + ".missing", "-state", f.state}
		}, 1, "no such file or directory\n"},
		{"an instance file the format refuses", canaries(webhookAlerts), func(t *testing.T, f files) []string {
			data, err := os.ReadFile(f.instance)
			if err != nil {
				t.Fatal(err)
			}
			writeFile(t, f.instance, strings.Replace(string(data), `{"v":1,`, `{"v":2,`, 1), 0o644)
			return args(f, refusal)
		}, 1, `instance.json: $.v: not a version this reader takes: "v" is 1` + "\n"},
		{"an instance nothing monitors", "", func(_ *testing.T, f files) []string { return args(f, refusal) },
			1, "relay-monitor: the instance names no canaries\n"},
		{"canaries that name no key", `{` + canaryKinds + `,"alerts":` + webhookAlerts + `}`,
			func(_ *testing.T, f files) []string { return args(f, refusal) },
			1, "relay-monitor: the instance's canaries name no key for the monitor\n"},
		{"a key file others may read", canaries(webhookAlerts), func(t *testing.T, f files) []string {
			writeFile(t, f.key, keyText()+"\n", 0o644)
			return args(f, refusal)
		}, 1, "monitor.key has mode 0644: keyfile: a mode wider than its owner's reading and writing"},
		{"a key file that holds no key", canaries(webhookAlerts), func(t *testing.T, f files) []string {
			writeFile(t, f.key, "a "+hiddenWord+"\n", 0o600)
			return args(f, refusal)
		}, 1, "relay-monitor: the monitor's key: not a secret key\n"},
		{"a push list of another version", canaries(webhookAlerts), func(t *testing.T, f files) []string {
			writePush(t, f.push, `{"v":2,"apps":{}}`)
			return args(f, refusal)
		}, 1, `push.json: $.v: not a version this program reads: "v" is 1` + "\n"},
		{"a push key that isn't one", canaries(webhookAlerts), func(t *testing.T, f files) []string {
			writePush(t, f.push, `{"v":1,"apps":{"sample":{"keyID":1,"key":"abc","request":"r","answer":"a"}}}`)
			return args(f, refusal)
		}, 1, "push.json: $.apps.sample.key: not an X25519 public key: 64 hex digits\n"},
		{"canaries it can't make", canaries(webhookAlerts), func(_ *testing.T, f files) []string {
			return []string{"-instance", f.instance, "-state", f.state, "-blob", canaryBlob, "-push", f.push}
		}, 1, "the instance's canaries name a refused kind, and the setup gives no refusal to expect\n"},
		{"alerts it can't send", canaries(webhookAlerts), func(t *testing.T, f files) []string {
			writeFile(t, f.webhook, "http://hooks.example.org/alerts?token="+hiddenWord+"\n", 0o600)
			return args(f, refusal)
		}, 1, "webhook: not a URL it posts to: https, or http to a loopback address, with no user info or fragment\n"},
		{"a told journal in a folder that isn't there", canaries(webhookAlerts), func(_ *testing.T, f files) []string {
			f.state = filepath.Join(filepath.Dir(f.state), "missing", "told")
			return args(f, refusal)
		}, 1, "no such file or directory\n"},
		{"a told journal that doesn't read", canaries(webhookAlerts), func(t *testing.T, f files) []string {
			writeFile(t, f.state, "not a journal\n", 0o600)
			return args(f, refusal)
		}, 1, "relay-monitor: journal: a header that doesn't read\n"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f := writeFiles(t, test.canaries)
			// A context that has ended: a program that started would run one round that reaches nothing, and stop.
			ended, cancel := context.WithCancel(context.Background())
			cancel()
			var stderr bytes.Buffer
			status := run(ended, test.edit(t, f), &stderr, network{})
			written := stderr.String()
			if status != test.wantStatus || !strings.Contains(written, test.wantWords) {
				t.Errorf("exited %d, writing %q; want %d, with %q", status, written, test.wantStatus, test.wantWords)
			}
			if (status == 2) != strings.Contains(written, usage) {
				t.Errorf("wrote %q: want the usage for a command it can't run as given, and only then", written)
			}
			if strings.Contains(written, hiddenWord) || strings.Contains(written, keyText()) {
				t.Error("the program wrote a secret's value")
			}
		})
	}
}
