package spool

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract"
)

// These tests stop a writer inside Put, where a process could die: they give a spool a temporary file that writes
// part of a draft and then stops, or fails at one step. Everything else they check from outside, through another
// spool on the same folder, as another process sees it.

// draft is the draft the writers write, made up for the tests.
var draft = contract.TicketDraft{
	Subject:  contract.Ref{Type: contract.RefEvent, Value: "e1" + strings.Repeat("0", 62)},
	ReasonID: "content.phone",
	Class:    "contact-info",
	Source:   "policy",
	At:       time.Date(2026, 12, 24, 10, 30, 0, 0, time.UTC),
}

// stoppingFile is a temporary file that writes up to half of what it's given, then stops: it signals written, waits
// for release, and fails.
type stoppingFile struct {
	*os.File
	written chan<- struct{}
	release <-chan struct{}
}

var errKilled = errors.New("the writer was killed")

func (f stoppingFile) Write(data []byte) (int, error) {
	half, err := f.File.Write(data[:len(data)/2])
	if err != nil {
		return half, err
	}
	close(f.written)
	<-f.release
	return half, errKilled
}

func TestAWriterKilledMidFileLeavesNoDraft(t *testing.T) {
	dir := t.TempDir()
	writer, err := Open(dir)
	if err != nil {
		t.Fatal(err)
	}
	defer writer.Close()
	written, release := make(chan struct{}), make(chan struct{})
	create := writer.create
	writer.create = func(name string) (tempFile, error) {
		file, err := create(name)
		if err != nil {
			return nil, err
		}
		return stoppingFile{File: file.(*os.File), written: written, release: release}, nil
	}
	finished := make(chan error, 1)
	go func() {
		_, err := writer.Put(draft)
		finished <- err
	}()
	<-written

	// The writer has stopped mid-file: half the draft is on disk, under a temporary name.
	files, err := os.ReadDir(dir)
	if err != nil || len(files) != 1 || !strings.HasPrefix(files[0].Name(), ".") {
		t.Fatalf("the folder holds %v: %v", files, err)
	}
	if half, err := os.ReadFile(filepath.Join(dir, files[0].Name())); err != nil || len(half) == 0 {
		t.Fatalf("the temporary file holds %d bytes: %v", len(half), err)
	}

	// Another process lists no draft, then spools the same draft whole.
	reader, err := Open(dir)
	if err != nil {
		t.Fatal(err)
	}
	defer reader.Close()
	if entries, err := reader.List(); err != nil || len(entries) != 0 {
		t.Errorf("listed %+v, %v while a writer was mid-file", entries, err)
	}
	name, err := reader.Put(draft)
	if err != nil {
		t.Fatal(err)
	}
	entries, err := reader.List()
	if err != nil || len(entries) != 1 || entries[0].Name != name || entries[0].Err != nil {
		t.Fatalf("listed %+v, %v", entries, err)
	}

	// The stopped writer fails, and takes away only its own temporary file.
	close(release)
	if err := <-finished; !errors.Is(err, errKilled) {
		t.Errorf("the stopped writer's put: %v", err)
	}
	if files, err := os.ReadDir(dir); err != nil || len(files) != 1 || files[0].Name() != name+".json" {
		t.Errorf("the folder holds %v: %v", files, err)
	}
}

// failingFile is a temporary file that fails at one step: "write", "sync" or "close".
type failingFile struct {
	*os.File
	step string
}

var errFailed = errors.New("failed")

func (f failingFile) Write(data []byte) (int, error) {
	if f.step == "write" {
		return 0, errFailed
	}
	return f.File.Write(data)
}

func (f failingFile) Sync() error {
	if f.step == "sync" {
		return errFailed
	}
	return f.File.Sync()
}

func (f failingFile) Close() error {
	err := f.File.Close()
	if f.step == "close" {
		return errFailed
	}
	return err
}

func TestAWriterThatFailsLeavesNothing(t *testing.T) {
	for _, step := range []string{"write", "sync", "close"} {
		t.Run(step, func(t *testing.T) {
			dir := t.TempDir()
			s, err := Open(dir)
			if err != nil {
				t.Fatal(err)
			}
			defer s.Close()
			create := s.create
			s.create = func(name string) (tempFile, error) {
				file, err := create(name)
				if err != nil {
					return nil, err
				}
				return failingFile{File: file.(*os.File), step: step}, nil
			}
			if _, err := s.Put(draft); !errors.Is(err, errFailed) {
				t.Errorf("put: %v", err)
			}
			if files, err := os.ReadDir(dir); err != nil || len(files) != 0 {
				t.Errorf("the folder holds %v: %v", files, err)
			}
		})
	}
}
