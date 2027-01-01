package harness

import (
	"bytes"
	"crypto/ed25519"
	"crypto/sha256"
	"crypto/x509"
	"encoding/hex"
	"encoding/pem"
	"net"
	"net/http"
	"net/http/httptest"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/seal"
	"github.com/noidme-git/NamusKit/relay/wrap"
)

// The operator's desk beside a flow's relay: mod-worker, and modctl as a moderator runs it, on keys made up from the
// seeds below.
const (
	operatorSeed = "market-operator"
	memberSeed   = "market-moderator"
	memberName   = "7f3a"
)

// What the desk's catalogue and labels say: the reason its takedowns give, its title, and the labels' namespace.
const (
	removalReason  = "scam"
	removalTitle   = "Scam or fraud"
	labelNamespace = "org.example.moderation"
)

// moderated is o for a relay a desk works beside: the operator's key may write labels, as the public-listings
// template's moderators' list says who may, and the relay takes gift wraps (kind 1059), which the template doesn't, as
// the worker publishes its notices to the relay it moderates.
func moderated(t *testing.T, o Options) Options {
	t.Helper()
	o.Files["lists/moderators"] = []byte(nostrtest.NewSigner(operatorSeed).PublicKey() + "\n")
	o.Profile = editedJSON(t, o.Profile, func(profile map[string]any) {
		for _, rule := range profile["rules"].([]any) {
			if rule := rule.(map[string]any); rule["rule"] == "kinds" {
				options := rule["options"].(map[string]any)
				options["accept"] = append(options["accept"].([]any), 1059)
			}
		}
	})
	return o
}

// desk is a moderation worker running beside a relay, and a moderator's command line for it.
type desk struct {
	program  string // modctl's path
	config   string // its configuration's path
	operator string // the operator's public key
}

