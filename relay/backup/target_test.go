package backup_test

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/backup"
	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// The target tests' backup: its name and some bytes that stand for it.
const backupName = "20261224T020000Z.backup"

func sealedBytes() []byte {
	return bytes.Repeat([]byte("sealed backup bytes "), 1000)
}

func TestAFolderKeepsABackupWhole(t *testing.T) {
	folder := t.TempDir()
	if err := (backup.Folder{Path: folder}).Put(context.Background(), backupName,
		bytes.NewReader(sealedBytes())); err != nil {
		t.Fatal(err)
	}
	entries, err := os.ReadDir(folder)
	if err != nil {
		t.Fatal(err)
	}
	if len(entries) != 1 || entries[0].Name() != backupName {
		t.Fatalf("the folder holds %v, want the backup alone", entries)
	}
	kept, err := os.ReadFile(filepath.Join(folder, backupName))
	if err != nil {
		t.Fatal(err)
	}
	info, err := os.Stat(filepath.Join(folder, backupName))
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(kept, sealedBytes()) || info.Mode().Perm() != 0o600 {
		t.Errorf("the folder kept %d bytes with mode %04o, want the backup's %d with mode 0600", len(kept),
			info.Mode().Perm(), len(sealedBytes()))
	}
}

func TestTargetsRefuseANameThatIsntABackupsName(t *testing.T) {
	folder := t.TempDir()
	server := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		t.Error("a request reached the storage for a name it refuses")
	}))
	defer server.Close()
	storage, err := backup.NewS3(server.URL+"/bucket", credentials(t), server.Client(), time.Now)
	if err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{"", ".", "..", "../up", "a/b", `a\b`, ".hidden", "a b", "a\x00b",
		strings.Repeat("a", 129)} {
		for target, put := range map[string]backup.Target{"folder": backup.Folder{Path: folder}, "S3": storage} {
			if err := put.Put(context.Background(), name, bytes.NewReader(nil)); !errors.Is(err, backup.ErrName) {
				t.Errorf("%s, name %q: %v, want ErrName", target, name, err)
			}
		}
	}
	if entries, _ := os.ReadDir(folder); len(entries) != 0 {
		t.Errorf("the folder holds %d files after refusals", len(entries))
	}
}

// credentials is a credentials file for storage that speaks S3's protocol, made up for the tests. FuzzNewS3's seeds
// hold it.
func credentials(t *testing.T) keyfile.Key {
	t.Helper()
	file := `{"region":"region-1","access_key_id":"TESTKEYID","secret_access_key":"test/secret+key"}` + "\n"
	testkit.CheckSeeds(t, "FuzzNewS3", []byte(file))
	return keyFile(t, file)
}

// received is a request the fake storage received.
type received struct {
	method, path, host string
	header             http.Header
	body               []byte
}

// fakeStorage is storage that speaks S3's protocol for the tests: it records each request, and answers with status.
func fakeStorage(t *testing.T, status int, answer string) (*httptest.Server, func() []received) {
	t.Helper()
	var lock sync.Mutex
	var requests []received
	server := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, err := io.ReadAll(r.Body)
		if err != nil {
			t.Error(err)
		}
		lock.Lock()
		requests = append(requests, received{r.Method, r.URL.EscapedPath(), r.Host, r.Header.Clone(), body})
		lock.Unlock()
		w.WriteHeader(status)
		io.WriteString(w, answer)
	}))
	t.Cleanup(server.Close)
	return server, func() []received {
		lock.Lock()
		defer lock.Unlock()
		return append([]received(nil), requests...)
	}
}

