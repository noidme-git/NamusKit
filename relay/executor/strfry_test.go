package executor_test

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// fakeStrfryFlag is the first argument of a fake strfry, before the folder it records into. The test binary plays
// strfry when it's run with it, so the tests run a real command, never through a shell, with no strfry installed.
const fakeStrfryFlag = "-fake-strfry="

func TestMain(m *testing.M) {
	if len(os.Args) > 1 && strings.HasPrefix(os.Args[1], fakeStrfryFlag) {
		os.Exit(fakeStrfry(strings.TrimPrefix(os.Args[1], fakeStrfryFlag)))
	}
	os.Exit(m.Run())
}

// strfryCall is one run of the fake strfry, as it records it.
type strfryCall struct {
	// Args are its arguments after the fake's flag.
	Args []string `json:"args"`
	// Env is its environment.
	Env []string `json:"env"`
	// Dir is the folder it ran in.
	Dir string `json:"dir"`
	// Stdin is what it read on its standard input.
	Stdin []byte `json:"stdin"`
}

// fakeStrfry plays strfry: it appends a record of its run to the file "calls" in folder, one JSON line, and exits
// with the status the file "status" holds, or 0 without one.
func fakeStrfry(folder string) int {
	stdin, err := io.ReadAll(os.Stdin)
	if err != nil {
		return 3
	}
	dir, err := os.Getwd()
	if err != nil {
		return 3
	}
	line, err := json.Marshal(strfryCall{Args: os.Args[2:], Env: os.Environ(), Dir: dir, Stdin: stdin})
	if err != nil {
		return 3
	}
	calls, err := os.OpenFile(filepath.Join(folder, "calls"), os.O_WRONLY|os.O_APPEND|os.O_CREATE, 0o600)
	if err != nil {
		return 3
	}
	defer calls.Close()
	if _, err := calls.Write(append(line, '\n')); err != nil {
		return 3
	}
	status, err := os.ReadFile(filepath.Join(folder, "status"))
	if err != nil {
		return 0
	}
	code, err := strconv.Atoi(strings.TrimSpace(string(status)))
	if err != nil {
		return 3
	}
	return code
}

// strfryConfig is the fixed argument the tests' strfry commands give before each command, as a relay's own would.
const strfryConfig = "--config=/etc/relay/strfry.conf"

// fakeStrfryCommand is a strfry command the test binary plays, recording into a folder of the test's, which it
// returns: the binary, the fake's flag, then strfryConfig.
func fakeStrfryCommand(t *testing.T) ([]string, string) {
	t.Helper()
	self, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	folder := t.TempDir()
	return []string{self, fakeStrfryFlag + folder, strfryConfig}, folder
}

// fakeStrfry makes a Strfry of a fake command with opts, and returns it and the folder the fake records into.
func newFakeStrfry(t *testing.T, opts executor.StrfryOptions) (*executor.Strfry, string) {
	t.Helper()
	command, folder := fakeStrfryCommand(t)
	strfry, err := executor.NewStrfry(command, opts)
	if err != nil {
		t.Fatalf("NewStrfry: %v", err)
	}
	return strfry, folder
}

// strfryCalls are the fake's runs that recorded into folder, in order.
func strfryCalls(t *testing.T, folder string) []strfryCall {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(folder, "calls"))
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	if err != nil {
		t.Fatal(err)
	}
	var calls []strfryCall
	for line := range strings.Lines(string(data)) {
		var call strfryCall
		if err := json.Unmarshal([]byte(line), &call); err != nil {
			t.Fatal(err)
		}
		calls = append(calls, call)
	}
	return calls
}

// argsOf are each call's arguments.
func argsOf(calls []strfryCall) [][]string {
	var args [][]string
	for _, call := range calls {
		args = append(args, call.Args)
	}
	return args
}

// shellText is a d tag's value made of what a shell would act on, which a command run with no shell takes as text.
const shellText = `bike; rm -rf / $(id) ` + "`id`" + ` "q" 'q' > out | x & *`

func TestStrfryDeleteRunsItsCommandWithTheFilterAsOneArgument(t *testing.T) {
	strfry, folder := newFakeStrfry(t, executor.StrfryOptions{})
	filter := nostr.Filter{Kinds: []nostr.Kind{30402}, Authors: []string{authorA},
		Tags: map[string][]string{"d": {shellText}}}
	if err := strfry.Delete(context.Background(), filter); err != nil {
		t.Fatalf("Delete: %v", err)
	}
	calls := strfryCalls(t, folder)
	if len(calls) != 1 {
		t.Fatalf("strfry ran %d times, want once", len(calls))
	}
	want := []string{strfryConfig, "delete", `--filter={"authors":["` + authorA + `"],"kinds":[30402],"#d":["bike; rm ` +
		`-rf / $(id) ` + "`id`" + ` \"q\" 'q' > out | x & *"]}`}
	if !slices.Equal(calls[0].Args, want) {
		t.Errorf("strfry ran with %q, want %q", calls[0].Args, want)
	}
	if len(calls[0].Env) != 0 || len(calls[0].Stdin) != 0 {
		t.Errorf("strfry ran with the environment %q and the input %q, want none", calls[0].Env, calls[0].Stdin)
	}
}

