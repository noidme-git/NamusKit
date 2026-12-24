package contracttest_test

import (
	"context"
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
)

// Each fake satisfies its seam.
var (
	_ contract.Classifier   = (*contracttest.Classifier)(nil)
	_ contract.CachePurger  = (*contracttest.CachePurger)(nil)
	_ contract.PushProvider = (*contracttest.PushProvider)(nil)
	_ contract.Step         = (*contracttest.Step)(nil)
)

// The blobs and pushes the tests pass, made up for them.
var (
	photo = contract.BlobRef{Hash: "a1" + zeros(62), Type: "image/jpeg", Size: 2048}
	other = contract.BlobRef{Hash: "b2" + zeros(62), Type: "image/png", Size: 4096}
	push  = contract.Notification{Device: "device-token", Topic: "app.example", Type: "alert", Priority: 10,
		Payload: []byte(`{"aps":{}}`)}
)

func zeros(count int) string {
	return string(slices.Repeat([]byte{'0'}, count))
}

func TestFakesRecordCallsInOrderAcrossSeams(t *testing.T) {
	var calls contracttest.Calls
	classifier := &contracttest.Classifier{Calls: &calls}
	purger := &contracttest.CachePurger{Calls: &calls}
	provider := &contracttest.PushProvider{Calls: &calls}
	seal := &contracttest.Step{StepName: "seal-evidence", Calls: &calls}
	remove := &contracttest.Step{StepName: "delete-event", Calls: &calls}
	ctx := t.Context()

	if err := seal.Run(ctx); err != nil {
		t.Fatal(err)
	}
	if _, err := classifier.Check(ctx, photo); err != nil {
		t.Fatal(err)
	}
	if err := remove.Run(ctx); err != nil {
		t.Fatal(err)
	}
	if err := purger.Purge(ctx, []string{"https://blobs.example/" + photo.Hash}); err != nil {
		t.Fatal(err)
	}
	if _, err := provider.Send(ctx, push); err != nil {
		t.Fatal(err)
	}
	if _, err := classifier.Check(ctx, other); err != nil {
		t.Fatal(err)
	}
	if err := remove.Run(ctx); err != nil {
		t.Fatal(err)
	}

	want := []contracttest.Call{
		{Fake: "seal-evidence", Method: "Run"},
		{Fake: "classifier", Method: "Check"},
		{Fake: "delete-event", Method: "Run"},
		{Fake: "purger", Method: "Purge"},
		{Fake: "provider", Method: "Send"},
		{Fake: "classifier", Method: "Check"},
		{Fake: "delete-event", Method: "Run"},
	}
	if got := calls.List(); !slices.Equal(got, want) {
		t.Errorf("calls %v\nwant %v", got, want)
	}
	if got := classifier.Checked(); !slices.Equal(got, []contract.BlobRef{photo, other}) {
		t.Errorf("checked %v", got)
	}
	if got := purger.Purged(); len(got) != 1 || !slices.Equal(got[0], []string{"https://blobs.example/" + photo.Hash}) {
		t.Errorf("purged %v", got)
	}
	if got := provider.Sent(); len(got) != 1 || got[0].Device != push.Device || string(got[0].Payload) != `{"aps":{}}` {
		t.Errorf("sent %v", got)
	}
	if seal.Runs() != 1 || remove.Runs() != 2 {
		t.Errorf("runs: seal %d, remove %d; want 1 and 2", seal.Runs(), remove.Runs())
	}
}

