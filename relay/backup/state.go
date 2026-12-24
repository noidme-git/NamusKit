package backup

import (
	"fmt"
	"io"
	"os"
	"path/filepath"
	"slices"
	"syscall"
)

// ErrState is a state file that isn't a regular file, such as a folder or a pipe. Its error names the file by its
// path.
const ErrState Error = "backup: a state file that isn't a regular file"

// filesFolder is the archive's folder of state files: each is under it by its full path.
const filesFolder = "files"

// checkFiles refuses state files not named by their full, clean paths, or named twice.
func checkFiles(files []string) error {
	for index, path := range files {
		switch {
		case !filepath.IsAbs(path) || filepath.Clean(path) != path:
			return fmt.Errorf("%w: state file %d isn't named by its full, clean path", ErrOptions, index+1)
		case slices.Contains(files[:index], path):
			return fmt.Errorf("%w: state file %d is named twice", ErrOptions, index+1)
		}
	}
	return nil
}

// copyState copies the state file at path to to, through one descriptor, as it stands while it's read. Each file the
// relay keeps its state in is written a whole line at a time and replaced whole by a rename, so the copy holds whole
// lines and, at worst, a last line a write in progress cut short, which the file's own reader drops as it drops what
// a crash cuts short. It opens the file without waiting, so a path that leads to a pipe is refused rather than
// holding the backup up.
func copyState(path string, to io.Writer) error {
	file, err := os.OpenFile(path, os.O_RDONLY|syscall.O_NONBLOCK, 0)
	if err != nil {
		return err
	}
	defer file.Close()
	info, err := file.Stat()
	if err != nil {
		return err
	}
	if !info.Mode().IsRegular() {
		return fmt.Errorf("%s: %w", path, ErrState)
	}
	_, err = io.Copy(to, file)
	return err
}
