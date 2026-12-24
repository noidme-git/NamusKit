// Package journal keeps a program's state in one file of JSON lines that only grows, so the state outlasts a restart
// and a crash. A program opens its journal as it starts, replays the records to rebuild its state, and appends a
// record for each change from then on:
//
//	j, err := journal.Open[Record](journal.Options{Dir: stateDir, Name: "facts"})
//	err = j.Replay(func(r Record) error { state.apply(r); return nil })
//	err = j.Append(Record{…})
//
// The file's first line is its header, {"v":1,"gen":…,"salt":…}: the format's version; the journal's generation, 16
// random bytes as base64url, which stays the journal's while the file does; and its salt, 32 random bytes as
// base64url, for a program that keys the hashes of what it keeps (an address, a token) so they mean nothing outside
// this journal. The salt is in the file, so it hides nothing from someone who reads the file; never log it. Each line
// after the header is one record, as encoding/json writes it, and Replay reads each strictly (package strict), so a
// record type keeps a field for every key its lines hold.
//
// Append returns once its record is written and synced to the disk, so a record it kept outlasts a crash. When a
// write or a sync fails, what it may have left is cut off the file before anything else is written, so a later record
// is never glued to a broken one. A crash in the middle of a write can leave the last line cut short: Open drops it,
// and logs that it did. Now and then the program compacts its journal: Compact replaces the records with a snapshot
// of the state they built.
//
// A file is made whole or not at all: a new journal's, and a compacted one's, is written beside its name, synced, then
// renamed over it, so a crash at any point leaves the old file or the new one, never a mix. One program opens a
// journal at a time. Files are readable and writable by their owner alone (mode 0600), in a folder the program owns,
// which Open doesn't make.
//
// It logs nothing but what it recovers from, through Options.Log, and never a record or the salt.
//
// Level: organism.
package journal

import (
	"bytes"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"iter"
	"os"
	"path/filepath"
	"strings"
	"sync"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// Error is a refusal of the journal's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrName is a name that isn't a file's name in the folder: empty, "." or "..", or holding a slash.
	ErrName Error = "journal: a name that isn't a file's name"
	// ErrHeader is a file whose first line isn't a header this package writes: a line ended by a newline, holding
	// {"v":1,"gen":…,"salt":…} with no other key, its generation 16 bytes and its salt 32, each as base64url.
	ErrHeader Error = "journal: a header that doesn't read"
	// ErrDamaged is a line after the header that isn't a record of the journal's type. Replay names its line,
	// counted from 1 for the header, and never its text.
	ErrDamaged Error = "journal: a line that isn't a record"
	// ErrShort is a file that no longer holds whole the lines the journal wrote to it while it was open: shorter, as
	// when lines were removed from its end, or with a line put in, so its first bytes, as many as the journal wrote,
	// end in the middle of one. Replay names the first line the file no longer holds whole. It's a kind of
	// ErrDamaged, which errors.Is matches too, so a program that refuses a damaged journal refuses a short one.
	ErrShort Error = "journal: a file that falls short of the lines written to it"
	// ErrClosed is a journal used after Close.
	ErrClosed Error = "journal: closed"
)

// Is reports whether e is a kind of target: ErrShort is a kind of ErrDamaged.
func (e Error) Is(target error) bool {
	return e == ErrShort && target == ErrDamaged
}

// The header's format.
const (
	version         = 1
	generationBytes = 16
	saltBytes       = 32
)

// encoding is how the header writes its generation and salt: base64url with no padding, read strictly.
func encoding() *base64.Encoding {
	return base64.RawURLEncoding.Strict()
}

// Options say where a journal is kept, and what it takes from the program.
type Options struct {
	// Dir is the folder the journal's file is in. It must be there already.
	Dir string
	// Name is the file's name in Dir. Compacting writes a file named Name + ".new" beside it.
	Name string
	// Files are where the file is kept; nil means SystemFiles.
	Files Files
	// Random is where a new journal's generation and salt come from; nil means crypto/rand.
	Random io.Reader
	// Log takes a line for each thing the journal recovers from, such as a last line cut short by a crash; nil
	// means none. A line names the journal and a count, never a record.
	Log func(line string)
}

// header is a journal's first line.
type header struct {
	V    int    `json:"v"`
	Gen  string `json:"gen"`
	Salt string `json:"salt"`
}

// Journal is one journal file, open to append to, of records of type R. Several goroutines may use it at once, and
// each call waits for the one before it to finish with the file.
type Journal[R any] struct {
	files      Files
	dir, path  string
	temp, name string
	log        func(line string)
	generation string
	salt       []byte

	lock  sync.Mutex
	file  File  // nil once closed
	size  int64 // the file's length through its last whole, synced line
	dirty bool  // a failed write may have left bytes past size, which are cut off before the next
}

