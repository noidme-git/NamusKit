package backup

import (
	"archive/tar"
	"bufio"
	"context"
	"crypto/hpke"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"time"

	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// ErrOptions is options Make or Restore can't work with. Its error says which.
const ErrOptions Error = "backup: options a backup can't be made or restored with"

// deletionKind is NIP-09's deletion request. Every backup keeps it: a restore without its deletions would bring back
// what their authors deleted.
const deletionKind = 5

// largestKind is the largest event kind, as NIP-01 numbers them.
const largestKind = 65535

// eventsEntry is the archive's file of events, one a line.
const eventsEntry = "events.jsonl"

// Options say what a backup holds and where it goes.
type Options struct {
	// Events is the relay's event store, which exports the events a backup keeps.
	Events Strfry
	// Kinds lists the kinds of event a backup keeps: those the relay keeps for good, such as profiles, listings and
	// labels. Deletions, kind 5, are kept whether it lists them or not, and gift wraps, kind 1059, never are: their
	// p tags name who each was for.
	Kinds []int
	// Files lists the state files a backup copies, each by its full, clean path: the ban list, the hold store, the
	// case journal and the blob index, say. They're copied after the export, so a ban list a backup holds is at least
	// as new as its events: a takedown made while the export ran is in it, and a restore leaves out what it removed.
	Files []string
	// Key is the public half of the backup key every backup is sealed to.
	Key keyfile.Key
	// Target is where backups are kept.
	Target Target
	// Work is a folder for the files a backup is made from, readable by the program alone. Make leaves nothing in
	// it, and needs room there for twice the backup.
	Work string
	// Now is the clock a backup's name is taken from.
	Now func() time.Time
	// Log takes a line for each backup made, with its name and counts, never an event or a file's contents; nil
	// means none.
	Log func(line string)
}

// Made is a backup Make made.
type Made struct {
	// Name is the backup's name at its target: the time it was made, in UTC, and ".backup".
	Name string
	// Events counts the events it holds.
	Events int
	// LeftOut counts the events the export gave of a kind not asked for, which it doesn't hold.
	LeftOut int
	// Size is the sealed backup's size in bytes.
	Size int64
}

// Make makes a backup: it exports the events of the kinds o names, and deletions, from the event store, then copies
// each state file; it seals them to the backup key, and puts the backup at the target under a name from the time. It
// leaves out any event of another kind the export gives, and counts it, so a backup never holds what it wasn't asked
// to, and it refuses to be asked for gift wraps. Each state file is copied as its program would reopen it after a
// crash at that moment (see copyState), one after another, not all at one instant.
//
// It returns ErrOptions or ErrKey for options it can't work with, gift wraps among the kinds included, before it runs
// anything; ErrExport for an export
// that failed; the error opening a state file, such as one fs.ErrNotExist matches, or ErrState for one that isn't a
// regular file; and the target's error. A backup that fails goes nowhere, and Make removes what it made in Work.
func Make(ctx context.Context, o Options) (Made, error) {
	kinds, err := o.check()
	if err != nil {
		return Made{}, err
	}
	public, err := publicKey(o.Key)
	if err != nil {
		return Made{}, err
	}
	at := o.Now().UTC().Truncate(time.Second)
	made := Made{Name: at.Format("20060102T150405Z") + ".backup"}
	work, err := os.MkdirTemp(o.Work, "backup-")
	if err != nil {
		return Made{}, err
	}
	defer os.RemoveAll(work)

	events, err := create(filepath.Join(work, eventsEntry))
	if err != nil {
		return Made{}, err
	}
	defer events.Close()
	buffered := bufio.NewWriter(events)
	err = o.Events.scan(ctx, kinds, func(line []byte) error {
		e, err := nostr.ParseEvent(line)
		if err != nil {
			return fmt.Errorf("%w: a line that isn't an event", ErrExport)
		}
		if _, found := slices.BinarySearch(kinds, int(e.Kind)); !found {
			made.LeftOut++
			return nil
		}
		made.Events++
		buffered.Write(line)
		return buffered.WriteByte('\n')
	})
	if err == nil {
		err = buffered.Flush()
	}
	if err != nil {
		return Made{}, err
	}

	entries := []entry{{eventsEntry, events}}
	for index, path := range o.Files {
		copied, err := create(filepath.Join(work, "file-"+strconv.Itoa(index)))
		if err != nil {
			return Made{}, err
		}
		defer copied.Close()
		if err := copyState(path, copied); err != nil {
			return Made{}, err
		}
		entries = append(entries, entry{filesFolder + path, copied})
	}

	sealed, err := create(filepath.Join(work, made.Name))
	if err != nil {
		return Made{}, err
	}
	defer sealed.Close()
	if err := writeArchive(public, made.Name, at, sealed, entries); err != nil {
		return Made{}, err
	}
	if made.Size, err = sealed.Seek(0, io.SeekEnd); err != nil {
		return Made{}, err
	}
	if _, err := sealed.Seek(0, io.SeekStart); err != nil {
		return Made{}, err
	}
	if err := o.Target.Put(ctx, made.Name, sealed); err != nil {
		return Made{}, err
	}
	o.logf("backup %s: %d events, %d left out of kinds not asked for, %d state files, %d bytes sealed", made.Name,
		made.Events, made.LeftOut, len(o.Files), made.Size)
	return made, nil
}

// check refuses options Make can't work with, and gives the kinds a backup keeps: those o names and deletions,
// each once, in order.
func (o Options) check() ([]int, error) {
	if err := o.Events.check(); err != nil {
		return nil, err
	}
	if err := checkFiles(o.Files); err != nil {
		return nil, err
	}
	switch {
	case o.Target == nil:
		return nil, fmt.Errorf("%w: no target", ErrOptions)
	case o.Work == "":
		return nil, fmt.Errorf("%w: no work folder", ErrOptions)
	case o.Now == nil:
		return nil, fmt.Errorf("%w: no clock", ErrOptions)
	}
	kinds := append([]int{deletionKind}, o.Kinds...)
	for _, kind := range kinds {
		switch {
		case kind < 0 || kind > largestKind:
			return nil, fmt.Errorf("%w: a kind that isn't 0 to 65535", ErrOptions)
		case kind == int(nostr.GiftWrap):
			return nil, fmt.Errorf("%w: gift wraps, kind 1059, which a backup never keeps", ErrOptions)
		}
	}
	slices.Sort(kinds)
	return slices.Compact(kinds), nil
}

// logf writes a line to the log, when there is one.
func (o Options) logf(format string, values ...any) {
	if o.Log != nil {
		o.Log(fmt.Sprintf(format, values...))
	}
}

// entry is one of an archive's files: its name in the archive, and the file that holds its bytes.
type entry struct {
	name string
	file *os.File
}

// writeArchive seals the archive, a tar of the entries in their order, each made at at, to public as the backup
// named name, into to.
func writeArchive(public hpke.PublicKey, name string, at time.Time, to io.Writer, entries []entry) error {
	s, err := newSealer(public, name, to)
	if err != nil {
		return err
	}
	archive := tar.NewWriter(s)
	for _, e := range entries {
		size, err := e.file.Seek(0, io.SeekEnd)
		if err != nil {
			return err
		}
		if _, err := e.file.Seek(0, io.SeekStart); err != nil {
			return err
		}
		header := &tar.Header{Typeflag: tar.TypeReg, Name: e.name, Mode: 0o600, Size: size, ModTime: at}
		if err := archive.WriteHeader(header); err != nil {
			return err
		}
		if _, err := io.CopyN(archive, e.file, size); err != nil {
			return err
		}
	}
	if err := archive.Close(); err != nil {
		return err
	}
	return s.Close()
}

// create makes a new file at path, readable and writable by its owner alone.
func create(path string) (*os.File, error) {
	return os.OpenFile(path, os.O_RDWR|os.O_CREATE|os.O_EXCL, 0o600)
}
