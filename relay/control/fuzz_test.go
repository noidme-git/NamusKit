package control

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net"
	"regexp"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// recorder is a Mux's every seam, which records each call it takes, by op, and does it.
type recorder struct {
	calls []string
	hash  string
}

// Evict records an eviction, refused as contract.Evicter says.
func (r *recorder) Evict(_ context.Context, e contract.Eviction) error {
	r.calls = append(r.calls, opEvict)
	return e.Validate()
}

// DeleteBlob records a deletion, and its hash.
func (r *recorder) DeleteBlob(_ context.Context, hash string) error {
	r.calls, r.hash = append(r.calls, opDeleteBlob), hash
	return nil
}

// Quarantine records a quarantine, and its hash.
func (r *recorder) Quarantine(_ context.Context, hash string) error {
	r.calls, r.hash = append(r.calls, opQuarantine), hash
	return nil
}

// Reconcile records a reconcile.
func (r *recorder) Reconcile(context.Context) error {
	r.calls = append(r.calls, opReconcile)
	return nil
}

// Health records a question, and answers it.
func (r *recorder) Health(context.Context) (contract.Health, error) {
	r.calls = append(r.calls, opHealth)
	return contract.Health{Ready: true, State: "live"}, nil
}

// FuzzRespond answers any line as a server with every seam answers it, and holds respond to what the protocol
// promises: an answer of this version that's done, with no words, or refuses, with some, written as one line; a seam
// for a request at most, of the op the line names as encoding/json reads it, only once the request is read whole and
// passes its checks, so a deletion or a quarantine gets a blob's hash; and a refusal for one it doesn't route. Its
// seeds hold a request of each op, and every line a unit table sends.
func FuzzRespond(f *testing.F) {
	hash := strings.Repeat("9f", 32)
	testkit.CheckSeeds(f, f.Name(), []byte(`{"v":1,"op":"evict","ids":["`+hash+`"],"keys":["`+hash+`"]}`),
		[]byte(`{"v":1,"op":"delete-blob","hash":"`+hash+`"}`), []byte(`{"v":1,"op":"quarantine","hash":"`+hash+`"}`),
		[]byte(`{"v":1,"op":"reconcile"}`), []byte(`{"v":1,"op":"health"}`))
	hex64 := regexp.MustCompile(`^[0-9a-f]{64}$`)
	f.Fuzz(func(t *testing.T, line []byte) {
		seams := &recorder{}
		answer := Mux{Evicter: seams, BlobRemover: seams, Reconciler: seams, HealthReporter: seams}.respond(
			t.Context(), line)
		if answer.V != Version || answer.OK == (answer.Error != "") {
			t.Errorf("answered %+v", answer)
		}
		if written, err := json.Marshal(answer); err != nil || slices.Contains(written, '\n') {
			t.Errorf("answered %+v, written as %q, %v", answer, written, err)
		}
		var read struct {
			V  int    `json:"v"`
			Op string `json:"op"`
		}
		switch {
		case len(seams.calls) > 1:
			t.Errorf("one line called %q", seams.calls)
		case len(seams.calls) == 1 && (json.Unmarshal(line, &read) != nil || read.V != Version ||
			read.Op != seams.calls[0]):
			t.Errorf("the line %q called %q", line, seams.calls[0])
		case len(seams.calls) == 1 && (read.Op == opDeleteBlob || read.Op == opQuarantine) &&
			!hex64.MatchString(seams.hash):
			t.Errorf("the line %q asked %s of %q", line, read.Op, seams.hash)
		case len(seams.calls) == 0 && answer.OK:
			t.Errorf("the line %q was done by no seam", line)
		}
	})
}

// FuzzAnswer reads any bytes as the answer to a request, as a client does, and holds exchange and check to what a
// Client promises: NotAnAnswer for a line too long or that isn't an answer's JSON, io.ErrUnexpectedEOF for one that
// ends before its newline; and, for each op, done for an answer of this version that's done with no words, with
// health that's valid only for health, the answer's words, as a strict.Problem, for one that refuses with some, and
// NotAnAnswer for anything else. Its seeds hold every answer a unit table gives.
func FuzzAnswer(f *testing.F) {
	testkit.CheckSeeds(f, f.Name(), []byte(`{"v":1,"ok":true,"health":{"ready":true,"state":"live"}}`+"\n"))
	f.Fuzz(func(t *testing.T, sent []byte) {
		answer, err := answerTo(t, sent)
		if err != nil {
			if !errors.Is(err, NotAnAnswer) && !errors.Is(err, io.ErrUnexpectedEOF) {
				t.Errorf("read the answer as %v", err)
			}
			return
		}
		for _, op := range []string{opEvict, opDeleteBlob, opQuarantine, opReconcile, opHealth} {
			err := answer.check(op)
			problem, isProblem := errors.AsType[strict.Problem](err)
			isDone := answer.V == Version && answer.OK && answer.Error == "" &&
				(op == opHealth) == (answer.Health != nil) && (answer.Health == nil || answer.Health.Validate() == nil)
			isRefusal := answer.V == Version && !answer.OK && answer.Error != "" && answer.Health == nil
			switch {
			case isDone && err != nil, !isDone && err == nil:
				t.Errorf("checked %+v for %s as %v", answer, op, err)
			case isRefusal && (!isProblem || string(problem) != answer.Error):
				t.Errorf("checked the refusal %+v for %s as %v", answer, op, err)
			case !isDone && !isRefusal && !errors.Is(err, NotAnAnswer):
				t.Errorf("checked %+v for %s as %v, not %q", answer, op, err, NotAnAnswer)
			}
		}
	})
}

// answerTo sends a request on one end of a pipe, whose other end reads it and answers with sent, and returns what
// exchange reads.
func answerTo(t *testing.T, sent []byte) (response, error) {
	t.Helper()
	client, server := net.Pipe()
	answered := make(chan struct{})
	go func() {
		defer close(answered)
		defer server.Close()
		if _, err := readLine(server); err != nil {
			return
		}
		_, _ = server.Write(sent)
	}()
	answer, err := exchange(client, []byte(`{"v":1,"op":"health"}`+"\n"))
	_ = client.Close()
	<-answered
	return answer, err
}
