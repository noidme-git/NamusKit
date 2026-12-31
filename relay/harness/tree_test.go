package harness

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

// The tree's checks. The tagged run checks the repository's tree too, beside strfry (checkTree): publish-guard's tree
// mode, over every file git tracks, and relay/layout's names test, without its list, which stays outside the tree.

// checkTree runs the tree's checks on the repository at root, each whatever the other gives, and gives an error that
// names each that fails, with the end of what it wrote.
func checkTree(ctx context.Context, run runner, root string) error {
	checks := []command{
		{name: "python3", args: []string{"-I", "-B", filepath.Join(root, "Tools", "publish-guard", "guard.py"), "tree",
			"--checkout", root}, merged: true},
		{name: "go", args: []string{"test", "-count=1", "-run", "^TestNames$", "./layout/"},
			dir: filepath.Join(root, "relay"), merged: true},
	}
	var failures []error
	for _, check := range checks {
		if _, err := run.output(ctx, check); err != nil {
			failures = append(failures, err)
		}
	}
	return errors.Join(failures...)
}

func TestCheckTreeRunsThePublishGuardAndTheNamesTestWhateverEachGives(t *testing.T) {
	guard := command{name: "python3", args: []string{"-I", "-B", "/checkout/Tools/publish-guard/guard.py", "tree",
		"--checkout", "/checkout"}, merged: true}
	names := command{name: "go", args: []string{"test", "-count=1", "-run", "^TestNames$", "./layout/"},
		dir: "/checkout/relay", merged: true}
	homeFolder := errors.New("python3 -I: exit status 1: guard.py: the repository tracks what it mustn't publish")
	aName := errors.New("go test: exit status 1: --- FAIL: TestNames")
	tests := []struct {
		name         string
		guard, names fakeAnswer
		want         []error
	}{
		{"both pass", fakeAnswer{}, fakeAnswer{}, nil},
		{"the guard fails", fakeAnswer{err: homeFolder}, fakeAnswer{}, []error{homeFolder}},
		{"the names test fails", fakeAnswer{}, fakeAnswer{err: aName}, []error{aName}},
		{"both fail", fakeAnswer{err: homeFolder}, fakeAnswer{err: aName}, []error{homeFolder, aName}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			runner := &fakeRunner{answers: map[string]fakeAnswer{"python3 -I": test.guard, "go test": test.names}}
			err := checkTree(context.Background(), runner, "/checkout")
			for _, want := range test.want {
				if !errors.Is(err, want) {
					t.Errorf("got %v, want it to give %v", err, want)
				}
			}
			if (err == nil) != (test.want == nil) {
				t.Errorf("got %v, want an error %v", err, test.want != nil)
			}
			if !reflect.DeepEqual(runner.ran, []command{guard, names}) {
				t.Errorf("ran %+v\nwant the guard, then the names test, each whatever the other gives", runner.ran)
			}
		})
	}
}

func TestExecRunnerRunsInTheFolderAndGivesTheEndOfAMergedFailure(t *testing.T) {
	folder := t.TempDir()
	if err := os.WriteFile(filepath.Join(folder, "marker"), []byte("here"), 0o644); err != nil {
		t.Fatal(err)
	}
	out, err := execRunner{}.output(context.Background(), command{name: "sh", args: []string{"-c", "cat marker"},
		dir: folder})
	if string(out) != "here" || err != nil {
		t.Errorf("in its folder: got %q, %v; want the marker it holds", out, err)
	}
	_, err = execRunner{}.output(context.Background(), command{name: "sh", args: []string{"-c",
		"echo it wrote this; echo and this >&2; exit 3"}, merged: true})
	for _, want := range []string{"sh -c", "exit status 3", "it wrote this", "and this"} {
		if err == nil || !strings.Contains(err.Error(), want) {
			t.Errorf("a merged failure: got %v, want it to give %q", err, want)
		}
	}
}
