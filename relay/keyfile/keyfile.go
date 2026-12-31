// Package keyfile reads the secrets an instance names with "#secret:name" (package config): a signing key, a pepper,
// a token, each in a file of its own. It's the one part of the relay that reads them, so every secret is read and
// checked the same way:
//
//	key, err := keyfile.Load(scope, settings.SigningKey)
//
// A command its operator gives a key file's path, by a flag, reads the file with LoadFile, which Load reads with too,
// so either way a key file is read alike:
//
//	key, err := keyfile.LoadFile(keyPath)
//
// A key file is a regular file that only its owner may read or write: mode 0600, or 0400, with no bit for its group or
// others, none to run it, and no set-user-ID, set-group-ID or sticky bit. A load refuses any other mode, so a secret
// someone else may read is never used, and its operator learns so as the program starts. It follows a symbolic link
// and checks the file it leads to, and opens the file without waiting, so a path that leads to a pipe is refused
// rather than holding the program up. It refuses an empty file, and one larger than 64 KiB, which holds no key.
//
// A load gives the file's bytes as they are, a last newline included: how they're written (raw, hex, base64) is for
// the caller to decode. A key written in hex, as most key files are, decodes with HexBytes:
//
//	raw, err := key.HexBytes(32) // a key file of 64 hex digits and a newline
//
// A Key never prints them: fmt gives "keyfile.Key(redacted)" for it with every verb, also inside a struct that holds
// it, and encoding/json an empty object, so a key held in settings that are logged stays out of the log. No error of
// a load's or HexBytes' holds the file's bytes: a load's names the file by its path, and says what's wrong.
//
// Level: organism.
package keyfile

import (
	"bytes"
	"encoding/hex"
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
	// ErrHex is a key file that doesn't hold a key of the size asked for written in hex: twice as many hex digits as
	// the key has bytes, and a newline or none.
	ErrHex Error = "keyfile: not a key of the size asked for, written as hex digits and a newline"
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

// HexBytes decodes a key written in hex: size bytes, as twice as many hex digits, in either case, and a newline or
// none. It returns ErrHex for anything else, the zero Key included, and never quotes the file. Clear what it gives
// once done with it.
func (k Key) HexBytes(size int) ([]byte, error) {
	held := k.Bytes()
	defer clear(held)
	digits := bytes.TrimSuffix(held, []byte("\n"))
	if size <= 0 || len(digits) != hex.EncodedLen(size) {
		return nil, ErrHex
	}
	raw := make([]byte, size)
	if _, err := hex.Decode(raw, digits); err != nil {
		clear(raw)
		return nil, ErrHex
	}
	return raw, nil
}

// Format writes "keyfile.Key(redacted)" whatever the verb, so the key's bytes never print through fmt.
func (k Key) Format(f fmt.State, verb rune) {
	io.WriteString(f, "keyfile.Key(redacted)")
}

// Load reads the secret the instance's secrets name, with LoadFile: the file that holds it must be one only its owner
// may read, as the package's documentation says. It returns config.UnknownSecret for a secret the instance doesn't
// name, and LoadFile's errors for a file it does.
func Load(secrets config.Scope, secret config.Secret) (Key, error) {
	path, err := secrets.SecretPath(secret)
	if err != nil {
		return Key{}, err
	}
	return LoadFile(path)
}

// LoadFile reads the key file at path: one only its owner may read, as the package's documentation says. It returns
// ErrMode, ErrNotFile, ErrEmpty or ErrSize, after the file's path, for a file that isn't a key file; and the error
// opening or reading it, which names its path, such as one fs.ErrNotExist matches.
func LoadFile(path string) (Key, error) {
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
