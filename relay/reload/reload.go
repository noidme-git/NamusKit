// Package reload keeps a value read from a file current while a program runs, as an operator changes the file: a
// profile, a ban list, a list of words. A program opens the file as it starts, and asks for the value each time it
// needs it:
//
//	profileHangups := make(chan os.Signal, 1)
//	signal.Notify(profileHangups, syscall.SIGHUP)
//	profile, err := reload.Open(path, readProfile, reload.Options{Now: clock.Now, Signals: profileHangups, Log: log})
//	rules := profile.Value()
//
// Value looks at the file at most once a second, on the clock Options gives, or as often as Options.Every says: it
// compares the file's size, its modification time and which file it is (a file renamed over it is another), and loads
// the file again when one has changed. A signal on Options.Signals, such as SIGHUP passed on by signal.Notify, makes
// the next Value load it whatever they say; each File takes the signals of a channel of its own. The look and the
// load happen inside the Value that finds them due, so nothing runs between calls: a file that changes while nobody
// asks is loaded at the next Value. Several goroutines may call Value at once; while one of them loads, the others get
// the value it's replacing, and none waits.
//
// A load that fails, because the file is gone, can't be read or its loader refuses it, keeps the last value that
// loaded, and says so on Options.Log, once for each state the file is in: a file that stays broken is reported again
// only when it changes or on a signal, and loaded again only then. Open itself fails when the first load does, since
// there's no good copy yet.
//
// A log line names the file by its name, without its folder, and gives the loader's error as its text. Neither ever
// holds what the file holds, so a loader's errors must not quote it either: this module's readers never do.
//
// Level: organism.
package reload

import (
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"sync"
	"sync/atomic"
	"time"
)

// Error is a refusal of the package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// ErrEvery is a time between looks below zero.
const ErrEvery Error = "reload: a time between looks below zero"

// Options say how often a File looks at its file, what else makes it look, and where it reports.
type Options struct {
	// Now is the clock looks are timed on; nil means the system's.
	Now func() time.Time
	// Every is the least time between two looks at the file; zero means a second.
	Every time.Duration
	// Signals make the next Value load the file again, whether it changed or not: give the channel signal.Notify
	// sends SIGHUP to. Nil means none. Each File needs a channel of its own, with signal.Notify called once for each:
	// a File takes every signal waiting on its channel, so Files that share one share its signals, and a File whose
	// signal another took neither tries a broken file again nor loads a change of the same size and time.
	Signals <-chan os.Signal
	// Log takes a line for each load that fails; nil means none. A load that works writes no line, so a program's log
	// holds what went wrong, and what it did is the program's to count.
	Log func(line string)
}

// File is a value loaded from a file and kept current, of type T. Make one with Open.
type File[T any] struct {
	path    string
	name    string
	load    func(data []byte) (T, error)
	now     func() time.Time
	every   time.Duration
	signals <-chan os.Signal
	log     func(line string)

	value atomic.Pointer[T] // the last value that loaded

	lock   sync.Mutex  // held by the one goroutine looking at the file
	due    time.Time   // when the next look is
	seen   fs.FileInfo // the file as last looked at, loaded or refused; nil when it couldn't be
	failed bool        // the last look failed, and was reported
}

// Open loads the file at path with load, and keeps the value it gives current, as o says. It returns load's error,
// or the error reading the file, when the first load fails, and ErrEvery for a time between looks below zero.
func Open[T any](path string, load func(data []byte) (T, error), o Options) (*File[T], error) {
	if o.Every < 0 {
		return nil, ErrEvery
	}
	if o.Every == 0 {
		o.Every = time.Second
	}
	if o.Now == nil {
		o.Now = time.Now
	}
	f := &File[T]{path: path, name: filepath.Base(path), load: load, now: o.Now, every: o.Every,
		signals: o.Signals, log: o.Log}
	info, value, err := f.read()
	if err != nil {
		return nil, err
	}
	f.value.Store(&value)
	f.seen, f.due = info, f.now().Add(f.every)
	return f, nil
}

// Value is the value the file last loaded. When a look at the file is due, or a signal came, it looks first, and
// loads the file again if it changed.
func (f *File[T]) Value() T {
	if f.lock.TryLock() {
		f.look()
		f.lock.Unlock()
	}
	return *f.value.Load()
}

// look loads the file again when it's due and has changed, or a signal came. The caller holds the lock.
func (f *File[T]) look() {
	signalled := f.signalled()
	now := f.now()
	if !signalled && now.Before(f.due) {
		return
	}
	f.due = now.Add(f.every)
	info, err := os.Stat(f.path)
	if err != nil {
		f.fail(nil, err, signalled)
		return
	}
	if !signalled && f.seen != nil && isSame(f.seen, info) {
		return
	}
	read, value, err := f.read()
	if read != nil {
		info = read
	}
	if err != nil {
		f.fail(info, err, signalled)
		return
	}
	f.value.Store(&value)
	f.seen, f.failed = info, false
}

// signalled reports whether a signal came since the last look, and takes every one that did.
func (f *File[T]) signalled() bool {
	came := false
	for {
		select {
		case <-f.signals:
			came = true
		default:
			return came
		}
	}
}

// read reads the file and loads it: the file as it was when read, and the value. The file as it was is nil when the
// file couldn't be opened.
func (f *File[T]) read() (fs.FileInfo, T, error) {
	var none T
	file, err := os.Open(f.path)
	if err != nil {
		return nil, none, err
	}
	defer file.Close()
	info, err := file.Stat()
	if err != nil {
		return nil, none, err
	}
	data, err := io.ReadAll(file)
	if err != nil {
		return info, none, err
	}
	value, err := f.load(data)
	return info, value, err
}

// fail keeps the last value after a look that found the file as info (nil when it couldn't be looked at) and failed
// with err, and reports it, unless the last look failed on the file as it is now and no signal came.
func (f *File[T]) fail(info fs.FileInfo, err error, signalled bool) {
	again := f.failed && isSameState(f.seen, info)
	f.seen, f.failed = info, true
	if signalled || !again {
		f.logf("reload %s: kept the last good copy: %v", f.name, describe(err))
	}
}

// describe is err as a log line gives it: for an error opening or reading the file, what was done and what went
// wrong, without the file's path, which the line names already.
func describe(err error) error {
	if failed, isPath := errors.AsType[*fs.PathError](err); isPath {
		return fmt.Errorf("%s: %w", failed.Op, failed.Err)
	}
	return err
}

// logf writes a line to the log, when there is one.
func (f *File[T]) logf(format string, values ...any) {
	if f.log != nil {
		f.log(fmt.Sprintf(format, values...))
	}
}

// isSameState reports whether a and b, either nil for a file that couldn't be looked at, show the file in one state.
func isSameState(a, b fs.FileInfo) bool {
	if a == nil || b == nil {
		return a == nil && b == nil
	}
	return isSame(a, b)
}

// isSame reports whether a and b are one file, of one size, modified at one time.
func isSame(a, b fs.FileInfo) bool {
	return a.Size() == b.Size() && a.ModTime().Equal(b.ModTime()) && os.SameFile(a, b)
}