func TestStrfryImportGivesTheEventsBytesAsTheyAreOnItsInput(t *testing.T) {
	strfry, folder := newFakeStrfry(t, executor.StrfryOptions{})
	raw := []byte(`{"id":"` + eventX + `", "pubkey":"` + authorA + `","created_at":1764579600,"kind":30402,` +
		`"tags":[["d","bike-42"]],"content":"café \"used\" \/ <b>","sig":"` + strings.Repeat("0", 128) + `"}`)
	if err := strfry.Import(context.Background(), raw); err != nil {
		t.Fatalf("Import: %v", err)
	}
	calls := strfryCalls(t, folder)
	if len(calls) != 1 {
		t.Fatalf("strfry ran %d times, want once", len(calls))
	}
	if want := []string{strfryConfig, "import"}; !slices.Equal(calls[0].Args, want) {
		t.Errorf("strfry ran with %q, want %q", calls[0].Args, want)
	}
	if want := append(slices.Clone(raw), '\n'); !bytes.Equal(calls[0].Stdin, want) {
		t.Errorf("strfry read %q, want the event's bytes as they are and a newline, %q", calls[0].Stdin, want)
	}
}

func TestStrfryRefusesToImportWhatIsntOneLine(t *testing.T) {
	for name, raw := range map[string]string{
		"nothing":                 "",
		"an event over two lines": "{\"id\":\"" + eventX + "\",\n\"kind\":1}",
		"a carriage return":       "{\"id\":\"" + eventX + "\",\r\"kind\":1}",
	} {
		t.Run(name, func(t *testing.T) {
			strfry, folder := newFakeStrfry(t, executor.StrfryOptions{})
			err := strfry.Import(context.Background(), []byte(raw))
			if !errors.Is(err, executor.ErrNotOneLine) || !errors.Is(err, executor.ErrFinal) {
				t.Errorf("Import: %v, want ErrNotOneLine, which trying again can't mend", err)
			}
			if calls := strfryCalls(t, folder); len(calls) > 0 {
				t.Errorf("strfry ran %d times, want none", len(calls))
			}
		})
	}
}

func TestStrfryRefusesADeleteThatNamesNoEventAuthorOrTagValue(t *testing.T) {
	since, until, limit, search := int64(1764579600), int64(1764579600), int64(10), "bike"
	for name, filter := range map[string]nostr.Filter{
		"no conditions":                   {},
		"kinds alone":                     {Kinds: []nostr.Kind{1}},
		"an until alone":                  {Until: &until},
		"kinds and dates":                 {Kinds: []nostr.Kind{1}, Since: &since, Until: &until},
		"a limit alone":                   {Limit: &limit},
		"a search alone":                  {Search: &search},
		"a gift wraps' tag with no value": {Kinds: []nostr.Kind{1059}, Tags: map[string][]string{"p": {}}},
	} {
		t.Run(name, func(t *testing.T) {
			strfry, folder := newFakeStrfry(t, executor.StrfryOptions{})
			err := strfry.Delete(context.Background(), filter)
			if !errors.Is(err, executor.ErrUnbounded) || !errors.Is(err, executor.ErrFinal) {
				t.Errorf("Delete: %v, want ErrUnbounded, which trying again can't mend", err)
			}
			if calls := strfryCalls(t, folder); len(calls) > 0 {
				t.Errorf("strfry ran %d times, want none", len(calls))
			}
		})
	}
}

func TestStrfryRefusesForGoodADeleteWhoseFilterDoesntWrite(t *testing.T) {
	strfry, folder := newFakeStrfry(t, executor.StrfryOptions{})
	err := strfry.Delete(context.Background(), nostr.Filter{IDs: []string{"not an ID"}})
	var refusals strict.Errors
	if !errors.As(err, &refusals) || !errors.Is(err, executor.ErrFinal) {
		t.Errorf("Delete: %v, want the filter's refusals, which trying again can't mend", err)
	}
	if calls := strfryCalls(t, folder); len(calls) > 0 {
		t.Errorf("strfry ran %d times, want none", len(calls))
	}
}

