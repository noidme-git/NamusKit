// Package reload keeps a value read from files current while a program runs, as an operator changes them: a profile
// and the lists it names, a ban list, a list of words. A program opens the file as it starts, and asks for the value
// each time it needs it:
//
//	profileHangups := make(chan os.Signal, 1)
//	signal.Notify(profileHangups, syscall.SIGHUP)
//	profile, err := reload.Open(path, readProfile, reload.Options{Now: clock.Now, Signals: profileHangups, Log: log})
//	rules := profile.Value()
//
// A value made from several files, such as a profile and the list files it names, opens with OpenFiles: its load
// reads each file through the Files it's given, by its path or in a folder as a file system, and the File watches
// every file the last load read, as Open's watches its one:
//
//	rules, err := reload.OpenFiles("profile.json", func(files *reload.Files) (*Rules, error) {
//		return buildRules(files.Folder(folder), "profile.json")
//	}, reload.Options{Now: clock.Now, Signals: rulesHangups, Log: log})
//
// Value looks at the files at most once a second, on the clock Options gives, or as often as Options.Every says: it
// compares each file's size, its modification time and which file it is (a file renamed over it is another), and
// loads the value again when one has changed, or when a file the last load couldn't open is there now, or one it
// opened is gone. A signal on Options.Signals, such as SIGHUP passed on by signal.Notify, makes the next Value load it
// whatever they say; each File takes the signals of a channel of its own. The look and the load happen inside the
// Value that finds them due, so nothing runs between calls: a file that changes while nobody asks is loaded at the
// next Value. Several goroutines may call Value at once; while one of them loads, the others get the value it's
// replacing, and none waits.
//
// A load that fails, because a file is gone, can't be read or its loader refuses it, keeps the last value that
// loaded, and says so on Options.Log, once for each state the files are in: files that stay broken are reported again
// only when one changes or on a signal, and loaded again only then. Open and OpenFiles themselves fail when the first
// load does, since there's no good copy yet.
//
// A log line names the value by its name, a file's without its folder, and gives the loader's error as its text.
// Neither ever holds what a file holds, so a loader's errors must not quote it either: this module's readers never
// do.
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

// Options say how often a File looks at its files, what else makes it look, and where it reports.
type Options struct {
	// Now is the clock looks are timed on; nil means the system's.
	Now func() time.Time
	// Every is the least time between two looks at the files; zero means a second.
	Every time.Duration
	// Signals make the next Value load the value again, whether its files changed or not: give the channel
	// signal.Notify sends SIGHUP to. Nil means none. Each File needs a channel of its own, with signal.Notify called
	// once for each: a File takes every signal waiting on its channel, so Files that share one share its signals, and a
	// File whose signal another took neither tries broken files again nor loads a change of the same size and time.
	Signals <-chan os.Signal
	// Log takes a line for each load that fails; nil means none. A load that works writes no line, so a program's log
	// holds what went wrong, and what it did is the program's to count.
	Log func(line string)
}

// File is a value loaded from files and kept current, of type T. Make one with Open, or OpenFiles.
type File[T any] struct {
	name    string
	load    func(files *Files) (T, error)
	now     func() time.Time
	every   time.Duration
	signals <-chan os.Signal
	log     func(line string)

	value atomic.Pointer[T] // the last value that loaded

	lock sync.Mutex // held by the one goroutine looking at the files
	due  time.Time  // when the next look is
	seen []watched  // the files the last load read, loaded or refused, each as it was then
}

// Open loads the file at path with load, and keeps the value it gives current, as o says. It returns load's error,
// or the error reading the file, when the first load fails, and ErrEvery for a time between looks below zero.
func Open[T any](path string, load func(data []byte) (T, error), o Options) (*File[T], error) {
	return OpenFiles(filepath.Base(path), func(files *Files) (T, error) {
		data, err := files.ReadFile(path)
		if err != nil {
			var none T
			return none, err
		}
		return load(data)
	}, o)
}

