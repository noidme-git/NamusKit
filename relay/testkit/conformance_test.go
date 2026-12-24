package testkit_test

import (
	"errors"
	"os"
	"path/filepath"
	"reflect"
	"testing"

	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// sample is a conformance file's shape for these tests.
type sample struct {
	Implementation string   `json:"implementation"`
	Texts          []string `json:"texts"`
}

// skipped reports whether f skipped the test it ran in.
func skipped(t *testing.T, f func(t *testing.T)) bool {
	t.Helper()
	var didSkip bool
	t.Run("call", func(t *testing.T) {
		defer func() { didSkip = t.Skipped() }()
		f(t)
	})
	return didSkip
}

func TestConformanceFilesEncodeAsTheKitReadsThem(t *testing.T) {
	fixture := sample{Implementation: "relay-go", Texts: []string{"less than < ampersand &"}}
	encoded, err := testkit.EncodeConformance(fixture)
	if err != nil {
		t.Fatal(err)
	}
	want := "{\n  \"implementation\": \"relay-go\",\n  \"texts\": [\n    \"less than < ampersand &\"\n  ]\n}\n"
	if string(encoded) != want {
		t.Errorf("encoded %q, want %q", encoded, want)
	}
	read, err := testkit.DecodeConformance[sample](encoded)
	if err != nil || !reflect.DeepEqual(read, fixture) {
		t.Errorf("read back %+v: %v", read, err)
	}
	var refusals strict.Errors
	if _, err := testkit.DecodeConformance[sample]([]byte(`{"implementation":"x","texts":[],"extra":1}`)); !errors.As(
		err, &refusals) {
		t.Errorf("a key the file's type doesn't have: %v", err)
	}
}

func TestWriteConformanceWritesTheModulesFileWhenAsked(t *testing.T) {
	fixture := sample{Implementation: "relay-go", Texts: []string{"a"}}
	folder := t.TempDir()

	t.Setenv(testkit.ConformanceFolder, folder)
	t.Setenv(testkit.ConformanceWrite, "")
	if !skipped(t, func(t *testing.T) { testkit.WriteConformance(t, "samples.json", fixture) }) {
		t.Errorf("wrote without %s=1", testkit.ConformanceWrite)
	}
	t.Setenv(testkit.ConformanceFolder, "")
	t.Setenv(testkit.ConformanceWrite, "1")
	if !skipped(t, func(t *testing.T) { testkit.WriteConformance(t, "samples.json", fixture) }) {
		t.Errorf("wrote with no %s", testkit.ConformanceFolder)
	}

	t.Setenv(testkit.ConformanceFolder, folder)
	var read sample
	if skipped(t, func(t *testing.T) { read = testkit.WriteConformance(t, "samples.json", fixture) }) {
		t.Fatal("skipped with both set")
	}
	if !reflect.DeepEqual(read, fixture) {
		t.Errorf("read back %+v", read)
	}
	written, err := os.ReadFile(filepath.Join(folder, "relay-go", "samples.json"))
	if want, _ := testkit.EncodeConformance(fixture); err != nil || string(written) != string(want) {
		t.Errorf("relay-go/samples.json holds %q: %v", written, err)
	}
}

func TestReadKitConformanceReadsTheKitsFileWhenItsThere(t *testing.T) {
	folder := testkit.TempDir(t, map[string]string{
		"namuskit-nostr/samples.json": `{"implementation":"NamusKitNostr","texts":["b"]}`,
	})
	t.Setenv(testkit.ConformanceFolder, "")
	if !skipped(t, func(t *testing.T) { testkit.ReadKitConformance[sample](t, "samples.json") }) {
		t.Errorf("read with no %s", testkit.ConformanceFolder)
	}
	t.Setenv(testkit.ConformanceFolder, folder)
	if !skipped(t, func(t *testing.T) { testkit.ReadKitConformance[sample](t, "unwritten.json") }) {
		t.Error("didn't skip a file the kit hasn't written")
	}
	var read sample
	if skipped(t, func(t *testing.T) { read = testkit.ReadKitConformance[sample](t, "samples.json") }) {
		t.Fatal("skipped a file the kit wrote")
	}
	if want := (sample{Implementation: "NamusKitNostr", Texts: []string{"b"}}); !reflect.DeepEqual(read, want) {
		t.Errorf("read %+v, want %+v", read, want)
	}
}
