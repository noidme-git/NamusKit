package sealed

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
)

// The folders inside the store's folder: each object's sealed bytes, and each online object's wrapped data key.
const (
	objectsFolder = "objects"
	keysFolder    = "keys"
)

// The index's name in the store's folder.
const indexName = "index"

// temporary ends the name of the file writeWhole writes beside a file's name, before it renames it into place.
const temporary = ".new"

// writeWhole puts data in place as the file name in dir, mode 0600: it writes the file beside the name, syncs it,
// renames it over the name and syncs the folder, so a crash leaves it whole or not there.
func writeWhole(dir, name string, data []byte) error {
	path := filepath.Join(dir, name)
	temp := path + temporary
	file, err := os.OpenFile(temp, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, 0o600)
	if err != nil {
		return err
	}
	_, err = file.Write(data)
	if err == nil {
		err = file.Sync()
	}
	if closeErr := file.Close(); err == nil {
		err = closeErr
	}
	if err == nil {
		err = os.Rename(temp, path)
	}
	if err != nil {
		os.Remove(temp)
		return err
	}
	return syncDir(dir)
}

// removeFile removes the file name in dir; one already gone is no error.
func removeFile(dir, name string) error {
	err := os.Remove(filepath.Join(dir, name))
	if errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	return err
}

// syncDir makes what the folder at dir lists, a file renamed into it or removed from it, last a crash.
func syncDir(dir string) error {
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

// makeFolder makes the folder name in dir, readable by its owner alone, unless it's there already, and refuses one
// its group or others may write, or a path in its place that isn't a folder (ErrFolder).
func makeFolder(dir, name string) (string, error) {
	path := filepath.Join(dir, name)
	if err := os.Mkdir(path, 0o700); err != nil && !errors.Is(err, fs.ErrExist) {
		return "", err
	}
	if err := checkFolder(path); err != nil {
		return "", err
	}
	return path, nil
}

// othersWrite are the permission bits that let a folder's group or others write in it.
const othersWrite fs.FileMode = 0o022

// checkFolder refuses a path that isn't a folder, or a folder its group or others may write (ErrFolder), naming the
// path. It follows a link, and checks the folder it leads to.
func checkFolder(path string) error {
	info, err := os.Stat(path)
	if err != nil {
		return err
	}
	if !info.IsDir() || info.Mode().Perm()&othersWrite != 0 {
		return fmt.Errorf("%s: %w", path, ErrFolder)
	}
	return nil
}

// checkIndexKept refuses a store's folder whose index isn't there while one of folders holds a file other than a
// temporary one a write left beside its name (ErrDamaged), naming that folder. The index is the one record of how
// long each object is kept and which are held, so the store mustn't start a new one over objects it doesn't name: a
// new index would name none of them, and Open would remove them all.
func checkIndexKept(dir string, folders ...string) error {
	_, err := os.Stat(filepath.Join(dir, indexName))
	if !errors.Is(err, fs.ErrNotExist) {
		return err
	}
	for _, folder := range folders {
		entries, err := os.ReadDir(folder)
		if err != nil {
			return err
		}
		for _, entry := range entries {
			if !strings.HasSuffix(entry.Name(), temporary) {
				return fmt.Errorf("sealed: %s holds files, and the index that names them is gone: %w", folder,
					ErrDamaged)
			}
		}
	}
	return nil
}