func TestAStrfryCommandThatFailsIsErrStrfryAndRepeatsNothingItWasGiven(t *testing.T) {
	strfry, folder := newFakeStrfry(t, executor.StrfryOptions{})
	if err := os.WriteFile(filepath.Join(folder, "status"), []byte("1\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	raw := `{"id":"` + eventX + `","content":"private words"}`
	for name, run := range map[string]func() error{
		"delete": func() error {
			return strfry.Delete(context.Background(), nostr.Filter{IDs: []string{eventX}})
		},
		"import": func() error { return strfry.Import(context.Background(), []byte(raw)) },
	} {
		err := run()
		if !errors.Is(err, executor.ErrStrfry) {
			t.Errorf("%s: %v, want ErrStrfry", name, err)
			continue
		}
		if text := err.Error(); strings.Contains(text, eventX) || strings.Contains(text, "private words") {
			t.Errorf("%s: the error %q repeats what strfry was given", name, text)
		}
	}
}

func TestStrfryRunsWithTheEnvironmentAndFolderGiven(t *testing.T) {
	folder := t.TempDir()
	strfry, records := newFakeStrfry(t, executor.StrfryOptions{Env: []string{"LANG=C", "TZ=UTC"}, Dir: folder})
	if err := strfry.Delete(context.Background(), nostr.Filter{IDs: []string{eventX}}); err != nil {
		t.Fatalf("Delete: %v", err)
	}
	calls := strfryCalls(t, records)
	if len(calls) != 1 {
		t.Fatalf("strfry ran %d times, want once", len(calls))
	}
	if want := []string{"LANG=C", "TZ=UTC"}; !slices.Equal(calls[0].Env, want) {
		t.Errorf("strfry ran with the environment %q, want %q", calls[0].Env, want)
	}
	want, err := filepath.EvalSymlinks(folder)
	if err != nil {
		t.Fatal(err)
	}
	if got, err := filepath.EvalSymlinks(calls[0].Dir); err != nil || got != want {
		t.Errorf("strfry ran in %q, want %q", calls[0].Dir, want)
	}
}

func TestStrfryRunsNothingOnceItsContextHasEnded(t *testing.T) {
	strfry, folder := newFakeStrfry(t, executor.StrfryOptions{})
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if err := strfry.Delete(ctx, nostr.Filter{IDs: []string{eventX}}); !errors.Is(err, context.Canceled) {
		t.Errorf("Delete: %v, want the context's error", err)
	}
	if calls := strfryCalls(t, folder); len(calls) > 0 {
		t.Errorf("strfry ran %d times, want none", len(calls))
	}
}

func TestNewStrfryRefusesACommandThatIsntAnAbsoluteBinary(t *testing.T) {
	for name, command := range map[string][]string{
		"no command":           nil,
		"a name to look for":   {"strfry", strfryConfig},
		"a path in a folder":   {"bin/strfry"},
		"an empty binary":      {""},
		"a path that's ./ one": {"./strfry"},
	} {
		t.Run(name, func(t *testing.T) {
			if _, err := executor.NewStrfry(command, executor.StrfryOptions{}); !errors.Is(err, executor.ErrOptions) {
				t.Errorf("NewStrfry: %v, want ErrOptions", err)
			}
		})
	}
}

func TestADeleteEventsStepRunsStrfryDeleteForEachThingItNames(t *testing.T) {
	clock := testkit.NewManualClock(start)
	strfry, folder := newFakeStrfry(t, executor.StrfryOptions{})
	until := time.Unix(1764579600, 0).UTC()
	plan := plans.Plan{Ticket: ticketOf("vanish-1"), Why: "rights.vanish", Steps: []plans.Step{
		{Kind: plans.KindDeleteEvents, Events: []string{eventX, eventY},
			Addresses: []string{"30402:" + authorA + ":bike-42", "0:" + authorA + ":"}},
		{Kind: plans.KindDeleteEvents, Keys: []string{authorA}, WrapsTo: []string{authorA}, Until: until},
	}}
	e := open(t, t.TempDir(), clock, executor.Options{Targets: executor.Targets{Relay: strfry}})
	if err := e.Run(context.Background(), plan); err != nil {
		t.Fatalf("Run: %v", err)
	}
	want := [][]string{
		{strfryConfig, "delete", `--filter={"ids":["` + eventX + `","` + eventY + `"]}`},
		{strfryConfig, "delete", `--filter={"authors":["` + authorA + `"],"kinds":[30402],"#d":["bike-42"]}`},
		{strfryConfig, "delete", `--filter={"authors":["` + authorA + `"],"kinds":[0]}`},
		{strfryConfig, "delete", `--filter={"authors":["` + authorA + `"],"until":1764579600}`},
		{strfryConfig, "delete", `--filter={"kinds":[1059],"#p":["` + authorA + `"],"until":1764579600}`},
	}
	if got := argsOf(strfryCalls(t, folder)); !slices.EqualFunc(got, want, slices.Equal) {
		t.Errorf("strfry ran with\n%q, want\n%q", got, want)
	}
}
