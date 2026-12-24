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
