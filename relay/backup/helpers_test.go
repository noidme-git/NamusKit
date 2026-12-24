package backup_test

import (
	"crypto/ecdh"
	"crypto/rand"
	"encoding/hex"
	"os"
	"path/filepath"
	"testing"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/keyfile"
)

// keyPair makes a backup key in the test, writes each half to a file only its owner may read, as 64 hex digits and
// a newline, and loads both through keyfile, as a program does: the public half for making backups, the private
// half for opening them.
func keyPair(t *testing.T) (public, private keyfile.Key) {
	t.Helper()
	key, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	return keyFile(t, hex.EncodeToString(key.PublicKey().Bytes())+"\n"),
		keyFile(t, hex.EncodeToString(key.Bytes())+"\n")
}

// keyFile writes text to a key file only its owner may read, and loads it through keyfile.
func keyFile(t *testing.T, text string) keyfile.Key {
	t.Helper()
	path := filepath.Join(t.TempDir(), "key")
	if err := os.WriteFile(path, []byte(text), 0o600); err != nil {
		t.Fatal(err)
	}
	var secret config.Secret
	if err := secret.UnmarshalText([]byte("#secret:key")); err != nil {
		t.Fatal(err)
	}
	key, err := keyfile.Load(config.Scope{Secrets: map[string]string{"key": path}}, secret)
	if err != nil {
		t.Fatal(err)
	}
	return key
}