// Open opens the journal o names, making a new one, with a new generation and salt, when its file isn't there. It
// drops a last line a crash cut short, and logs that it did, and removes what a compaction a crash stopped left
// beside the file. It returns ErrName for a name that isn't a file's name, and ErrHeader for a file whose header
// doesn't read.
func Open[R any](o Options) (*Journal[R], error) {
	if !isFileName(o.Name) {
		return nil, ErrName
	}
	if o.Files == nil {
		o.Files = SystemFiles()
	}
	if o.Random == nil {
		o.Random = rand.Reader
	}
	path := filepath.Join(o.Dir, o.Name)
	j := &Journal[R]{files: o.Files, dir: o.Dir, path: path, temp: path + ".new", name: o.Name, log: o.Log}
	// A copy a compaction left when a crash stopped it holds records the journal no longer needs.
	j.files.Remove(j.temp)
	data, err := j.read()
	if errors.Is(err, fs.ErrNotExist) {
		if err := j.create(o.Random); err != nil {
			j.closeFile()
			return nil, err
		}
		return j, nil
	}
	if err != nil {
		return nil, err
	}
	if err := j.readHeader(data); err != nil {
		return nil, err
	}
	file, err := j.files.OpenFile(path, os.O_WRONLY|os.O_APPEND, 0)
	if err != nil {
		return nil, err
	}
	whole := int64(bytes.LastIndexByte(data, '\n') + 1)
	if torn := int64(len(data)) - whole; torn > 0 {
		if err := cut(file, whole); err != nil {
			file.Close()
			return nil, err
		}
		j.logf("journal %s: dropped a torn last line of %d bytes, which a crash cut short", j.name, torn)
	}
	j.file, j.size = file, whole
	return j, nil
}

// Generation is the journal's generation, as its header gives it: 16 bytes as base64url, which stay the same while
// the file does.
func (j *Journal[R]) Generation() string {
	return j.generation
}

// Salt is a copy of the journal's salt: 32 random bytes, the same while the file is, for keying the hashes of what
// the program keeps. Never log it.
func (j *Journal[R]) Salt() []byte {
	return bytes.Clone(j.salt)
}

// Append adds r at the journal's end, as one line, and returns once the line is synced to the disk.
func (j *Journal[R]) Append(r R) error {
	line, err := encodeLine(r)
	if err != nil {
		return err
	}
	j.lock.Lock()
	defer j.lock.Unlock()
	if j.file == nil {
		return ErrClosed
	}
	return j.write(line)
}

// Replay gives fn each record the journal holds, in the order they were appended, and stops at the first error fn
// returns, which it returns. It reads the file whole while appends wait, then calls fn with none waiting, so fn may
// use the journal. A line that isn't a record stops it with ErrDamaged, naming the line. A file that no longer holds
// whole the lines the journal wrote to it, such as one shorter than what it wrote, gives fn the whole records it
// still holds, up to that length, then stops with ErrShort, naming the first line it no longer holds whole.
func (j *Journal[R]) Replay(fn func(R) error) error {
	j.lock.Lock()
	if j.file == nil {
		j.lock.Unlock()
		return ErrClosed
	}
	data, err := j.read()
	size := j.size
	j.lock.Unlock()
	if err != nil {
		return err
	}
	// The whole lines the file holds, up to the length the journal wrote: all it wrote, unless the file is shorter, or
	// a line put in moved the end of the last.
	written := data[:min(int64(len(data)), size)]
	written = written[:bytes.LastIndexByte(written, '\n')+1]
	_, records, isHeaderWhole := bytes.Cut(written, []byte("\n"))
	number := 0 // the last line read, the header line 1
	if isHeaderWhole {
		number = 1
	}
	for len(records) > 0 {
		var line []byte
		line, records, _ = bytes.Cut(records, []byte("\n"))
		number++
		var r R
		if strict.Decode(line, &r) != nil {
			return fmt.Errorf("journal %s: line %d: %w", j.name, number, ErrDamaged)
		}
		if err := fn(r); err != nil {
			return err
		}
	}
	if int64(len(written)) < size {
		return fmt.Errorf("journal %s: line %d: %w", j.name, number+1, ErrShort)
	}
	return nil
}

// Compact replaces every record the journal holds with snapshot's, in snapshot's order, under the same header, and
// appends after them from then on. Every other call waits from the moment Compact begins until it returns, while it
// reads the snapshot too, so an Append that comes meanwhile lands after the snapshot and is never lost. So snapshot
// must not call the journal: it would wait for itself. The snapshot must hold every record appended before Compact is
// called that the state still needs: Compact can't tell which records the snapshot stands for.
//
// It writes the new file beside the journal's name, syncs it and renames it over that name, then syncs the folder. An
// error before the rename leaves the old file in place, and the journal appending to it; an error syncing the folder
// leaves the new file in place, and the journal appending to it. Either way, a crash leaves one whole file, the old or
// the new.
func (j *Journal[R]) Compact(snapshot iter.Seq[R]) error {
	j.lock.Lock()
	defer j.lock.Unlock()
	if j.file == nil {
		return ErrClosed
	}
	data, err := j.headerLine()
	if err != nil {
		return err
	}
	for r := range snapshot {
		line, err := encodeLine(r)
		if err != nil {
			return err
		}
		data = append(data, line...)
	}
	return j.install(data)
}

