package backup_test

import (
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/backup"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// FuzzNewS3 reads any key file as storage's credentials and holds NewS3 to what it promises: ErrCredentials for a
// file it refuses, which says nothing of the file; and, for one it takes, a target that never prints the file's
// secret, as it is or in hex, whatever the verb. Its seeds hold every credentials file a unit table reads.
func FuzzNewS3(f *testing.F) {
	const link = "https://storage.example.org/bucket"
	path := filepath.Join(f.TempDir(), "credentials")
	var secret config.Secret
	if err := secret.UnmarshalText([]byte("#secret:credentials")); err != nil {
		f.Fatal(err)
	}
	scope := config.Scope{Secrets: map[string]string{"credentials": path}}
	testkit.CheckSeeds(f, f.Name(), []byte(`{"region":"r","access_key_id":"K","secret_access_key":"s"}`))
	f.Fuzz(func(t *testing.T, file []byte) {
		if err := os.WriteFile(path, file, 0o600); err != nil {
			t.Fatal(err)
		}
		key, err := keyfile.Load(scope, secret)
		if err != nil {
			return
		}
		var held struct {
			Secret string `json:"secret_access_key"`
		}
		_ = json.Unmarshal(file, &held)
		shows := func(text string) bool {
			return len(held.Secret) >= 8 && !strings.Contains(link, held.Secret) &&
				(strings.Contains(text, held.Secret) || strings.Contains(text, hex.EncodeToString([]byte(held.Secret))))
		}
		storage, err := backup.NewS3(link, key, http.DefaultClient, time.Now)
		if err != nil {
			if !errors.Is(err, backup.ErrCredentials) || shows(err.Error()) {
				t.Errorf("refused the credentials with %v", err)
			}
			return
		}
		for _, format := range []string{"%v", "%+v", "%#v", "%s", "%q", "%x"} {
			for _, value := range []any{storage, *storage, struct{ S *backup.S3 }{storage}} {
				if text := fmt.Sprintf(format, value); shows(text) {
					t.Errorf("%s prints the secret: %s", format, text)
				}
			}
		}
	})
}
