package journal

import (
	"io"
	"io/fs"
	"os"
)

// Files are where a journal keeps its file: the system's own (SystemFiles), or, in a test, a stand-in that fails at a
// chosen step, as a full disk or a crash would.
type Files interface {
	// OpenFile opens the file at path as os.OpenFile does, with its flags and its mode for a file it makes.
	OpenFile(path string, flag int, mode fs.FileMode) (File, error)
	// Rename moves the file at from over the one at to, in one step, as os.Rename does.
	Rename(from, to string) error
	// Remove removes the file at path, as os.Remove does.
	Remove(path string) error
	// SyncDir makes what the folder at dir lists, such as a file renamed into it, last a crash.
	SyncDir(dir string) error
}

// File is a file a journal reads or writes.
type File interface {
	io.Reader
	io.Writer
	// Sync makes what was written to the file last a crash.
	Sync() error
	// Truncate cuts the file to size bytes.
	Truncate(size int64) error
	// Close closes the file.
	Close() error
}

// SystemFiles are the system's own files.
func SystemFiles() Files {
	return systemFiles{}
}

// systemFiles are the system's own files, through package os.
type systemFiles struct{}

func (systemFiles) OpenFile(path string, flag int, mode fs.FileMode) (File, error) {
	return os.OpenFile(path, flag, mode)
}

func (systemFiles) Rename(from, to string) error { return os.Rename(from, to) }

func (systemFiles) Remove(path string) error { return os.Remove(path) }

func (systemFiles) SyncDir(dir string) error {
	d, err := os.Open(dir)
	if err != nil {
		return err
	}
	err = d.Sync()
	if closeErr := d.Close(); err == nil {
		err = closeErr
	}
	return err
}
