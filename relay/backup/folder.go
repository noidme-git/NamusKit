package backup

import (
	"context"
	"io"
	"os"
	"path/filepath"

	"github.com/noidme-git/NamusKit/relay/journal"
)

// Folder keeps backups in a folder on this machine, such as a disk mounted for them: each in a file of its own,
// named for it, that only its owner may read or write.
type Folder struct {
	// Path is the folder's full path. It must be there already.
	Path string
}

// Put writes the backup beside its name, syncs it, and renames it into place, then syncs the folder, so the folder
// holds the whole backup under its name or, after a crash, nothing under it.
func (f Folder) Put(ctx context.Context, name string, backup io.ReadSeeker) error {
	if err := checkName(name); err != nil {
		return err
	}
	if err := ctx.Err(); err != nil {
		return err
	}
	if _, err := backup.Seek(0, io.SeekStart); err != nil {
		return err
	}
	temp, err := os.CreateTemp(f.Path, "."+name+".*.part")
	if err != nil {
		return err
	}
	_, err = io.Copy(temp, backup)
	if err == nil {
		err = temp.Sync()
	}
	if closeErr := temp.Close(); err == nil {
		err = closeErr
	}
	if err == nil {
		err = os.Rename(temp.Name(), filepath.Join(f.Path, name))
	}
	if err != nil {
		os.Remove(temp.Name())
		return err
	}
	return journal.SystemFiles().SyncDir(f.Path)
}
