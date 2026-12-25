package control_test

import (
	"errors"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

func TestRequestsAreReadStrictly(t *testing.T) {
	s := newService()
	path := filepath.Join(privateFolder(t), "search.sock")
	serve(t, path, s.mux())
	refused := func(words string) string {
		return `{"v":1,"ok":false,"error":"` + strings.ReplaceAll(words, `"`, `\"`) + `"}`
	}
	tests := []struct {
		name, line, want string
	}{
		{"an unknown key", `{"v":1,"op":"reconcile","force":true}`, refused("$.force: unknown key")},
		{"a key in another case", `{"v":1,"Op":"reconcile"}`, refused("$.Op: key in another case")},
		{"a key given twice", `{"v":1,"op":"reconcile","op":"health"}`, refused("$.op: key given twice")},
		{"no v", `{"op":"reconcile"}`, refused(`$: no "v"`)},
		{"another version", `{"v":2,"op":"reconcile"}`, refused(`$.v: not a version this socket takes: "v" is 1`)},
		{"not JSON", `reconcile`, refused("$: not JSON")},
		{"two values", `{"v":1,"op":"reconcile"} {"v":1,"op":"reconcile"}`, refused("$: data after the value")},
		{"a list given as a string", `{"v":1,"op":"evict","ids":"` + listingID + `"}`, refused("$.ids: wrong type")},
		{"an eviction of nothing", `{"v":1,"op":"evict"}`, refused("$: no value")},
		{"an eviction of an ID in capitals", `{"v":1,"op":"evict","ids":["E1` + strings.Repeat("0", 62) + `"]}`,
			refused("$.ids[0]: not lowercase hex of its length")},
		{"an eviction of a regular kind's address", `{"v":1,"op":"evict","addresses":["1:` + seller + `:"]}`,
			refused("$.addresses[0]: no event has that address")},
		{"a hash in an eviction", `{"v":1,"op":"evict","ids":["` + listingID + `"],"hash":"` + photo + `"}`,
			refused("$.hash: a value this op doesn't take")},
		{"IDs and keys with a deletion", `{"v":1,"op":"delete-blob","ids":["` + listingID + `"],"keys":["` + seller +
			`"],"hash":"` + photo + `"}`,
			refused("$.ids: a value this op doesn't take; $.keys: a value this op doesn't take")},
		{"hashes with a quarantine", `{"v":1,"op":"quarantine","hashes":["` + photo + `"],"hash":"` + photo + `"}`,
			refused("$.hashes: a value this op doesn't take")},
		{"keys with a reconcile", `{"v":1,"op":"reconcile","keys":["` + seller + `"]}`,
			refused("$.keys: a value this op doesn't take")},
		{"a hash with health", `{"v":1,"op":"health","hash":"` + photo + `"}`,
			refused("$.hash: a value this op doesn't take")},
		{"a deletion with no hash", `{"v":1,"op":"delete-blob"}`, refused("$.hash: not lowercase hex of its length")},
		{"a quarantine of a file name", `{"v":1,"op":"quarantine","hash":"photo.jpg"}`,
			refused("$.hash: not lowercase hex of its length")},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := exchange(t, path, test.line); got != test.want {
				t.Errorf("answered\n%s\nwant\n%s", got, test.want)
			}
		})
	}
	if got := s.calls.List(); len(got) != 0 {
		t.Errorf("a refused request reached a handler: %v", got)
	}
}

func TestALongRequestIsRefused(t *testing.T) {
	s := newService()
	path := filepath.Join(privateFolder(t), "search.sock")
	serve(t, path, s.mux())

	conn, err := net.Dial("unix", path)
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	if _, err := conn.Write(slices.Repeat([]byte{'x'}, control.MaxLineBytes+1)); err != nil {
		t.Fatal(err)
	}
	answer := make([]byte, 128)
	read, err := conn.Read(answer)
	if want := `{"v":1,"ok":false,"error":"longer than a control line may be"}` + "\n"; err != nil ||
		string(answer[:read]) != want {
		t.Errorf("answered %q, %v; want %q", answer[:read], err, want)
	}

	ids := slices.Repeat([]string{listingID}, control.MaxLineBytes/len(listingID))
	err = control.NewClient(path).Evict(t.Context(), contract.Eviction{IDs: ids})
	if !errors.Is(err, control.TooLong) {
		t.Errorf("an eviction too long for a line: %v, want %q", err, control.TooLong)
	}
	if got := s.calls.List(); len(got) != 0 {
		t.Errorf("a long request reached a handler: %v", got)
	}
}

