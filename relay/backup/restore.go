package backup

import (
	"archive/tar"
	"bufio"
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"time"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// ErrArchive is an archive a restore won't take: an entry that isn't a regular file, or one that's neither the
// events nor a state file the operator lists, an entry given twice, no events, or a line of events that isn't an
// event. Its error names the entry or the line by its number, never its name or contents.
const ErrArchive Error = "backup: an archive a restore won't take"

// RestoreOptions say what a restore takes and where it puts it.
type RestoreOptions struct {
	// Archive is a backup's archive, as Open writes it. Restore reads it more than once.
	Archive io.ReadSeeker
	// Events is the event store the backup's events are imported into.
	Events Strfry
	// Files lists the state files a restore puts back, each by its full, clean path: the backup's copy of each goes
	// back at that path, where nothing is or the copy's bytes are, and an archive holding a file it doesn't list is
	// refused.
	Files []string
	// Bans is the full path of the ban list the import is checked against: the backup's copy when it's one of the
	// state files the archive holds, as that path will hold it once they're back, or else the list at that path,
	// such as a newer one kept elsewhere.
	Bans string
	// Now is the clock the ban list is checked on.
	Now func() time.Time
	// Log takes a line for the restore, with its counts and the ban list the import was checked against, the
	// backup's copy or the list at Bans, by its path, and banfile's for the ban list, never an event or a file's
	// contents; nil means none.
	Log func(line string)
	// DryRun checks and counts all a restore does, and writes nothing: no state file goes back, and nothing is
	// imported.
	DryRun bool
}

// Restored is what a restore put back, or, for a dry run, would.
type Restored struct {
	// Events counts the events given to the event store's import.
	Events int
	// LeftOut counts the backup's events the ban list bans, which weren't imported.
	LeftOut int
	// Files counts the state files put back.
	Files int
}

// Restore puts a backup back. First it checks the whole archive, and that each state file it holds is either not at
// its path or there with the copy's bytes, as a restore that failed leaves it, and it reads the ban list. Then it
// puts each of those state files back at its path, and imports every event the ban list doesn't ban at Now. So a
// restore brings back no event a takedown removed, a moderator rejected, a hold keeps from being served, or a key
// that vanished deleted, whatever the backup's age, since each of those decisions is a ban; and the deletions the
// backup holds go to the import with the rest. The event store's own import then does with them as it does with any
// it takes. The programs that use the state files and the event store are stopped while it runs.
//
// It never replaces a state file that's there and differs from the backup's copy: whatever was written to it since
// the backup, such as a ban, would be lost, and the import checked against the older list. An operator who means the
// backup's copy to replace one moves it aside first. When the state files outlived the event store, they're moved
// aside, Bans names the ban list among them, and they go back to their paths once the restore is done; a newer ban
// list kept elsewhere goes to its path the same way, or the relay starts again enforcing the backup's older one.
//
// It returns, before it writes anything, ErrOptions for options it can't work with; ErrArchive for an archive it
// won't take; an error fs.ErrExist matches, naming the path, for a state file that's there and differs from the
// backup's copy, which, for the ban list at Bans, says to give the moved list's path as Bans; and the error reading
// the ban list, such as one fs.ErrNotExist matches for one that isn't there, or banfile.ErrUnreadable. Then it returns
// the error writing a file, and ErrImport. Its log's last line names the ban list the import was checked against.
func Restore(ctx context.Context, o RestoreOptions) (Restored, error) {
	if err := o.check(); err != nil {
		return Restored{}, err
	}
	held, err := checkArchive(o.Archive, o.Files, o.Bans)
	if err != nil {
		return Restored{}, err
	}
	list, from, err := o.banList(held)
	if err != nil {
		return Restored{}, err
	}
	restored, now := Restored{Files: len(held)}, o.Now()
	kept := func(fn func(line []byte) error) error {
		return eachEntry(o.Archive, func(name string, body io.Reader) error {
			if name != eventsEntry {
				return nil
			}
			return eachEvent(body, func(line []byte, e nostr.Event) error {
				if _, banned := list.MatchEvent(e, now); banned {
					restored.LeftOut++
					return nil
				}
				restored.Events++
				return fn(line)
			})
		})
	}
	if o.DryRun {
		if err := kept(func([]byte) error { return nil }); err != nil {
			return Restored{}, err
		}
		o.logf("restore, a dry run: %d events to import, %d to leave out that %s bans, %d state files to put back; "+
			"nothing written", restored.Events, restored.LeftOut, from, restored.Files)
		return restored, nil
	}
	if err := putBackAll(o.Archive); err != nil {
		return Restored{}, err
	}
	err = o.Events.importEvents(ctx, func(to io.Writer) error {
		return kept(func(line []byte) error {
			if _, err := to.Write(line); err != nil {
				return err
			}
			_, err := io.WriteString(to, "\n")
			return err
		})
	})
	if err != nil {
		return Restored{}, err
	}
	o.logf("restore: %d events imported, %d left out that %s bans, %d state files put back", restored.Events,
		restored.LeftOut, from, restored.Files)
	return restored, nil
}

// check refuses options Restore can't work with.
func (o RestoreOptions) check() error {
	if err := o.Events.check(); err != nil {
		return err
	}
	if err := checkFiles(o.Files); err != nil {
		return err
	}
	switch {
	case o.Archive == nil:
		return fmt.Errorf("%w: no archive", ErrOptions)
	case !filepath.IsAbs(o.Bans):
		return fmt.Errorf("%w: the ban list isn't named by its full path", ErrOptions)
	case o.Now == nil:
		return fmt.Errorf("%w: no clock", ErrOptions)
	}
	return nil
}

// logf writes a line to the log, when there is one.
func (o RestoreOptions) logf(format string, values ...any) {
	if o.Log != nil {
		o.Log(fmt.Sprintf(format, values...))
	}
}

// banList reads the ban list the import is checked against: the archive's copy when it holds the state file Bans
// names, which is what that path holds once the state files are back, or else the list at Bans. It says which, for
// the restore's log: "the backup's copy of the ban list at" Bans, or "the ban list at" Bans.
func (o RestoreOptions) banList(held []string) (list *bans.List, from string, err error) {
	var data []byte
	if slices.Contains(held, o.Bans) {
		from = "the backup's copy of the ban list at " + o.Bans
		err = eachEntry(o.Archive, func(name string, body io.Reader) error {
			if name != filesFolder+o.Bans {
				return nil
			}
			var readErr error
			data, readErr = io.ReadAll(body)
			return readErr
		})
	} else {
		from = "the ban list at " + o.Bans
		data, err = os.ReadFile(o.Bans)
	}
	if err != nil {
		return nil, "", err
	}
	list, err = banfile.ParseFile(filepath.Base(o.Bans), data, o.Log)
	return list, from, err
}

// checkArchive refuses an archive a restore won't take, as ErrArchive says, and a state file it holds that's there
// at its path and differs from its copy (see checkInPlace), reading it whole; banList is the path of the ban list the
// import is checked against. It gives the paths of the state files it holds.
func checkArchive(archive io.ReadSeeker, files []string, banList string) ([]string, error) {
	var seen, held []string
	number := 0
	err := eachEntry(archive, func(name string, body io.Reader) error {
		number++
		path, isFile := strings.CutPrefix(name, filesFolder)
		switch {
		case slices.Contains(seen, name):
			return fmt.Errorf("%w: entry %d is given twice", ErrArchive, number)
		case name != eventsEntry && (!isFile || !slices.Contains(files, path)):
			return fmt.Errorf("%w: entry %d is neither the events nor a state file the restore lists", ErrArchive,
				number)
		}
		seen = append(seen, name)
		if name == eventsEntry {
			return eachEvent(body, func([]byte, nostr.Event) error { return nil })
		}
		held = append(held, path)
		return checkInPlace(path, body, path == banList)
	})
	if err != nil {
		return nil, err
	}
	if !slices.Contains(seen, eventsEntry) {
		return nil, fmt.Errorf("%w: no events", ErrArchive)
	}
	return held, nil
}

// eachEntry gives fn each of the archive's entries, from its start, by name, and stops at the first error fn
// returns. An entry that isn't a regular file is ErrArchive.
func eachEntry(archive io.ReadSeeker, fn func(name string, body io.Reader) error) error {
	if _, err := archive.Seek(0, io.SeekStart); err != nil {
		return err
	}
	entries := tar.NewReader(archive)
	for number := 1; ; number++ {
		header, err := entries.Next()
		if errors.Is(err, io.EOF) {
			return nil
		}
		if err != nil {
			return fmt.Errorf("%w: entry %d doesn't read", ErrArchive, number)
		}
		if header.Typeflag != tar.TypeReg {
			return fmt.Errorf("%w: entry %d isn't a regular file", ErrArchive, number)
		}
		if err := fn(header.Name, entries); err != nil {
			return err
		}
	}
}

// eachEvent gives fn each line of events, without its newline, with the event it holds. A line that isn't an event
// is ErrArchive.
func eachEvent(events io.Reader, fn func(line []byte, e nostr.Event) error) error {
	lines := bufio.NewScanner(events)
	lines.Buffer(make([]byte, 64<<10), longestLine)
	number := 0
	for lines.Scan() {
		number++
		e, err := nostr.ParseEvent(lines.Bytes())
		if err != nil {
			return fmt.Errorf("%w: line %d of the events isn't an event", ErrArchive, number)
		}
		if err := fn(lines.Bytes(), e); err != nil {
			return err
		}
	}
	if err := lines.Err(); err != nil {
		return fmt.Errorf("%w: line %d of the events doesn't read", ErrArchive, number+1)
	}
	return nil
}

// checkInPlace refuses a state file that's there at path and differs from the backup's copy, which a restore would
// lose: anything at the path but a regular file with the copy's bytes, such as a newer ban list, a folder or a link.
// A file that isn't there passes, and so does one that holds the copy, as a restore that failed after putting it back
// leaves it, so the restore can run again. It opens the file without waiting or following a link. The refusal of the
// ban list the import is checked against, isBanList, says to give the moved list's path as the ban list: a restore run
// again with this path would check the import against the backup's copy.
func checkInPlace(path string, copy io.Reader, isBanList bool) error {
	info, err := os.Lstat(path)
	if errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	if err != nil {
		return err
	}
	if info.Mode().IsRegular() {
		file, err := os.OpenFile(path, os.O_RDONLY|syscall.O_NONBLOCK|syscall.O_NOFOLLOW, 0)
		if err != nil {
			return err
		}
		defer file.Close()
		if same, err := sameBytes(file, copy); err != nil || same {
			return err
		}
	}
	if isBanList {
		return fmt.Errorf("backup: %s is there and isn't the backup's copy, so a restore won't replace it; it's the "+
			"ban list the import is checked against, so move it aside, give its new path as the ban list, since this "+
			"path would check the import against the backup's copy, and move it back once the restore is done: %w",
			path, fs.ErrExist)
	}
	return fmt.Errorf("backup: %s is there and isn't the backup's copy, so a restore won't replace it; move it aside "+
		"for the copy to go back: %w", path, fs.ErrExist)
}

// sameBytes reports whether a and b read the same bytes to their ends.
func sameBytes(a, b io.Reader) (bool, error) {
	fromA, fromB := make([]byte, 32<<10), make([]byte, 32<<10)
	for {
		n, errA := io.ReadFull(a, fromA)
		if errA != nil && errA != io.EOF && errA != io.ErrUnexpectedEOF {
			return false, errA
		}
		m, errB := io.ReadFull(b, fromB)
		if errB != nil && errB != io.EOF && errB != io.ErrUnexpectedEOF {
			return false, errB
		}
		if !bytes.Equal(fromA[:n], fromB[:m]) {
			return false, nil
		}
		if errA != nil || errB != nil {
			return errA != nil && errB != nil, nil
		}
	}
}

// putBackAll puts each state file the archive holds back at its path.
func putBackAll(archive io.ReadSeeker) error {
	return eachEntry(archive, func(name string, body io.Reader) error {
		if path, isFile := strings.CutPrefix(name, filesFolder); isFile {
			return putBack(path, body)
		}
		return nil
	})
}

// putBack writes body beside the file at path, syncs it and renames it into place, then syncs the folder, so the
// file is the backup's copy whole or, after a crash, what it was. The copy is readable and writable by its owner
// alone.
func putBack(path string, body io.Reader) error {
	dir := filepath.Dir(path)
	temp, err := os.CreateTemp(dir, "."+filepath.Base(path)+".*.restore")
	if err != nil {
		return err
	}
	_, err = io.Copy(temp, body)
	if err == nil {
		err = temp.Sync()
	}
	if closeErr := temp.Close(); err == nil {
		err = closeErr
	}
	if err == nil {
		err = os.Rename(temp.Name(), path)
	}
	if err != nil {
		os.Remove(temp.Name())
		return err
	}
	return journal.SystemFiles().SyncDir(dir)
}
