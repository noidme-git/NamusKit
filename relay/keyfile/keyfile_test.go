package keyfile_test

import (
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"testing"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// key is what the tests' key files hold: bytes no error, log or printout may hold, ending with a newline, which a
// key file keeps as it is.
var key = []byte("TEST-KEY-BYTES-0123456789abcdef\x00\xff\n")

// leaks reports whether text holds the key: as it is, in hex, in base64, or as the numbers of its bytes.
func leaks(text string) bool {
	for _, form := range []string{string(key[:16]), hex.EncodeToString(key[:16]), base64.StdEncoding.EncodeToString(
		key[:15]), strings.ToUpper(hex.EncodeToString(key[:16])), strings.Trim(fmt.Sprint(key[:8]), "[]")} {
		if strings.Contains(text, form) {
			return true
		}
	}
	return false
}

// named is the secret "#secret:" and name.
func named(t *testing.T, name string) config.Secret {
	t.Helper()
	var secret config.Secret
	if err := secret.UnmarshalText([]byte("#secret:" + name)); err != nil {
		t.Fatal(err)
	}
	return secret
}

// keyFile writes contents to a file named "key" in a new folder, with mode, and returns the instance's secrets,
// which name it "key".
func keyFile(t *testing.T, contents []byte, mode fs.FileMode) (config.Scope, string) {
	t.Helper()
	path := filepath.Join(testkit.TempDir(t, nil), "key")
	if err := os.WriteFile(path, contents, 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.Chmod(path, mode); err != nil {
		t.Fatal(err)
	}
	return config.Scope{Secrets: map[string]string{"key": path}}, path
}

func TestLoadReadsAFileOnlyItsOwnerMayRead(t *testing.T) {
	for _, mode := range []fs.FileMode{0o600, 0o400} {
		t.Run(fmt.Sprintf("%04o", mode), func(t *testing.T) {
			secrets, _ := keyFile(t, key, mode)
			got, err := keyfile.Load(secrets, named(t, "key"))
			if err != nil {
				t.Fatal(err)
			}
			if string(got.Bytes()) != string(key) {
				t.Errorf("loaded %d bytes that aren't the file's %d, want them as they are", len(got.Bytes()),
					len(key))
			}
		})
	}
}

func TestBytesIsACopy(t *testing.T) {
	secrets, _ := keyFile(t, key, 0o600)
	got, err := keyfile.Load(secrets, named(t, "key"))
	if err != nil {
		t.Fatal(err)
	}
	got.Bytes()[0] ^= 0xff
	if string(got.Bytes()) != string(key) {
		t.Error("changing what Bytes gave changed the key")
	}
}

func TestLoadRefuses(t *testing.T) {
	tests := []struct {
		name    string
		make    func(t *testing.T) (config.Scope, config.Secret)
		refusal error
	}{
		{"a file its group may read", modeOf(0o640), keyfile.ErrMode},
		{"a file anyone may read", modeOf(0o644), keyfile.ErrMode},
		{"a file others may write", modeOf(0o602), keyfile.ErrMode},
		{"a file its group may write", modeOf(0o620), keyfile.ErrMode},
		{"a file its owner may run", modeOf(0o700), keyfile.ErrMode},
		{"a link to a file anyone may read", func(t *testing.T) (config.Scope, config.Secret) {
			_, path := keyFile(t, key, 0o644)
			link := filepath.Join(t.TempDir(), "link")
			if err := os.Symlink(path, link); err != nil {
				t.Fatal(err)
			}
			return config.Scope{Secrets: map[string]string{"key": link}}, named(t, "key")
		}, keyfile.ErrMode},
		{"a pipe, which Load doesn't wait on", func(t *testing.T) (config.Scope, config.Secret) {
			pipe := filepath.Join(t.TempDir(), "key")
			if err := syscall.Mkfifo(pipe, 0o600); err != nil {
				t.Fatal(err)
			}
			return config.Scope{Secrets: map[string]string{"key": pipe}}, named(t, "key")
		}, keyfile.ErrNotFile},
		{"a folder", func(t *testing.T) (config.Scope, config.Secret) {
			folder := filepath.Join(t.TempDir(), "key")
			if err := os.Mkdir(folder, 0o700); err != nil {
				t.Fatal(err)
			}
			return config.Scope{Secrets: map[string]string{"key": folder}}, named(t, "key")
		}, keyfile.ErrNotFile},
		{"an empty file", func(t *testing.T) (config.Scope, config.Secret) {
			secrets, _ := keyFile(t, nil, 0o600)
			return secrets, named(t, "key")
		}, keyfile.ErrEmpty},
		{"a file larger than a key file is", func(t *testing.T) (config.Scope, config.Secret) {
			secrets, _ := keyFile(t, []byte(strings.Repeat(string(key), 64<<10/len(key)+1)), 0o600)
			return secrets, named(t, "key")
		}, keyfile.ErrSize},
		{"a secret the instance doesn't name", func(t *testing.T) (config.Scope, config.Secret) {
			secrets, _ := keyFile(t, key, 0o600)
			return secrets, named(t, "other")
		}, config.UnknownSecret},
		{"a file that isn't there", func(t *testing.T) (config.Scope, config.Secret) {
			secrets := config.Scope{Secrets: map[string]string{"key": filepath.Join(t.TempDir(), "key")}}
			return secrets, named(t, "key")
		}, fs.ErrNotExist},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			secrets, secret := test.make(t)
			got, err := keyfile.Load(secrets, secret)
			if !errors.Is(err, test.refusal) {
				t.Fatalf("got %v, want %v", err, test.refusal)
			}
			if len(got.Bytes()) != 0 {
				t.Errorf("gave %d bytes with the refusal, want none", len(got.Bytes()))
			}
			if text := fmt.Sprintf("%v %+v %#v %s %q", err, err, err, err, err); leaks(text) {
				t.Errorf("the refusal %q holds the key's bytes", text)
			}
		})
	}
}

