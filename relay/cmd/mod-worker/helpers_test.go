package main

import (
	"crypto/ed25519"
	"crypto/sha256"
	"crypto/x509"
	"encoding/hex"
	"encoding/pem"
	"io/fs"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
)

// start is when every test's clock starts.
var start = time.Date(2027, 1, 15, 9, 30, 0, 0, time.UTC)

// The seeds the tests' keys are worked out from, as nostrtest and contracttest work keys out, so the worker's
// mailboxes, read from key files, hold the keys of contracttest's mailboxes of the same seeds.
const (
	operatorSeed = "operator"
	reportSeed   = "report key"
)

// The names the tests give the worker's secrets, as an instance's secrets name them.
const (
	operatorSecret = "operator-key"
	reportSecret   = "report-key"
	auditSecret    = "audit-key"
	masterSecret   = "master-key"
	evidenceSecret = "evidence-key"
	// alertWebhookSecret names the file that holds the URL the clocks' alerts are posted to.
	alertWebhookSecret = "alert-webhook"
)

// placeholderWebhook is the URL the setting's alerts are posted to until a test points them at its own service: a
// loopback port nothing listens on, which no test that leaves it posts to.
const placeholderWebhook = "http://[::1]:9/alerts"

// keyFile is one of the worker's key files as a test writes it: the secret it's named by, and what it holds.
type keyFile struct {
	secret   string
	contents []byte
}

// testKeyFiles are the worker's five key files, made up for the tests: never a real key.
func testKeyFiles() []keyFile {
	return []keyFile{
		{operatorSecret, hexLine(nostrtest.SecretKey(operatorSeed))},
		{reportSecret, hexLine(nostrtest.SecretKey(reportSeed))},
		{auditSecret, auditPEM("audit")},
		{masterSecret, hexLine(sum("master"))},
		{evidenceSecret, hexLine(sum("evidence"))},
	}
}

// hexLine is key as a key file holds it: its bytes in hex, then a newline.
func hexLine(key []byte) []byte {
	return []byte(hex.EncodeToString(key) + "\n")
}

// sum is the SHA-256 of seed: 32 bytes a test takes for a key.
func sum(seed string) []byte {
	digest := sha256.Sum256([]byte(seed))
	return digest[:]
}

// auditPEM is the Ed25519 key seed works out, as an operator keeps the audit key: PKCS #8 in PEM.
func auditPEM(seed string) []byte {
	der, err := x509.MarshalPKCS8PrivateKey(ed25519.NewKeyFromSeed(sum(seed)))
	if err != nil {
		panic(err)
	}
	return pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der})
}

// writeKeyFiles writes files into dir, each with mode, unless modes gives its secret another, and returns the
// instance's secrets, each name mapped to its file's path.
func writeKeyFiles(t *testing.T, dir string, files []keyFile, modes map[string]fs.FileMode) map[string]string {
	t.Helper()
	secrets := map[string]string{}
	for _, file := range files {
		path := filepath.Join(dir, file.secret)
		if err := os.WriteFile(path, file.contents, 0o600); err != nil {
			t.Fatal(err)
		}
		if mode, given := modes[file.secret]; given {
			if err := os.Chmod(path, mode); err != nil {
				t.Fatal(err)
			}
		}
		secrets[file.secret] = path
	}
	return secrets
}

// secretNamed is the reference "#secret:" and name, as a profile writes it.
func secretNamed(t *testing.T, name string) config.Secret {
	t.Helper()
	var secret config.Secret
	if err := secret.UnmarshalText([]byte("#secret:" + name)); err != nil {
		t.Fatal(err)
	}
	return secret
}

// testKeyNames are the secrets the worker's keys are read from, as a profile names them.
func testKeyNames(t *testing.T) keyNames {
	t.Helper()
	return keyNames{
		Operator: secretNamed(t, operatorSecret),
		Report:   secretNamed(t, reportSecret),
		Audit:    secretNamed(t, auditSecret),
		Master:   secretNamed(t, masterSecret),
		Evidence: secretNamed(t, evidenceSecret),
	}
}
