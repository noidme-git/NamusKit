package backup

import (
	"bytes"

	"github.com/noidme-git/NamusKit/relay/keyfile"
)

// The package's internal seams, for its own tests alone.

// Seal seals plain as a backup named name, to the backup key whose public half key holds, as Make seals the archive
// it builds.
func Seal(key keyfile.Key, name string, plain []byte) ([]byte, error) {
	to, err := publicKey(key)
	if err != nil {
		return nil, err
	}
	var sealed bytes.Buffer
	s, err := newSealer(to, name, &sealed)
	if err != nil {
		return nil, err
	}
	if _, err := s.Write(plain); err != nil {
		return nil, err
	}
	if err := s.Close(); err != nil {
		return nil, err
	}
	return sealed.Bytes(), nil
}

// ChunkSize is how many bytes of the archive each sealed part holds, but the last.
const ChunkSize = chunkSize
