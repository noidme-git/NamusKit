package backup_test

import (
	"crypto/sha256"
	"encoding/hex"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/backup"
)

// The signing examples S3's API reference publishes for Signature Version 4 with the Authorization header
// ("Examples: Signature Calculations"): their key ID and secret, the documentation's own and no one's, their time and
// region, and each request with the signature the reference gives for it. THIRD-PARTY-NOTICES.md credits them.
const (
	exampleKeyID     = "AKIAIOSFODNN7EXAMPLE"
	exampleSecret    = "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY"
	exampleRegion    = "us-east-1"
	exampleHost      = "examplebucket.s3.amazonaws.com"
	emptyPayloadHash = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
)

func TestTheSignerGivesThePublishedSignatures(t *testing.T) {
	at := time.Date(2013, 5, 24, 0, 0, 0, 0, time.UTC)
	putPayload := sha256.Sum256([]byte("Welcome to Amazon S3."))
	if got := hex.EncodeToString(putPayload[:]); got !=
		"44ce7dd67c959e0d3524ffac1771dfbba87d2b6b4b4e99e42034a8b803f8b072" {
		t.Fatalf("the PUT example's payload hashes to %s, not the reference's", got)
	}
	for _, example := range []struct {
		name    string
		method  string
		path    string
		headers [][2]string
		payload string
		want    string
	}{
		{"GET Object", "GET", "/test.txt", [][2]string{
			{"host", exampleHost},
			{"range", "bytes=0-9"},
			{"x-amz-content-sha256", emptyPayloadHash},
			{"x-amz-date", "20130524T000000Z"},
		}, emptyPayloadHash,
			"AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request," +
				"SignedHeaders=host;range;x-amz-content-sha256;x-amz-date," +
				"Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41"},
		{"PUT Object", "PUT", "/test$file.text", [][2]string{
			{"date", "Fri, 24 May 2013 00:00:00 GMT"},
			{"host", exampleHost},
			{"x-amz-content-sha256", hex.EncodeToString(putPayload[:])},
			{"x-amz-date", "20130524T000000Z"},
			{"x-amz-storage-class", "REDUCED_REDUNDANCY"},
		}, hex.EncodeToString(putPayload[:]),
			"AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request," +
				"SignedHeaders=date;host;x-amz-content-sha256;x-amz-date;x-amz-storage-class," +
				"Signature=98ad721746da40c64f1a55b78f14c238d841ea1380cd77a1b5971af0ece108bd"},
	} {
		got := backup.Authorization(example.method, example.path, example.headers, example.payload, exampleKeyID,
			exampleSecret, exampleRegion, at)
		if got != example.want {
			t.Errorf("%s:\n got %s\nwant %s", example.name, got, example.want)
		}
	}
}
