package backup

import (
	"context"
	"io"
)

// Target is where backups are kept, such as a folder or storage that speaks S3's protocol.
type Target interface {
	// Put keeps backup, read from its start, under name: ASCII letters, digits, ".", "_" and "-". It returns once
	// the target holds the whole backup, or an error, after which the target may hold none of it.
	Put(ctx context.Context, name string, backup io.ReadSeeker) error
}

// ErrName is a name that isn't a backup's: 1 to 128 ASCII letters, digits, ".", "_" and "-", not starting with ".",
// so a name is a file's in any folder and an object's in any storage, and never a path.
const ErrName Error = `backup: not a backup's name: 1 to 128 ASCII letters, digits, ".", "_" and "-", not starting with "."`

// longestName is the longest name a backup has.
const longestName = 128

// checkName refuses a name that isn't a backup's.
func checkName(name string) error {
	if name == "" || len(name) > longestName || name[0] == '.' {
		return ErrName
	}
	for _, c := range []byte(name) {
		if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '.' || c == '_' ||
			c == '-') {
			return ErrName
		}
	}
	return nil
}