// modeOf makes a key file with mode, and names it.
func modeOf(mode fs.FileMode) func(t *testing.T) (config.Scope, config.Secret) {
	return func(t *testing.T) (config.Scope, config.Secret) {
		secrets, _ := keyFile(t, key, mode)
		return secrets, named(t, "key")
	}
}

func TestAKeyNeverPrints(t *testing.T) {
	secrets, _ := keyFile(t, key, 0o600)
	got, err := keyfile.Load(secrets, named(t, "key"))
	if err != nil {
		t.Fatal(err)
	}
	holder := struct {
		Name string
		Key  keyfile.Key
		key  keyfile.Key // fmt prints an unexported field by reflection, not through its methods
	}{"settings", got, got}
	for _, verb := range []string{"%v", "%+v", "%#v", "%s", "%q", "%x", "%X", "%d", "%T"} {
		for name, value := range map[string]any{"the key": got, "a struct holding it": holder,
			"a pointer to it": &got} {
			if text := fmt.Sprintf(verb, value); leaks(text) {
				t.Errorf("%s printed with %s gives %q, which holds its bytes", name, verb, text)
			}
		}
	}
	encoded, err := json.Marshal(holder)
	if err != nil {
		t.Fatal(err)
	}
	if leaks(string(encoded)) {
		t.Errorf("a struct holding the key, as JSON, is %s, which holds its bytes", encoded)
	}
}

func TestHexBytesDecodesAKeyWrittenInHex(t *testing.T) {
	raw := []byte("0123456789abcdef0123456789ABCDEF") // 32 bytes, which hex writes as 64 digits
	digits := hex.EncodeToString(raw)
	for _, test := range []struct {
		name     string
		contents string
		want     []byte
	}{
		{"64 digits and a newline", digits + "\n", raw},
		{"64 digits", digits, raw},
		{"64 digits in upper case", strings.ToUpper(digits) + "\n", raw},
		{"63 digits", digits[:63] + "\n", nil},
		{"66 digits", digits + "ab\n", nil},
		{"a byte that isn't a hex digit", "zz" + digits[2:] + "\n", nil},
		{"two newlines", digits + "\n\n", nil},
		{"a line ended as on Windows", digits + "\r\n", nil},
		{"a space before", " " + digits + "\n", nil},
	} {
		t.Run(test.name, func(t *testing.T) {
			secrets, _ := keyFile(t, []byte(test.contents), 0o600)
			loaded, err := keyfile.Load(secrets, named(t, "key"))
			if err != nil {
				t.Fatal(err)
			}
			got, err := loaded.HexBytes(len(raw))
			if test.want == nil {
				if !errors.Is(err, keyfile.ErrHex) || got != nil {
					t.Errorf("gave %d bytes, %v; want none, ErrHex", len(got), err)
				}
				if err != nil && strings.Contains(err.Error(), digits[2:18]) {
					t.Errorf("the error quotes the file: %v", err)
				}
				return
			}
			if err != nil || string(got) != string(test.want) {
				t.Errorf("gave %d bytes, %v; want the key's %d", len(got), err, len(test.want))
			}
		})
	}
	if got, err := (keyfile.Key{}).HexBytes(32); !errors.Is(err, keyfile.ErrHex) || got != nil {
		t.Errorf("the zero Key gave %d bytes, %v; want none, ErrHex", len(got), err)
	}
}
