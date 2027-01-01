// Package banfile keeps a relay's ban list (package bans) in its file, for the two sides that use it. A Reader, for
// each part that enforces the list (the write policy, the gate, the blob server, search, the push relay), keeps the
// list current as the file changes; a Writer, for the moderators' tools, the only programs that write the file,
// appends their decisions to it:
//
//	banHangups := make(chan os.Signal, 1)
//	signal.Notify(banHangups, syscall.SIGHUP)
//	reader, err := banfile.OpenReader(path, reload.Options{Now: clock.Now, Signals: banHangups, Log: log})
//	if entry, banned := reader.List().MatchEvent(ev, clock.Now()); banned { … }
//
//	err := banfile.NewWriter(path, log).Append(entry)
//
// A Reader loads the file as package reload does: it looks at the file at most once a second, unless its options say
// otherwise (reload.Options.Every), and on a signal, and loads it again when it has changed, and a file it can't read
// keeps the last list that loaded. OpenReader fails when there's no file, so a wrong path never passes for an empty
// list: an operator starts a list with an empty file, or one of an empty line, as echo makes. A line Parse can't read,
// or that its hash doesn't cover, is skipped; each load counts those on the log, and the lines kept that don't follow
// the line before them, by number, never with their text. A file with lines and none of them an entry isn't taken for
// an empty list, so a wrong file at the path, or the list saved with CRLF line endings, lifts no ban: OpenReader
// refuses it, a Reader keeps the last list that loaded and says so, and a Writer appends nothing (ErrUnreadable).
//
// A Writer appends whole lines, and syncs them to the disk before Append returns. Writers take turns: each holds a
// lock on a file beside the list, named for it with ".lock" after, while it reads the file and appends, so each line
// follows the one before it, however many programs write. A writer stopped in the middle of its write leaves the start
// of a line with no newline: readers leave it out, and the next writer cuts it off before it appends, and logs that it
// did. Any other last line with no newline stays, as package bans reads it: a whole line, as an editor may save it,
// is read, and anything else is skipped and counted. The next writer ends it with a newline before it appends, and
// logs that it did, so neither the line nor what was put at the path is cut away. A new list is made readable and
// writable by its owner alone (mode 0600), since it may name networks, which can point at people; a list already there
// keeps its mode. The lock is flock(2)'s, as Linux, macOS and the BSDs give it.
//
// Level: organism.
package banfile

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"syscall"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/reload"
)

// Error is a refusal of the package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// ErrUnreadable is a ban file with lines, none of them an entry Parse keeps: another file put at the path, or
// the list saved in another form, such as with CRLF line endings. Its error names how many lines and the first by its
// number, never their text.
const ErrUnreadable Error = "banfile: a file whose lines hold no entry"

// Reader keeps the ban list in a file current, for the parts that enforce it. Several goroutines may use it at once.
type Reader struct {
	file *reload.File[*bans.List]
}

// OpenReader reads the ban file at path, and keeps its list current as o says, reporting on o.Log. It returns the
// error reading the file, such as one fs.ErrNotExist matches for a file that isn't there, ErrUnreadable for a file
// whose lines hold no entry, and reload's refusal of o.
func OpenReader(path string, o reload.Options) (*Reader, error) {
	name, log := filepath.Base(path), o.Log
	load := func(data []byte) (*bans.List, error) {
		return ParseFile(name, data, log)
	}
	file, err := reload.Open(path, load, o)
	if err != nil {
		return nil, err
	}
	return &Reader{file: file}, nil
}

// ParseFile reads a ban file's bytes, data, as a Reader loads the file, for a list kept somewhere other than at its
// path, such as in a backup. It refuses a file whose lines hold no entry with ErrUnreadable, and counts on log the
// lines it skipped and those out of the chain, naming the file name, never their text; nil log means none.
func ParseFile(name string, data []byte, log func(line string)) (*bans.List, error) {
	list, err := parse(data)
	if err == nil {
		report(log, name, list.Problems())
	}
	return list, err
}

// List is the ban list as the file last gave it. It looks at the file first, when a look is due.
func (r *Reader) List() *bans.List {
	return r.file.Value()
}