// OpenFiles loads a value with load, which reads the files the value is made from through the Files it's given, and
// keeps the value current, as o says, watching each file the last load read. name names the value in the log. It
// returns load's error when the first load fails, and ErrEvery for a time between looks below zero.
func OpenFiles[T any](name string, load func(files *Files) (T, error), o Options) (*File[T], error) {
	if o.Every < 0 {
		return nil, ErrEvery
	}
	if o.Every == 0 {
		o.Every = time.Second
	}
	if o.Now == nil {
		o.Now = time.Now
	}
	f := &File[T]{name: name, load: load, now: o.Now, every: o.Every, signals: o.Signals, log: o.Log}
	files := &Files{}
	value, err := load(files)
	if err != nil {
		return nil, err
	}
	f.value.Store(&value)
	f.seen, f.due = files.read, f.now().Add(f.every)
	return f, nil
}

// Value is the value the files last loaded. When a look at the files is due, or a signal came, it looks first, and
// loads the value again if one changed.
func (f *File[T]) Value() T {
	if f.lock.TryLock() {
		f.look()
		f.lock.Unlock()
	}
	return *f.value.Load()
}

// look loads the value again when a look is due and a file the last load read has changed, or a signal came. A load
// that fails keeps the last value, and is reported: a load runs only on a change or a signal, so each state the files
// are in is reported once. The caller holds the lock.
func (f *File[T]) look() {
	signalled := f.signalled()
	now := f.now()
	if !signalled && now.Before(f.due) {
		return
	}
	f.due = now.Add(f.every)
	if !signalled && !hasChanged(f.seen) {
		return
	}
	files := &Files{}
	value, err := f.load(files)
	f.seen = files.read
	if err != nil {
		f.logf("reload %s: kept the last good copy: %v", f.name, Describe(err))
		return
	}
	f.value.Store(&value)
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

// Files is what a load reads the files of its value through, as OpenFiles gives it: the File watches each file read
// through it, by its path or in a folder, whether it opened or not. It's for the one load it's given to, and for that
// load's goroutine: a file read once the load has returned isn't watched.
type Files struct {
	read []watched
}

// watched is a file a load read: its path, and the file as it was then, as it showed once opened, or else as a look
// at its path showed it; nil when that couldn't be looked at either.
type watched struct {
	path string
	info fs.FileInfo
}

// ReadFile reads the file at path, as os.ReadFile does, and watches it.
func (f *Files) ReadFile(path string) ([]byte, error) {
	file, err := os.Open(path)
	if err != nil {
		f.watch(path, nil)
		return nil, err
	}
	defer file.Close()
	f.watch(path, file)
	return io.ReadAll(file)
}

// Folder is the folder at dir as a file system, as os.DirFS gives it, which watches each file opened in it.
func (f *Files) Folder(dir string) fs.FS {
	return folder{files: f, dir: dir, fsys: os.DirFS(dir)}
}

// watch watches the file at path, as file, which is open, shows it, or else, with file nil, as a look at its path
// shows it.
func (f *Files) watch(path string, file fs.File) {
	var info fs.FileInfo
	if file != nil {
		info, _ = file.Stat()
	}
	if info == nil {
		info, _ = os.Stat(path)
	}
	f.read = append(f.read, watched{path: path, info: info})
}

// folder is a folder whose files a load opens through its Files, which watch each of them.
type folder struct {
	files *Files
	dir   string
	fsys  fs.FS // the folder, as os.DirFS gives it
}

// Open opens the file at name in the folder, as os.DirFS does, and watches it, unless name isn't a path in the folder.
func (d folder) Open(name string) (fs.File, error) {
	file, err := d.fsys.Open(name)
	if fs.ValidPath(name) {
		d.files.watch(filepath.Join(d.dir, filepath.FromSlash(name)), file)
	}
	return file, err
}

// hasChanged reports whether a file of files has changed since a load read it: it's another file, of another size or
// modification time, or there when it couldn't be looked at, or gone.
func hasChanged(files []watched) bool {
	for _, file := range files {
		if info, _ := os.Stat(file.path); !isSameState(file.info, info) {
			return true
		}
	}
	return false
}

// Describe is err as a log line may give it: for an error opening, reading, writing or renaming a file, an
// fs.PathError or an os.LinkError anywhere in its chain, what was done and what went wrong, without the files' paths,
// which no log line holds, and without the words around it, which may name them; any other error as it is. Every part
// of the module that logs a file's error gives it through Describe, and names the file by what it is instead, as a
// File's log line names its value.
func Describe(err error) error {
	if failed, isPath := errors.AsType[*fs.PathError](err); isPath {
		return fmt.Errorf("%s: %w", failed.Op, failed.Err)
	}
	if failed, isLink := errors.AsType[*os.LinkError](err); isLink {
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