func TestS3StorageGetsTheBackupSigned(t *testing.T) {
	server, requests := fakeStorage(t, http.StatusOK, "")
	at := time.Date(2026, 12, 24, 2, 0, 5, 0, time.UTC)
	storage, err := backup.NewS3(server.URL+"/bucket/relay-one/", credentials(t), server.Client(),
		func() time.Time { return at })
	if err != nil {
		t.Fatal(err)
	}
	if err := storage.Put(context.Background(), backupName, bytes.NewReader(sealedBytes())); err != nil {
		t.Fatal(err)
	}
	got := requests()
	if len(got) != 1 {
		t.Fatalf("the storage got %d requests, want one", len(got))
	}
	r := got[0]
	sum := sha256.Sum256(sealedBytes())
	payload := hex.EncodeToString(sum[:])
	if r.method != http.MethodPut || r.path != "/bucket/relay-one/"+backupName || !bytes.Equal(r.body, sealedBytes()) {
		t.Errorf("got %s %s with %d bytes, want PUT /bucket/relay-one/%s with the backup's %d", r.method, r.path,
			len(r.body), backupName, len(sealedBytes()))
	}
	if r.header.Get("X-Amz-Content-Sha256") != payload || r.header.Get("X-Amz-Date") != "20261224T020005Z" {
		t.Errorf("x-amz-content-sha256 %q and x-amz-date %q, want the body's hash and the clock's time",
			r.header.Get("X-Amz-Content-Sha256"), r.header.Get("X-Amz-Date"))
	}
	// What was signed is what was sent: the signature over the request as the storage received it.
	want := backup.Authorization(http.MethodPut, "/bucket/relay-one/"+backupName, [][2]string{
		{"host", r.host}, {"x-amz-content-sha256", payload}, {"x-amz-date", "20261224T020005Z"},
	}, payload, "TESTKEYID", "test/secret+key", "region-1", at)
	if r.header.Get("Authorization") != want {
		t.Errorf("Authorization\n %s\nwant\n %s", r.header.Get("Authorization"), want)
	}
}

func TestStorageThatRefusesTheBackupIsAnError(t *testing.T) {
	for _, status := range []int{http.StatusForbidden, http.StatusInternalServerError, http.StatusMovedPermanently} {
		server, _ := fakeStorage(t, status,
			"<Error><Code>SignatureDoesNotMatch</Code><StringToSign>plinth</StringToSign></Error>")
		storage, err := backup.NewS3(server.URL+"/bucket", credentials(t), server.Client(), time.Now)
		if err != nil {
			t.Fatal(err)
		}
		err = storage.Put(context.Background(), backupName, bytes.NewReader(sealedBytes()))
		if !errors.Is(err, backup.ErrStorage) || strings.Contains(err.Error(), "plinth") {
			t.Errorf("status %d: %v, want ErrStorage, without the storage's answer", status, err)
		}
	}
}

func TestS3StorageIsRefusedWithoutHTTPSOrCredentials(t *testing.T) {
	for _, test := range []struct {
		name, link, credentials string
		want                    error
	}{
		{"plain http", "http://storage.example.org/bucket", "", backup.ErrOptions},
		{"a password in the link", "https://user:pass@storage.example.org/bucket", "", backup.ErrOptions},
		{"a query", "https://storage.example.org/bucket?x=1", "", backup.ErrOptions},
		{"no host", "https:///bucket", "", backup.ErrOptions},
		{"credentials that aren't JSON", "https://storage.example.org/bucket", "region-1 TESTKEYID secret",
			backup.ErrCredentials},
		{"no secret", "https://storage.example.org/bucket", `{"region":"region-1","access_key_id":"TESTKEYID"}`,
			backup.ErrCredentials},
		{"a region that breaks the scope", "https://storage.example.org/bucket",
			`{"region":"a/b","access_key_id":"TESTKEYID","secret_access_key":"s"}`, backup.ErrCredentials},
		{"another key", "https://storage.example.org/bucket",
			`{"region":"r","access_key_id":"K","secret_access_key":"s","session":"t"}`, backup.ErrCredentials},
	} {
		key := credentials(t)
		if test.credentials != "" {
			testkit.CheckSeeds(t, "FuzzNewS3", []byte(test.credentials))
			key = keyFile(t, test.credentials)
		}
		if _, err := backup.NewS3(test.link, key, http.DefaultClient, time.Now); !errors.Is(err, test.want) {
			t.Errorf("%s: %v, want %v", test.name, err, test.want)
		}
	}
}

func TestS3StorageNeverPrintsItsSecret(t *testing.T) {
	storage, err := backup.NewS3("https://storage.example.org/bucket", credentials(t), http.DefaultClient, time.Now)
	if err != nil {
		t.Fatal(err)
	}
	for _, format := range []string{"%v", "%+v", "%#v", "%s", "%q", "%x"} {
		for _, value := range []any{storage, *storage, struct{ S *backup.S3 }{storage}} {
			if text := fmt.Sprintf(format, value); strings.Contains(text, "test/secret+key") ||
				strings.Contains(text, hex.EncodeToString([]byte("test/secret+key"))) {
				t.Errorf("%s prints the secret: %s", format, text)
			}
		}
	}
}