// Close closes the journal's file. Every call after it returns ErrClosed.
func (j *Journal[R]) Close() error {
	j.lock.Lock()
	defer j.lock.Unlock()
	if j.file == nil {
		return ErrClosed
	}
	return j.closeFile()
}

// closeFile closes the file, if it's open. The caller holds the lock, or owns j alone.
func (j *Journal[R]) closeFile() error {
	if j.file == nil {
		return nil
	}
	err := j.file.Close()
	j.file = nil
	return err
}

// read reads the journal's file whole.
func (j *Journal[R]) read() ([]byte, error) {
	file, err := j.files.OpenFile(j.path, os.O_RDONLY, 0)
	if err != nil {
		return nil, err
	}
	data, err := io.ReadAll(file)
	if closeErr := file.Close(); err == nil {
		err = closeErr
	}
	return data, err
}

// readHeader reads the header at data's start into j.
func (j *Journal[R]) readHeader(data []byte) error {
	line, _, found := bytes.Cut(data, []byte("\n"))
	var h header
	if !found || strict.DecodeFile(line, &h) != nil || h.V != version {
		return ErrHeader
	}
	generation, err := encoding().DecodeString(h.Gen)
	if err != nil || len(generation) != generationBytes {
		return ErrHeader
	}
	salt, err := encoding().DecodeString(h.Salt)
	if err != nil || len(salt) != saltBytes {
		return ErrHeader
	}
	j.generation, j.salt = h.Gen, salt
	return nil
}

// create makes a new journal, with a generation and a salt from random, and opens it to append to.
func (j *Journal[R]) create(random io.Reader) error {
	generation, salt := make([]byte, generationBytes), make([]byte, saltBytes)
	if _, err := io.ReadFull(random, generation); err != nil {
		return err
	}
	if _, err := io.ReadFull(random, salt); err != nil {
		return err
	}
	j.generation, j.salt = encoding().EncodeToString(generation), salt
	line, err := j.headerLine()
	if err != nil {
		return err
	}
	return j.install(line)
}

// headerLine is the journal's header, as its file's first line.
func (j *Journal[R]) headerLine() ([]byte, error) {
	return encodeLine(header{V: version, Gen: j.generation, Salt: encoding().EncodeToString(j.salt)})
}

// install puts data in place as the journal's whole file, and appends to it from then on: it writes the file beside
// the journal's name, syncs it and renames it over that name, so a crash at any point leaves the old file or the new
// one whole, never a mix. The caller holds the lock, or owns j alone.
func (j *Journal[R]) install(data []byte) error {
	file, err := j.files.OpenFile(j.temp, os.O_WRONLY|os.O_CREATE|os.O_TRUNC|os.O_APPEND, 0o600)
	if err != nil {
		return err
	}
	if _, err = file.Write(data); err == nil {
		err = file.Sync()
	}
	if err == nil {
		err = j.files.Rename(j.temp, j.path)
	}
	if err != nil {
		file.Close()
		j.files.Remove(j.temp)
		return err
	}
	j.closeFile()
	j.file, j.size, j.dirty = file, int64(len(data)), false
	if err := j.files.SyncDir(j.dir); err != nil {
		return fmt.Errorf("journal %s: the folder couldn't be synced after the file was renamed into it: %w", j.name,
			err)
	}
	return nil
}

// write appends lines, whole lines each ending with a newline, to the file and syncs them. What a failed write or
// sync left is cut off the file before anything else is written, and until it is, nothing is. The caller holds the
// lock.
func (j *Journal[R]) write(lines []byte) error {
	if j.dirty {
		if err := j.file.Truncate(j.size); err != nil {
			return err
		}
		j.dirty = false
	}
	_, err := j.file.Write(lines)
	if err == nil {
		err = j.file.Sync()
	}
	if err != nil {
		j.dirty = j.file.Truncate(j.size) != nil
		return err
	}
	j.size += int64(len(lines))
	return nil
}

// logf writes a line to the journal's log, when it has one.
func (j *Journal[R]) logf(format string, values ...any) {
	if j.log != nil {
		j.log(fmt.Sprintf(format, values...))
	}
}

// cut cuts file to size bytes and syncs it.
func cut(file File, size int64) error {
	if err := file.Truncate(size); err != nil {
		return err
	}
	return file.Sync()
}

// encodeLine is v as one line of JSON, ending with a newline, its text as it is: encoding/json's escapes for
// HTML aren't used.
func encodeLine(v any) ([]byte, error) {
	var line bytes.Buffer
	encoder := json.NewEncoder(&line)
	encoder.SetEscapeHTML(false)
	if err := encoder.Encode(v); err != nil {
		return nil, err
	}
	return line.Bytes(), nil
}

// isFileName reports whether name is a file's name in a folder: not empty, "." or "..", and with no slash, either
// way, and no NUL.
func isFileName(name string) bool {
	return name != "" && name != "." && name != ".." && !strings.ContainsAny(name, "/\\\x00")
}