// startDesk runs mod-worker beside relay until the test ends, on a profile that labels what it removes, with the
// search relay it evicts from, and gives a moderator's modctl for it. The moderator's ssh is the worker's own bridge,
// which the operator's SSH would run for them.
func startDesk(t *testing.T, relay *Relay, search searchRelay) desk {
	t.Helper()
	folder := socketFolder(t)
	at := func(name string) string { return filepath.Join(folder, name) }
	alerts := httptest.NewServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {}))
	t.Cleanup(alerts.Close)
	audit, err := x509.MarshalPKCS8PrivateKey(ed25519.NewKeyFromSeed(digestOf("market-audit")))
	if err != nil {
		t.Fatal(err)
	}
	secrets := map[string][]byte{
		"operator": hexLine(nostrtest.SecretKey(operatorSeed)), "report": hexLine(nostrtest.SecretKey("market-report")),
		"audit":  pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: audit}),
		"master": hexLine(digestOf("market-master")), "evidence": hexLine(digestOf("market-evidence")),
		"webhook": []byte(alerts.URL + "\n"), "member": hexLine(nostrtest.SecretKey(memberSeed)),
	}
	paths := map[string]string{}
	for name, data := range secrets {
		if err := writeFile(at(name+".key"), data, 0o600); err != nil {
			t.Fatal(err)
		}
		if name != "member" {
			paths[name] = at(name + ".key")
		}
	}
	member, err := seal.EncodeNPub(nostrtest.NewSigner(memberSeed).PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	worker := built(t, "mod-worker")
	day := 24 * 60 * 60
	files := map[string]any{
		"instance.json": map[string]any{"v": 1, "name": instanceName, "hostnames": []string{"relay.example.com"},
			"host": map[string]string{"provider": "harness", "region": "local", "size": "test"}, "secrets": paths,
			"modules": []map[string]any{{"module": "moderation", "data": at("data"), "profile": "moderation.json",
				"retention": map[string]string{"cases": "30d", "evidence": "180d"}},
				{"module": "search", "data": "/var/lib/harness/search", "port": 1, "profile": "search.json",
					"clientAddressHeader": "x-client-address"},
				{"module": "blob", "data": "/var/lib/harness/blob", "port": 2,
					"apps": []map[string]string{{"name": "photos", "profile": "photos.json"}}}}},
		"moderation.json": map[string]any{"v": 1, "catalogue": "catalogue.json",
			"keys": map[string]string{"operator": "#secret:operator", "report": "#secret:report",
				"audit": "#secret:audit", "master": "#secret:master", "evidence": "#secret:evidence"},
			"clocks": map[string]any{"standard": map[string]string{"acknowledgeWithin": "1d", "resolveWithin": "15d"},
				"review": map[string]string{"acknowledgeWithin": "1d", "resolveWithin": "15d"}},
			"labels":  map[string]any{"namespace": labelNamespace},
			"notices": map[string]any{"templates": "notices", "fallback": []string{"en"}},
			"alerts":  map[string]any{"rota": "rota.json", "webhook": map[string]string{"url": "#secret:webhook"}}},
		"rota.json": map[string]any{"zone": "UTC",
			"shifts": []map[string]any{{"starts": "00:00", "ends": "00:00", "onCall": []string{"on-call-1"}}},
			"routes": map[string]any{"warn": map[string]any{"to": []string{"desk"}},
				"page":   map[string]any{"toOnCall": true},
				"missed": map[string]any{"to": []string{"officer"}, "toOnCall": true}}},
		"catalogue.json": map[string]any{"v": 1, "version": 1, "issuedDate": 1800000000, "languages": []string{"en"},
			"reasons": []map[string]any{{"id": removalReason, "title": map[string]string{"en": removalTitle},
				"subjects": []string{"item"}, "clockID": "standard"}},
			"clocks": []map[string]any{{"id": "standard", "acknowledgeWithin": day, "resolveWithin": 15 * day}}},
		"mod-worker.json": map[string]any{"v": 1, "instance": "instance.json", "store": relay.Command(t),
			"relay": map[string]any{"url": relay.URL(), "maxMessage": maxMessage,
				"scan": append(relay.Command(t), "scan")},
			"drafts": relay.Drafts(), "bans": relay.BanList(), "search": search.control,
			"control": map[string]any{"socket": at("staff.sock"), "members": map[string]string{memberName: member}}},
		"modctl.json": map[string]any{"v": 1, "key": "member.key",
			"ssh": []string{worker, "-config", at("mod-worker.json"), "-control", "-staff", memberName}},
	}
	for name, value := range files {
		if err := writeFile(at(name), asJSON(t, value), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	for _, notice := range []string{"author-removed", "author-held", "author-approved", "reporter-acknowledged",
		"reporter-removed", "reporter-held", "reporter-approved"} {
		if err := writeFile(at("notices/en/"+notice+".tmpl"), []byte(notice+" {{.Ticket}}"), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	runBeside(t, &net.UnixAddr{Net: "unix", Name: at("staff.sock")}, worker, "-config", at("mod-worker.json"))
	return desk{program: built(t, "modctl"), config: at("modctl.json"),
		operator: nostrtest.NewSigner(operatorSeed).PublicKey()}
}

// modctl runs modctl with args as the moderator, and gives what it wrote, failing the test when it fails.
func (d desk) modctl(t *testing.T, args ...string) string {
	t.Helper()
	out, _ := runOnce(t, d.program, append([]string{"-config", d.config}, args...)...)
	return out
}

// runOnce runs program, one of the module's commands, with args to its end, and gives what it wrote to its standard
// output and its standard error, failing the test when it fails.
func runOnce(t *testing.T, program string, args ...string) (stdout, stderr string) {
	t.Helper()
	var out, errs bytes.Buffer
	run := exec.CommandContext(t.Context(), program, args...)
	run.Stdout, run.Stderr = &out, &errs
	if err := run.Run(); err != nil {
		t.Fatalf("%s %q: %v: %s", filepath.Base(program), args, err, errs.String())
	}
	return out.String(), errs.String()
}

// awaitTicket waits until the queue modctl lists holds a case, as the worker takes the drafts of its spool every ten
// seconds, and gives the ticket number of the first; it fails the test when none comes within answerWithin.
func (d desk) awaitTicket(t *testing.T) string {
	t.Helper()
	var queue string
	for began := time.Now(); time.Since(began) < answerWithin; time.Sleep(2 * retryAfter) {
		queue = d.modctl(t, "queue")
		if lines := strings.Split(strings.TrimSpace(queue), "\n"); len(lines) > 1 {
			return strings.Fields(lines[1])[0]
		}
	}
	t.Fatalf("no case came to the queue: %s", queue)
	return ""
}

// noticeTo is the one private notice the operator sent the key seed works out, as its holder reads it from relay. It
// fails the test for none, or more than one.
func (d desk) noticeTo(t *testing.T, relay *Relay, seed string) nostr.Event {
	t.Helper()
	reader := contracttest.NewMailbox(seed, nil, time.Now, wrap.Options{})
	wraps := relay.Read(t, nostr.Filter{Kinds: []nostr.Kind{1059},
		Tags: map[string][]string{"p": {reader.PublicKey()}}}).Events
	if len(wraps) != 1 {
		t.Fatalf("the relay holds %d wraps for the key, want its one notice", len(wraps))
	}
	opened, err := reader.Unwrap(t.Context(), wraps[0])
	if err != nil {
		t.Fatal(err)
	}
	if opened.Rumor.PubKey != d.operator {
		t.Fatal("the notice is from another key than the operator's")
	}
	return opened.Rumor
}

// hexLine is key as a key file holds it: in hex, on a line.
func hexLine(key []byte) []byte {
	return []byte(hex.EncodeToString(key) + "\n")
}

// digestOf is the SHA-256 of seed: 32 bytes a flow takes for a key.
func digestOf(seed string) []byte {
	sum := sha256.Sum256([]byte(seed))
	return slices.Clone(sum[:])
}
