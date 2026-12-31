package blob_test

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"io"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// SHA-256 digests of known messages, from FIPS 180-2's examples and the digests everyone quotes.
const (
	digestOfNothing = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
	digestOfA       = "ca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb"
	digestOfABC     = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
	digestOfTwo     = "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
)

func TestHasher(t *testing.T) {
	tests := []struct {
		name   string
		pieces []string
		want   string
	}{
		{"nothing", nil, digestOfNothing},
		{"abc", []string{"abc"}, digestOfABC},
		{"FIPS 180-2's two-block message, in two writes",
			[]string{"abcdbcdecdefdefgefghfghighijhijk", "ijkljklmklmnlmnomnopnopq"}, digestOfTwo},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			var file bytes.Buffer
			hasher := blob.NewHasher(&file)
			for _, piece := range tc.pieces {
				if n, err := hasher.Write([]byte(piece)); n != len(piece) || err != nil {
					t.Fatalf("Write = %d, %v", n, err)
				}
			}
			whole := strings.Join(tc.pieces, "")
			if file.String() != whole {
				t.Fatalf("the writer behind got %q; want %q", file.String(), whole)
			}
			if got := hasher.Digest().String(); got != tc.want {
				t.Fatalf("Digest = %s; want %s", got, tc.want)
			}
			if hasher.Size() != int64(len(whole)) {
				t.Fatalf("Size = %d; want %d", hasher.Size(), len(whole))
			}
		})
	}
}

// oneByteWriter takes at most one byte a write, as a full disk might, and says so.
type oneByteWriter struct{ got []byte }

func (w *oneByteWriter) Write(p []byte) (int, error) {
	if len(p) == 0 {
		return 0, nil
	}
	w.got = append(w.got, p[0])
	if len(p) > 1 {
		return 1, io.ErrShortWrite
	}
	return 1, nil
}

func TestHasherHashesOnlyWhatTheWriterTook(t *testing.T) {
	short := &oneByteWriter{}
	hasher := blob.NewHasher(short)
	if n, err := hasher.Write([]byte("abc")); n != 1 || !errors.Is(err, io.ErrShortWrite) {
		t.Fatalf("Write = %d, %v; want the writer's 1, io.ErrShortWrite", n, err)
	}
	if got := hasher.Digest().String(); got != digestOfA || hasher.Size() != 1 {
		t.Fatalf("Digest = %s, Size = %d; want the digest of the one byte taken, %s", got, hasher.Size(), digestOfA)
	}
}

func TestHasherWhileAcceptReads(t *testing.T) {
	photo := jpegOf(t, 64, 48)
	testkit.CheckSeeds(t, "FuzzAccept", photo)
	var file bytes.Buffer
	hasher := blob.NewHasher(&file)
	if _, err := jpegOnly().Accept(io.TeeReader(bytes.NewReader(photo), hasher)); err != nil {
		t.Fatal(err)
	}
	want := sha256.Sum256(photo)
	if !bytes.Equal(file.Bytes(), photo) || hasher.Digest().String() != hex.EncodeToString(want[:]) {
		t.Fatal("the hasher didn't see every byte Accept read")
	}
}

func TestParseDigest(t *testing.T) {
	tests := []struct {
		name string
		text string
		ok   bool
	}{
		{"64 lowercase hexadecimal digits", digestOfABC, true},
		{"in capitals", strings.ToUpper(digestOfABC), false},
		{"a digit short", digestOfABC[1:], false},
		{"a digit over", digestOfABC + "0", false},
		{"a letter that isn't hexadecimal", "g" + digestOfABC[1:], false},
		{"nothing", "", false},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseDigest", []byte(tc.text))
			got, err := blob.ParseDigest(tc.text)
			if !tc.ok {
				if !errors.Is(err, blob.BadDigest) {
					t.Fatalf("ParseDigest = %v; want BadDigest", err)
				}
				return
			}
			if err != nil || got.String() != tc.text {
				t.Fatalf("ParseDigest = %s, %v", got, err)
			}
		})
	}
}

func TestClaimsCheck(t *testing.T) {
	abc, err := blob.ParseDigest(digestOfABC)
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		name   string
		claims blob.Claims
		want   error
	}{
		{"the auth names the blob", blob.Claims{Auth: []string{digestOfABC}}, nil},
		{"one of the auth's x tags names the blob", blob.Claims{Auth: []string{digestOfNothing, digestOfABC}}, nil},
		{"the auth names another blob", blob.Claims{Auth: []string{digestOfNothing}}, blob.AuthMismatch},
		{"the auth names no blob", blob.Claims{}, blob.AuthMismatch},
		{"the auth names the blob in capitals", blob.Claims{Auth: []string{strings.ToUpper(digestOfABC)}},
			blob.AuthMismatch},
		{"the auth and the header name the blob", blob.Claims{Auth: []string{digestOfABC}, Header: digestOfABC}, nil},
		{"the header names another blob", blob.Claims{Auth: []string{digestOfABC}, Header: digestOfNothing},
			blob.HeaderMismatch},
		{"the header in capitals", blob.Claims{Auth: []string{digestOfABC}, Header: strings.ToUpper(digestOfABC)},
			blob.HeaderMismatch},
		{"the header a digit short", blob.Claims{Auth: []string{digestOfABC}, Header: digestOfABC[1:]},
			blob.HeaderMismatch},
		{"the auth names another blob and the header this one", blob.Claims{Auth: []string{digestOfNothing},
			Header: digestOfABC}, blob.AuthMismatch},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			if err := tc.claims.Check(abc); !errors.Is(err, tc.want) || (tc.want == nil) != (err == nil) {
				t.Fatalf("Check = %v; want %v", err, tc.want)
			}
		})
	}
}
