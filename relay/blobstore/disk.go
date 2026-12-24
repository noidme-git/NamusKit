package blobstore

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"hash"
	"io"
	"io/fs"
	"os"
	"strconv"
	"sync/atomic"
)

// uploads is the folder, in a Disk's, that holds the uploads not yet committed. A blob's folders are named by two
// hex digits each, so no blob is ever under it.
const uploads = ".uploads"

// Disk is a Store in a folder on a mounted volume. Each blob is a file named by its hash, two folders down, named
// by its hash's first two pairs of digits ("ab/cd/abcd…"), so no folder holds more than a share of the blobs. An
// upload is a file in the folder's uploads folder until Commit syncs it to the disk, renames it into place and syncs
// the folders it's in, so a crash at any point leaves the blob whole or not there; OpenDisk removes the uploads a
// server that stopped left behind. Every file is opened inside the folder (os.Root), so no name, link or folder in it
// leads outside.
//
// One process opens a folder at a time, as OpenDisk removes the uploads in it. The folder and its files are the
// owner's alone (modes 0700 and 0600).
type Disk struct {
	files folder
	count atomic.Uint64 // the uploads this Disk has made, which name their files
}

// OpenDisk opens the store in the folder dir, making it, and any folder it's in, with mode 0700 when there's none,
// and removes the uploads a server that stopped before it committed them left in it. It refuses with OpenFolder a
// folder that others than its owner may write to. Close the store when done.
func OpenDisk(dir string) (*Disk, error) {
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return nil, err
	}
	root, err := os.OpenRoot(dir)
	if err != nil {
		return nil, err
	}
	disk, err := openFolder(rootFolder{root})
	if err != nil {
		_ = root.Close()
		return nil, err
	}
	return disk, nil
}

// openFolder opens the store in files, as OpenDisk does.
func openFolder(files folder) (*Disk, error) {
	info, err := files.Stat(".")
	if err != nil {
		return nil, err
	}
	if info.Mode().Perm()&0o022 != 0 {
		return nil, OpenFolder
	}
	if err := files.Mkdir(uploads, 0o700); err != nil && !errors.Is(err, fs.ErrExist) {
		return nil, err
	}
	left, err := files.ReadDir(uploads)
	if err != nil {
		return nil, err
	}
	for _, entry := range left {
		if err := files.Remove(uploads + "/" + entry.Name()); err != nil && !errors.Is(err, fs.ErrNotExist) {
			return nil, err
		}
	}
	return &Disk{files: files}, nil
}

// Close closes the store's folder.
func (d *Disk) Close() error {
	return d.files.Close()
}

// Create begins a new blob, as Store says: a file in the uploads folder, which only this Disk's server writes.
func (d *Disk) Create() (Upload, error) {
	for {
		name := uploads + "/" + strconv.FormatUint(d.count.Add(1), 10)
		file, err := d.files.OpenFile(name, os.O_RDWR|os.O_CREATE|os.O_EXCL, 0o600)
		if errors.Is(err, fs.ErrExist) {
			continue // another Disk on the folder made it, as only a test does
		}
		if err != nil {
			return nil, err
		}
		return &diskUpload{disk: d, file: file, name: name, sum: sha256.New()}, nil
	}
}

// Open opens the blob whose hash is hash, as Store says.
func (d *Disk) Open(hash string) (io.ReadSeekCloser, error) {
	if err := checkHash(hash); err != nil {
		return nil, err
	}
	return d.files.OpenFile(path(hash), os.O_RDONLY, 0)
}

// Remove deletes the blob whose hash is hash, as Store says, and syncs its folder, so the deletion outlasts a crash.
func (d *Disk) Remove(hash string) error {
	if err := checkHash(hash); err != nil {
		return err
	}
	if err := d.files.Remove(path(hash)); errors.Is(err, fs.ErrNotExist) {
		return nil
	} else if err != nil {
		return err
	}
	return d.files.Sync(shard(hash))
}

// shard is the folder a blob's file is in: its hash's first two pairs of digits, folder in folder.
func shard(hash string) string {
	return hash[0:2] + "/" + hash[2:4]
}

// path is a blob's file, in its shard.
func path(hash string) string {
	return shard(hash) + "/" + hash
}

// diskUpload is an upload to a Disk: a file in its uploads folder, and the hash of the bytes written to it.
type diskUpload struct {
	disk  *Disk
	file  file
	name  string    // the file's path in the folder
	sum   hash.Hash // of the bytes the file took
	ended bool      // committed or discarded: the file is closed
}

// Write adds data at the file's end, and hashes as much of it as the file took.
func (u *diskUpload) Write(data []byte) (int, error) {
	if u.ended {
		return 0, fs.ErrClosed
	}
	n, err := u.file.Write(data)
	u.sum.Write(data[:max(n, 0)])
	return n, err
}

