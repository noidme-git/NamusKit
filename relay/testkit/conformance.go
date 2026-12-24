package testkit

import (
	"bytes"
	"encoding/json"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"testing"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// The environment variables the conformance tests go by. With ConformanceFolder naming a folder, they read the Swift
// kits' files from its namuskit-nostr folder; with ConformanceWrite set to 1 as well, they write this module's into
// its relay-go folder, for the kits to read.
const (
	ConformanceWrite  = "RELAY_CONFORMANCE_WRITE"
	ConformanceFolder = "NOSTR_CONFORMANCE_DIR"
)

// The folders in ConformanceFolder that each side writes its files in.
const (
	moduleConformance = "relay-go"
	kitConformance    = "namuskit-nostr"
)

// EncodeConformance is fixture as a conformance file holds it: JSON indented by two spaces, with no HTML escapes,
// and a newline at its end.
func EncodeConformance(fixture any) ([]byte, error) {
	var written bytes.Buffer
	encoder := json.NewEncoder(&written)
	encoder.SetEscapeHTML(false)
	encoder.SetIndent("", "  ")
	if err := encoder.Encode(fixture); err != nil {
		return nil, err
	}
	return written.Bytes(), nil
}

// DecodeConformance reads a conformance file as a T, strictly: a key T has no field for, or one given twice, is a
// strict.Errors.
func DecodeConformance[T any](data []byte) (T, error) {
	var read T
	err := strict.Decode(data, &read)
	return read, err
}

// WriteConformance writes fixture as relay-go/name in the folder ConformanceFolder names, when ConformanceWrite is
// 1, and returns the file as it reads back, so the test checks what it wrote. Otherwise it skips the test.
func WriteConformance[T any](t *testing.T, name string, fixture T) T {
	t.Helper()
	folder := os.Getenv(ConformanceFolder)
	if os.Getenv(ConformanceWrite) != "1" || folder == "" {
		t.Skipf("set %s=1 and %s to write %s/%s", ConformanceWrite, ConformanceFolder, moduleConformance, name)
	}
	encoded, err := EncodeConformance(fixture)
	if err != nil {
		t.Fatal(err)
	}
	file := filepath.Join(folder, moduleConformance, name)
	if err := os.MkdirAll(filepath.Dir(file), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(file, encoded, 0o644); err != nil {
		t.Fatal(err)
	}
	return readConformance[T](t, file)
}

// ReadKitConformance reads namuskit-nostr/name, the Swift kits' file, from the folder ConformanceFolder names. It
// skips the test when no folder is named, or the kits haven't written the file.
func ReadKitConformance[T any](t *testing.T, name string) T {
	t.Helper()
	folder := os.Getenv(ConformanceFolder)
	if folder == "" {
		t.Skipf("set %s to read %s/%s", ConformanceFolder, kitConformance, name)
	}
	file := filepath.Join(folder, kitConformance, name)
	if _, err := os.Stat(file); errors.Is(err, fs.ErrNotExist) {
		t.Skipf("the kits haven't written %s/%s", kitConformance, name)
	}
	return readConformance[T](t, file)
}

// readConformance reads file as DecodeConformance reads it, and fails the test when it can't.
func readConformance[T any](t *testing.T, file string) T {
	t.Helper()
	data, err := os.ReadFile(file)
	if err != nil {
		t.Fatal(err)
	}
	read, err := DecodeConformance[T](data)
	if err != nil {
		t.Fatalf("%s: %v", filepath.Base(file), err)
	}
	return read
}
