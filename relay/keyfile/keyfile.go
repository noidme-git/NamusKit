// Package keyfile reads the secrets an instance names with "#secret:name" (package config): a signing key, a pepper,
// a token, each in a file of its own. It's the one part of the relay that reads them, so every secret is read and
// checked the same way:
//
//	key, err := keyfile.Load(scope, settings.SigningKey)
//
// A key file is a regular file that only its owner may read or write: mode 0600, or 0400, with no bit for its group or
// others, none to run it, and no set-user-ID, set-group-ID or sticky bit. Load refuses any other mode, so a secret
// someone else may read is never used, and its operator learns so as the program starts. Load follows a symbolic link
// and checks the file it leads to, and opens the file without waiting, so a path that leads to a pipe is refused
// rather than holding the program up. It refuses an empty file, and one larger than 64 KiB, which holds no key.
//
// Load gives the file's bytes as they are, a last newline included: how they're written (raw, hex, base64) is for
// the caller to decode. A Key never prints them: fmt gives "keyfile.Key(redacted)" for it with every verb, also inside
// a struct that holds it, and encoding/json an empty object, so a key held in settings that are logged stays out of
// the log. No error of Load's holds the file's bytes: it names the file by its path, and says what's wrong.
//
// Level: organism.
package keyfile

import (
	"bytes"
	"fmt"
	"io"
	"io/fs"
	"os"
	"syscall"

	"github.com/noidme-git/NamusKit/relay/config"
)

// Error is a refusal of a key file's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrMode is a key file its group or others may read or write, or that may be run, or with a set-user-ID,
	// set-group-ID or sticky bit.
	ErrMode Error = "keyfile: a mode wider than its owner's reading and writing: give the file mode 0600"
	// ErrNotFile is a path that leads to something other than a regular file: a folder, a pipe or a device.
	ErrNotFile Error = "keyfile: not a regular file"
	// ErrEmpty is a key file with nothing in it.
	ErrEmpty Error = "keyfile: an empty file"
	// ErrSize is a key file larger than 64 KiB.
	ErrSize Error = "keyfile: a file larger than 64 KiB, which holds no key"
)

// largest is the most bytes a key file holds.
const largest = 64 << 10

// ownerOnly are the only permission bits a key file may have: its owner's reading and writing.
const ownerOnly fs.FileMode = 0o600

// Key is a secret's bytes, as its file holds them. It never prints them: see the package's documentation. The zero
// Key holds none.
type Key struct {
	// held gives the bytes. It's a function, so no reflection reaches them: fmt, printing a struct that holds a Key
	// in a field of its own, prints a function's address alone, with any verb.
	held func() []byte
}

// Bytes is a copy of the key's bytes, for the code that uses them. Never print or log it.
func (k Key) Bytes() []byte {
	if k.held == nil {
		return nil
	}
	return bytes.Clone(k.held())
}

// Format writes "keyfile.Key(redacted)" whatever the verb, so the key's bytes never print through fmt.
func (k Key) Format(f fmt.State, verb rune) {
	io.WriteString(f, "keyfile.Key(redacted)")
}

// Load reads the secret the instance's secrets name: the file that holds it must be one only its owner may read, as
// the package's documentation says. It returns config.UnknownSecret for a secret the instance doesn't name; ErrMode,
// ErrNotFile, ErrEmpty or ErrSize, after the file's path, for a file that isn't a key file; and the error opening or
// reading it, which names its path, such as one fs.ErrNotExist matches.
func Load(secrets config.Scope, secret config.Secret) (Key, error) {
	path, err := secrets.SecretPath(secret)
	if err != nil {
		return Key{}, err
	}
	file, err := os.OpenFile(path, os.O_RDONLY|syscall.O_NONBLOCK, 0)
	if err != nil {
		return Key{}, err
	}
	defer file.Close()
	info, err := file.Stat()
	if err != nil {
		return Key{}, err
	}
	mode := info.Mode()
	switch {
	case !mode.IsRegular():
		return Key{}, fmt.Errorf("%s: %w", path, ErrNotFile)
	case mode.Perm()&^ownerOnly != 0 || mode&(fs.ModeSetuid|fs.ModeSetgid|fs.ModeSticky) != 0:
		return Key{}, fmt.Errorf("%s has mode %04o: %w", path, mode.Perm(), ErrMode)
	case info.Size() > largest:
		return Key{}, fmt.Errorf("%s: %w", path, ErrSize)
	}
	data, err := io.ReadAll(io.LimitReader(file, largest+1))
	switch {
	case err != nil:
		return Key{}, err
	case len(data) > largest:
		return Key{}, fmt.Errorf("%s: %w", path, ErrSize)
	case len(data) == 0:
		return Key{}, fmt.Errorf("%s: %w", path, ErrEmpty)
	}
	return Key{held: func() []byte { return data }}, nil
}