// ReadAt reads the bytes written so far.
func (u *diskUpload) ReadAt(data []byte, offset int64) (int, error) {
	if u.ended {
		return 0, fs.ErrClosed
	}
	return u.file.ReadAt(data, offset)
}

// Commit puts the bytes in place under hash, as Upload says: it syncs the file, makes the blob's folders, renames the
// file into place and syncs each folder whose list changed.
func (u *diskUpload) Commit(hash string) error {
	if err := checkHash(hash); err != nil {
		return err
	}
	if u.ended {
		return fs.ErrClosed
	}
	if hex.EncodeToString(u.sum.Sum(nil)) != hash {
		return NotItsHash
	}
	if err := u.file.Sync(); err != nil {
		return err
	}
	first, err := u.disk.mkdir(hash[0:2])
	if err != nil {
		return err
	}
	second, err := u.disk.mkdir(shard(hash))
	if err != nil {
		return err
	}
	if err := u.disk.files.Rename(u.name, path(hash)); err != nil {
		return err
	}
	u.ended = true
	err = u.disk.files.Sync(shard(hash))
	if second && err == nil {
		err = u.disk.files.Sync(hash[0:2])
	}
	if first && err == nil {
		err = u.disk.files.Sync(".")
	}
	return errors.Join(err, u.file.Close())
}

// mkdir makes the folder name, unless it's there, and reports whether it made it.
func (d *Disk) mkdir(name string) (bool, error) {
	err := d.files.Mkdir(name, 0o700)
	if errors.Is(err, fs.ErrExist) {
		return false, nil
	}
	return err == nil, err
}

// Discard drops the upload's file, unless Commit put it in place.
func (u *diskUpload) Discard() error {
	if u.ended {
		return nil
	}
	u.ended = true
	err := u.file.Close()
	if removeErr := u.disk.files.Remove(u.name); !errors.Is(removeErr, fs.ErrNotExist) {
		err = errors.Join(err, removeErr)
	}
	return err
}

// folder is where a Disk keeps its files: the folder it was opened on, through os.Root, so no name leads outside it;
// or, in a test, a stand-in that fails at a chosen step, as a full disk or a crash would. Names are paths in the
// folder, with slashes.
type folder interface {
	// OpenFile opens the file at name as os.OpenFile does, with its flags and its mode for a file it makes.
	OpenFile(name string, flag int, mode fs.FileMode) (file, error)
	// Mkdir makes the folder at name as os.Mkdir does.
	Mkdir(name string, mode fs.FileMode) error
	// Rename moves the file at from over the one at to, in one step, as os.Rename does.
	Rename(from, to string) error
	// Remove removes the file at name, as os.Remove does.
	Remove(name string) error
	// Stat describes the file or folder at name, as os.Stat does.
	Stat(name string) (fs.FileInfo, error)
	// ReadDir lists the folder at name, as os.ReadDir does.
	ReadDir(name string) ([]fs.DirEntry, error)
	// Sync makes what the folder at name lists, such as a file renamed into it, last a crash.
	Sync(name string) error
	// Close closes the folder.
	Close() error
}

// file is a file a Disk reads or writes.
type file interface {
	io.ReadWriteSeeker
	io.ReaderAt
	// Sync makes what was written to the file last a crash.
	Sync() error
	// Close closes the file.
	Close() error
}

// rootFolder is a folder through os.Root, so no name leads outside it.
type rootFolder struct {
	root *os.Root
}

func (f rootFolder) OpenFile(name string, flag int, mode fs.FileMode) (file, error) {
	opened, err := f.root.OpenFile(name, flag, mode)
	if err != nil {
		return nil, err
	}
	return opened, nil
}

func (f rootFolder) Mkdir(name string, mode fs.FileMode) error { return f.root.Mkdir(name, mode) }

func (f rootFolder) Rename(from, to string) error { return f.root.Rename(from, to) }

func (f rootFolder) Remove(name string) error { return f.root.Remove(name) }

func (f rootFolder) Stat(name string) (fs.FileInfo, error) { return f.root.Stat(name) }

func (f rootFolder) ReadDir(name string) ([]fs.DirEntry, error) {
	dir, err := f.root.Open(name)
	if err != nil {
		return nil, err
	}
	entries, err := dir.ReadDir(-1)
	return entries, errors.Join(err, dir.Close())
}

func (f rootFolder) Sync(name string) error {
	dir, err := f.root.Open(name)
	if err != nil {
		return err
	}
	return errors.Join(dir.Sync(), dir.Close())
}

func (f rootFolder) Close() error { return f.root.Close() }