func TestFakesGiveTheirScriptedAnswers(t *testing.T) {
	unreachable := errors.New("unreachable")
	tries := 0
	classifier := &contracttest.Classifier{Answer: func(blob contract.BlobRef) (contract.SafetyVerdict, error) {
		tries++
		if tries == 1 {
			return contract.SafetyVerdict{}, unreachable
		}
		return contract.SafetyVerdict{State: contract.SafetyFlagged, Label: "nudity"}, nil
	}}
	ctx := t.Context()
	if _, err := classifier.Check(ctx, photo); !errors.Is(err, unreachable) {
		t.Errorf("first check: %v, want the scripted error", err)
	}
	verdict, err := classifier.Check(ctx, photo)
	if err != nil || verdict != (contract.SafetyVerdict{State: contract.SafetyFlagged, Label: "nudity"}) {
		t.Errorf("second check: %v, %v", verdict, err)
	}

	tests := []struct {
		name   string
		answer func(ctx context.Context) (any, error)
		want   any
	}{
		{"a classifier with no script finds a blob clean", func(ctx context.Context) (any, error) {
			return (&contracttest.Classifier{}).Check(ctx, photo)
		}, contract.SafetyVerdict{State: contract.SafetyClean}},
		{"a provider with no script accepts", func(ctx context.Context) (any, error) {
			return (&contracttest.PushProvider{}).Send(ctx, push)
		}, contract.PushResult{Outcome: contract.PushAccepted}},
		{"a provider says a device is gone", func(ctx context.Context) (any, error) {
			provider := &contracttest.PushProvider{Answer: func(contract.Notification) (contract.PushResult, error) {
				return contract.PushResult{Outcome: contract.PushDeviceGone, Reason: "Unregistered"}, nil
			}}
			return provider.Send(ctx, push)
		}, contract.PushResult{Outcome: contract.PushDeviceGone, Reason: "Unregistered"}},
		{"a provider asks for a wait", func(ctx context.Context) (any, error) {
			provider := &contracttest.PushProvider{Answer: func(contract.Notification) (contract.PushResult, error) {
				return contract.PushResult{Outcome: contract.PushRetryLater, RetryAfter: time.Minute}, nil
			}}
			return provider.Send(ctx, push)
		}, contract.PushResult{Outcome: contract.PushRetryLater, RetryAfter: time.Minute}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := test.answer(t.Context())
			if err != nil || got != test.want {
				t.Errorf("got %v, %v; want %v", got, err, test.want)
			}
		})
	}
}

func TestFakesFailOnDemand(t *testing.T) {
	failed := errors.New("failed")
	purger := &contracttest.CachePurger{Answer: func([]string) error { return failed }}
	if err := purger.Purge(t.Context(), []string{"https://blobs.example/x"}); !errors.Is(err, failed) {
		t.Errorf("purge: %v", err)
	}
	// A step that fails on its first run and passes on the next, as a plan that resumes after a crash.
	step := &contracttest.Step{StepName: "delete-blob", Answer: func(run int) error {
		if run == 1 {
			return failed
		}
		return nil
	}}
	if err := step.Run(t.Context()); !errors.Is(err, failed) {
		t.Errorf("first run: %v", err)
	}
	if err := step.Run(t.Context()); err != nil {
		t.Errorf("second run: %v", err)
	}
	if step.Name() != "delete-blob" || step.Runs() != 2 {
		t.Errorf("step %q ran %d times", step.Name(), step.Runs())
	}
}

func TestFakesRecordACallOnAnEndedContextAndRefuseIt(t *testing.T) {
	var calls contracttest.Calls
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	classifier := &contracttest.Classifier{Calls: &calls}
	purger := &contracttest.CachePurger{Calls: &calls}
	provider := &contracttest.PushProvider{Calls: &calls}
	step := &contracttest.Step{StepName: "evict", Calls: &calls}
	if _, err := classifier.Check(ctx, photo); !errors.Is(err, context.Canceled) {
		t.Errorf("check: %v", err)
	}
	if err := purger.Purge(ctx, nil); !errors.Is(err, context.Canceled) {
		t.Errorf("purge: %v", err)
	}
	if _, err := provider.Send(ctx, push); !errors.Is(err, context.Canceled) {
		t.Errorf("send: %v", err)
	}
	if err := step.Run(ctx); !errors.Is(err, context.Canceled) {
		t.Errorf("run: %v", err)
	}
	if got := len(calls.List()); got != 4 {
		t.Errorf("recorded %d calls, want 4", got)
	}
}

func TestCallsAreSafeAcrossGoroutines(t *testing.T) {
	var calls contracttest.Calls
	step := &contracttest.Step{StepName: "reconcile", Calls: &calls}
	done := make(chan struct{})
	for range 8 {
		go func() {
			defer func() { done <- struct{}{} }()
			for range 100 {
				_ = step.Run(t.Context())
			}
		}()
	}
	for range 8 {
		<-done
	}
	if step.Runs() != 800 || len(calls.List()) != 800 {
		t.Errorf("runs %d, calls %d; want 800", step.Runs(), len(calls.List()))
	}
}
