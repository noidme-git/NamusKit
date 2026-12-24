package backup

import (
	"archive/tar"
	"bufio"
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/reload"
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
	// back at that path, and an archive holding a file it doesn't list is refused.
	Files []string
	// Bans is the full path of the ban list the import is checked against, read once the state files are back: the
	// backup's own when it's one of them, or a newer one kept elsewhere.
	Bans string
	// Now is the clock the ban list is checked on.
	Now func() time.Time
	// Log takes a line for the restore, with its counts, and banfile's for the ban list, never an event or a file's
	// contents; nil means none.
	Log func(line string)
}

// Restored is what a restore put back.
type Restored struct {
	// Events counts the events given to the event store's import.
	Events int
	// LeftOut counts the backup's events the ban list bans, which weren't imported.
	LeftOut int
	// Files counts the state files put back.
	Files int
}

// Restore puts a backup back: it checks the whole archive first, then puts each state file it holds back at its
// path, replacing what's there, then reads the ban list and imports every event the ban list doesn't ban at Now. So
// a restore brings back no event a takedown removed, a moderator rejected, a hold keeps from being served, or a key
// that vanished deleted, whatever the backup's age, since each of those decisions is a ban; and the deletions the
// backup holds go to the import with the rest. The event store's own import then does with them as it does with any
// it takes. The programs that use the state files and the event store are stopped while it runs.
//
// It returns ErrOptions for options it can't work with, and ErrArchive for an archive it won't take, before it
// writes anything; the error writing a file; banfile's error reading the ban list, such as one fs.ErrNotExist
// matches for one that isn't there, before it imports anything; and ErrImport.
func Restore(ctx context.Context, o RestoreOptions) (Restored, error) {
	if err := o.check(); err != nil {
		return Restored{}, err
	}
	if err := checkArchive(o.Archive, o.Files); err != nil {
		return Restored{}, err
	}
	var restored Restored
	err := eachEntry(o.Archive, func(name string, body io.Reader) error {
		path, isFile := strings.CutPrefix(name, filesFolder)
		if !isFile {
			return nil
		}
		restored.Files++
		return putBack(path, body)
	})
	if err != nil {
		return Restored{}, err
	}
	reader, err := banfile.OpenReader(o.Bans, reload.Options{Now: o.Now, Log: o.Log})
	if err != nil {
		return Restored{}, err
	}
	list, now := reader.List(), o.Now()
	err = o.Events.importEvents(ctx, func(to io.Writer) error {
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
				if _, err := to.Write(line); err != nil {
					return err
				}
				_, err := io.WriteString(to, "\n")
				return err
			})
		})
	})
	if err != nil {
		return Restored{}, err
	}
	if o.Log != nil {
		o.Log(fmt.Sprintf("restore: %d events imported, %d left out that the ban list bans, %d state files put back",
			restored.Events, restored.LeftOut, restored.Files))
	}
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

// checkArchive refuses an archive a restore won't take, as ErrArchive says, reading it whole.
func checkArchive(archive io.ReadSeeker, files []string) error {
	var seen []string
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
		return nil
	})
	if err != nil {
		return err
	}
	if !slices.Contains(seen, eventsEntry) {
		return fmt.Errorf("%w: no events", ErrArchive)
	}
	return nil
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
