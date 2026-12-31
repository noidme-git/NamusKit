package main

import (
	"crypto/rand"

	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/seal"
)

// localHolder is the holder of the member's key, made from its file's bytes, with the system's randomness for each
// signature: a key a command holds itself (package seal), which no method gives out.
func localHolder(key keyfile.Key) (seal.KeyHolder, error) {
	raw := key.Bytes()
	defer clear(raw)
	holder, err := seal.NewLocalHolder(raw, rand.Reader)
	if err != nil {
		return nil, err
	}
	return holder, nil
}