func TestTheClientSendsNothingItsSeamRefuses(t *testing.T) {
	s := newService()
	path := filepath.Join(privateFolder(t), "blobs.sock")
	serve(t, path, s.mux())
	client := control.NewClient(path)
	ctx := t.Context()

	err := client.Evict(ctx, contract.Eviction{Keys: []string{"A7"}})
	if refusals, isErrors := errors.AsType[strict.Errors](err); !isErrors ||
		!slices.Equal(refusals, strict.Errors{{Path: "$.keys[0]", Problem: nostr.NotLowercaseHex}}) {
		t.Errorf("a bad key: %v", err)
	}
	if err := client.DeleteBlob(ctx, "photo.jpg"); !errors.Is(err, nostr.NotLowercaseHex) {
		t.Errorf("a bad hash to delete: %v, want %q", err, nostr.NotLowercaseHex)
	}
	if err := client.Quarantine(ctx, ""); !errors.Is(err, nostr.NotLowercaseHex) {
		t.Errorf("no hash to quarantine: %v, want %q", err, nostr.NotLowercaseHex)
	}
	if got := s.calls.List(); len(got) != 0 {
		t.Errorf("the client sent what its seam refuses: %v", got)
	}
}

func TestAServiceFailureReachesTheClient(t *testing.T) {
	const gone strict.Problem = "a blob this server never held"
	tests := []struct {
		name  string
		setUp func(s *service)
		call  func(client *control.Client) error
		want  error
	}{
		{"an error, as Failed, without its own words", func(s *service) {
			s.evicter.Answer = func(contract.Eviction) error { return errors.New("disk full under /srv/" + seller) }
		}, func(client *control.Client) error {
			return client.Evict(t.Context(), contract.Eviction{Keys: []string{seller}})
		}, control.Failed},
		{"a problem the service gives, as itself", func(s *service) {
			s.blobs.QuarantineAnswer = func(string) error { return fmt.Errorf("quarantining %s: %w", photo, gone) }
		}, func(client *control.Client) error {
			return client.Quarantine(t.Context(), photo)
		}, gone},
		{"a health reporter that can't tell", func(s *service) {
			s.health.Answer = func() (contract.Health, error) { return contract.Health{}, errors.New("no store") }
		}, func(client *control.Client) error {
			_, err := client.Health(t.Context())
			return err
		}, control.Failed},
		{"a health reporter whose state isn't a name", func(s *service) {
			s.health.Answer = func() (contract.Health, error) { return contract.Health{State: "Catching up"}, nil }
		}, func(client *control.Client) error {
			_, err := client.Health(t.Context())
			return err
		}, control.Failed},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			s := newService()
			test.setUp(s)
			path := filepath.Join(privateFolder(t), "search.sock")
			serve(t, path, s.mux())
			err := test.call(control.NewClient(path))
			if !errors.Is(err, test.want) {
				t.Fatalf("got %v, want %q", err, test.want)
			}
			if words := err.Error(); words != test.want.Error() {
				t.Errorf("the answer's words %q, want only %q", words, test.want)
			}
		})
	}
}

// answerOnce makes a socket at path that answers its first connection's line with answer, and a newline unless
// answer is longer than a line may be, then closes; a stand-in for a server that gives other answers than this
// package's. FuzzAnswer's seeds hold each answer of a line.
func answerOnce(t *testing.T, path, answer string) {
	t.Helper()
	listener, err := net.Listen("unix", path)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = listener.Close() })
	if err := os.Chmod(path, 0o600); err != nil {
		t.Fatal(err)
	}
	if len(answer) <= control.MaxLineBytes {
		testkit.CheckSeeds(t, "FuzzAnswer", []byte(answer+"\n"))
	}
	go func() {
		conn, err := listener.Accept()
		if err != nil {
			return
		}
		defer conn.Close()
		if _, err := conn.Read(make([]byte, 4096)); err != nil {
			return
		}
		if len(answer) <= control.MaxLineBytes {
			answer += "\n"
		}
		_, _ = conn.Write([]byte(answer))
	}()
}

func TestTheClientRefusesAnAnswerThatIsntOne(t *testing.T) {
	reconcile := func(client *control.Client) error { return client.Reconcile(t.Context()) }
	health := func(client *control.Client) error {
		_, err := client.Health(t.Context())
		return err
	}
	tests := []struct {
		name, answer string
		call         func(client *control.Client) error
	}{
		{"not JSON", "ok", reconcile},
		{"another version", `{"v":2,"ok":true}`, reconcile},
		{"no v", `{"ok":true}`, reconcile},
		{"an unknown key", `{"v":1,"ok":true,"took":"3s"}`, reconcile},
		{"a refusal with no words", `{"v":1,"ok":false}`, reconcile},
		{"done, with words", `{"v":1,"ok":true,"error":"busy"}`, reconcile},
		{"a refusal with health", `{"v":1,"ok":false,"error":"busy","health":{"ready":true}}`, health},
		{"health to a reconcile", `{"v":1,"ok":true,"health":{"ready":true}}`, reconcile},
		{"no health to health", `{"v":1,"ok":true}`, health},
		{"health whose state isn't a name", `{"v":1,"ok":true,"health":{"ready":true,"state":"Up!"}}`, health},
		{"a line too long", strings.Repeat("x", control.MaxLineBytes+1), reconcile},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			path := filepath.Join(privateFolder(t), "odd.sock")
			answerOnce(t, path, test.answer)
			if err := test.call(control.NewClient(path)); !errors.Is(err, control.NotAnAnswer) {
				t.Errorf("got %v, want %q", err, control.NotAnAnswer)
			}
		})
	}
}