// parse reads a ban file as a list. It refuses it with ErrUnreadable when Parse skips lines and keeps no entry, so a
// wrong file, or the list in another form, never passes for an empty list; empty lines and a torn one aren't skipped.
func parse(data []byte) (*bans.List, error) {
	list := bans.Parse(data)
	if problems := list.Problems(); len(problems) > 0 && len(list.Entries()) == 0 {
		return nil, fmt.Errorf("%w: %s; the first: %s", ErrUnreadable, lines(len(problems)), problems[0])
	}
	return list, nil
}

// report counts a load's problems on log, if it has any: the lines skipped, and those kept that don't follow the
// line before them, with the first by its number.
func report(log func(line string), name string, problems []bans.Problem) {
	if log == nil || len(problems) == 0 {
		return
	}
	skipped, unlinked := 0, 0
	for _, p := range problems {
		if p.Fault == bans.Unlinked {
			unlinked++
		} else {
			skipped++
		}
	}
	log(fmt.Sprintf("banfile %s: skipped %s, and kept %s out of the chain; the first: %s", name, lines(skipped),
		lines(unlinked), problems[0]))
}

// lines is a count of lines, as "1 line" or "2 lines".
func lines(count int) string {
	if count == 1 {
		return "1 line"
	}
	return fmt.Sprintf("%d lines", count)
}

// Writer appends entries to a ban file. Make one with NewWriter. Several goroutines, and several programs, may each
// append at once, through writers of their own or one they share: they take turns.
type Writer struct {
	path string
	log  func(line string)
}

// NewWriter makes a writer of the ban file at path, which logs what it recovers from on log; nil means nowhere. A line
// names the file and a count, never what the file holds.
func NewWriter(path string, log func(line string)) *Writer {
	return &Writer{path: path, log: log}
}

// Append adds entries at the file's end, in their order, each a line following the one before, and returns once they
// are synced to the disk. It makes the file when it isn't there. It cuts off what a writer stopped in the middle of its
// write left, ends any other last line that has no newline, and logs either. Append refuses an entry package bans
// refuses, naming it by its place, and a file whose lines hold no entry, with ErrUnreadable, and then writes nothing.
// When a write fails, the entries before the one it failed on may be in the file: appending them again is harmless,
// since the latest entry for a value is the one in force.
func (w *Writer) Append(entries ...bans.Entry) error {
	if len(entries) == 0 {
		return nil
	}
	unlock, err := w.lock()
	if err != nil {
		return err
	}
	defer unlock()
	data, err := os.ReadFile(w.path)
	missing := errors.Is(err, fs.ErrNotExist)
	if err != nil && !missing {
		return err
	}
	list, err := parse(data)
	if err != nil {
		return err
	}
	next, err := list.Append(entries...)
	if err != nil {
		return err
	}
	file, err := os.OpenFile(w.path, os.O_WRONLY|os.O_APPEND|os.O_CREATE, 0o600)
	if err != nil {
		return err
	}
	defer file.Close()
	name, unended := filepath.Base(w.path), false
	if torn := list.Torn(); torn > 0 {
		if err := file.Truncate(int64(len(data) - torn)); err != nil {
			return err
		}
		w.logf("banfile %s: cut off a torn last line of %d bytes, which a writer stopped in the middle of its "+
			"write left", name, torn)
	} else if unended = len(data) > 0 && data[len(data)-1] != '\n'; unended {
		next = append([]byte("\n"), next...)
	}
	if _, err := file.Write(next); err != nil {
		return err
	}
	if err := file.Sync(); err != nil {
		return err
	}
	if unended {
		w.logf("banfile %s: ended a last line that had no newline, as an editor may save it", name)
	}
	if missing {
		return journal.SystemFiles().SyncDir(filepath.Dir(w.path))
	}
	return nil
}

// lock waits for the file's lock, then holds it until unlock is called.
func (w *Writer) lock() (unlock func(), err error) {
	file, err := os.OpenFile(w.path+".lock", os.O_RDWR|os.O_CREATE, 0o600)
	if err != nil {
		return nil, err
	}
	descriptor := int(file.Fd())
	for {
		err = syscall.Flock(descriptor, syscall.LOCK_EX)
		if !errors.Is(err, syscall.EINTR) {
			break
		}
	}
	if err != nil {
		file.Close()
		return nil, err
	}
	return func() {
		syscall.Flock(descriptor, syscall.LOCK_UN)
		file.Close()
	}, nil
}

// logf writes a line to the writer's log, when it has one.
func (w *Writer) logf(format string, values ...any) {
	if w.log != nil {
		w.log(fmt.Sprintf(format, values...))
	}
}
