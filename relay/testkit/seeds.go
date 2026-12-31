package testkit

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// SeedsWrite is the environment variable that makes CheckSeeds write the seeds a fuzz test's corpus lacks, when it's
// set to 1, rather than fail.
const SeedsWrite = "RELAY_FUZZ_SEEDS_WRITE"

// seedVersion is the first line of a seed file, its encoding's version, as go test -fuzz writes it.
const seedVersion = "go test fuzz v1"

// seedFault is why a seed file can't be read.
type seedFault string

// Error renders the fault.
func (f seedFault) Error() string { return string(f) }

// notOneSeed is a seed file that isn't one []byte value, as go test -fuzz writes one.
const notOneSeed seedFault = "not one []byte value, as go test -fuzz writes one"

// CheckSeeds fails t for each of inputs that the seed corpus of the fuzz test named fuzz doesn't hold. The corpus is
// the files in testdata/fuzz/<fuzz> beside the tests of the package under test, which go test replays as that fuzz
// test's seeds and go test -fuzz starts from, each one []byte value as go test -fuzz writes it. A unit table calls it
// with each document it refuses, so the fuzz test's seeds hold them all, and a refusal added to the table fails until
// its seed is written. A file of the corpus that isn't one []byte value fails t too.
//
// With SeedsWrite set to 1, it writes each input the corpus doesn't hold instead, in a file named for the first 16 hex
// digits of its contents' SHA-256, as go test -fuzz names one. A run of five dashes, the 1 of "nsec1" and the last dot
// of an IPv4 address are written as hex escapes, so no seed holds a private key block, a Nostr secret key or an address
// as text a scanner finds, as no file of the tree may, and each reads back as the bytes it was.
func CheckSeeds(t testing.TB, fuzz string, inputs ...[]byte) {
	t.Helper()
	folder := filepath.Join("testdata", "fuzz", fuzz)
	held, err := readSeeds(folder)
	if err != nil {
		t.Errorf("reading the seeds of %s: %v", fuzz, err)
		return
	}
	for _, input := range inputs {
		switch {
		case held[string(input)]:
		case os.Getenv(SeedsWrite) == "1":
			if err := writeSeed(folder, input); err != nil {
				t.Errorf("writing a seed of %s: %v", fuzz, err)
				return
			}
			held[string(input)] = true
		default:
			t.Errorf("the seeds of %s don't hold %s: run the tests with %s=1 to write it", fuzz, shown(input),
				SeedsWrite)
		}
	}
}

// readSeeds reads the seeds the files in folder hold, by their bytes; none when there is no folder.
func readSeeds(folder string) (map[string]bool, error) {
	entries, err := os.ReadDir(folder)
	if errors.Is(err, fs.ErrNotExist) {
		return map[string]bool{}, nil
	}
	if err != nil {
		return nil, err
	}
	held := make(map[string]bool, len(entries))
	for _, entry := range entries {
		if entry.IsDir() {
			continue
		}
		data, err := os.ReadFile(filepath.Join(folder, entry.Name()))
		if err != nil {
			return nil, err
		}
		seed, err := parseSeed(data)
		if err != nil {
			return nil, fmt.Errorf("%s: %w", entry.Name(), err)
		}
		held[string(seed)] = true
	}
	return held, nil
}

// parseSeed reads a seed file's one []byte value: its version line, then []byte( and a Go string literal and ).
func parseSeed(data []byte) ([]byte, error) {
	version, rest, _ := strings.Cut(string(data), "\n")
	value := strings.TrimSpace(rest)
	literal, isBytes := strings.CutPrefix(value, "[]byte(")
	literal, isClosed := strings.CutSuffix(literal, ")")
	if strings.TrimSuffix(version, "\r") != seedVersion || !isBytes || !isClosed || strings.ContainsAny(value, "\r\n") {
		return nil, notOneSeed
	}
	text, err := strconv.Unquote(literal)
	if err != nil {
		return nil, notOneSeed
	}
	return []byte(text), nil
}

// writeSeed writes input as a seed in folder, in a file named for its contents' SHA-256.
func writeSeed(folder string, input []byte) error {
	contents := seedVersion + "\n[]byte(" + seedLiteral(input) + ")\n"
	if err := os.MkdirAll(folder, 0o755); err != nil {
		return err
	}
	sum := sha256.Sum256([]byte(contents))
	return os.WriteFile(filepath.Join(folder, hex.EncodeToString(sum[:8])), []byte(contents), 0o644)
}

// seedLiteral is input as a Go string literal, as strconv.Quote writes it, but with each run of five dashes, the 1 of
// each "nsec1" in any case, and the last dot of each four dotted numbers written as hex escapes. None is ever part of
// an escape strconv.Quote writes, so the literal reads back as input.
func seedLiteral(input []byte) string {
	literal := strings.ReplaceAll(strconv.Quote(string(input)), "-----", strings.Repeat(`\x2d`, 5))
	literal = regexp.MustCompile(`([0-9]+\.[0-9]+\.[0-9]+)\.([0-9])`).ReplaceAllString(literal, `$1\x2e$2`)
	var written strings.Builder
	for {
		at := indexASCIIFold(literal, "nsec1")
		if at < 0 {
			written.WriteString(literal)
			return written.String()
		}
		written.WriteString(literal[:at+len("nsec")])
		written.WriteString(`\x31`)
		literal = literal[at+len("nsec1"):]
	}
}

// indexASCIIFold is the index of the first word in text, in lower-case ASCII, with text's ASCII letters in either
// case; -1 for none.
func indexASCIIFold(text, word string) int {
	for at := 0; at+len(word) <= len(text); at++ {
		matches := true
		for index := range len(word) {
			c := text[at+index]
			if c >= 'A' && c <= 'Z' {
				c += 'a' - 'A'
			}
			if c != word[index] {
				matches = false
				break
			}
		}
		if matches {
			return at
		}
	}
	return -1
}

// shown is input as a failure names it: quoted, and cut short after 120 bytes.
func shown(input []byte) string {
	const longest = 120
	if len(input) > longest {
		return strconv.Quote(string(input[:longest])) + "…"
	}
	return strconv.Quote(string(input))
}

// CheckRefusal fails t unless err, what a strict reader gave for a document, is nil or a refusal within strict's
// bounds: it is, or wraps, a strict.Errors of one to strict.MaximumRefusals refusals, or of that many and then
// strict.TooManyRefusals, the one place that problem may stand, as one that copies a nested reader's refusals may give
// it sooner, last; each at a JSON path from "$" of at most strict.LongestPath bytes; and its text holds no key
// PlantKeys plants, in any case, since no refusal repeats a value.
func CheckRefusal(t testing.TB, err error) {
	t.Helper()
	if err == nil {
		return
	}
	refusals, isRefusals := errors.AsType[strict.Errors](err)
	if !isRefusals || len(refusals) == 0 {
		t.Errorf("a refusal that isn't a strict.Errors: %v", err)
		return
	}
	if len(refusals) > strict.MaximumRefusals+1 {
		t.Errorf("%d refusals, more than strict gives: %v", len(refusals), err)
	}
	last := len(refusals) - 1
	if len(refusals) == strict.MaximumRefusals+1 && refusals[last].Problem != strict.TooManyRefusals {
		t.Errorf("%d refusals without %q last: %v", len(refusals), strict.TooManyRefusals, err)
	}
	for index, refusal := range refusals {
		if refusal.Problem == strict.TooManyRefusals && index != last {
			t.Errorf("%q before the last refusal: %v", strict.TooManyRefusals, err)
		}
		if !strings.HasPrefix(refusal.Path, "$") || len(refusal.Path) > strict.LongestPath {
			t.Errorf("a refusal at a path of %d bytes that isn't a JSON path within strict's: %.80q…",
				len(refusal.Path), refusal.Path)
		}
	}
	text := strings.ToLower(err.Error())
	for _, planting := range plantings() {
		if strings.Contains(text, strings.ToLower(planting.key)) {
			t.Errorf("a refusal repeats the key %s planted", planting.marker)
		}
	}
}

// The keys PlantKeys plants: one of each shape config.RefuseInlineKeys refuses, none of them a key anyone holds. Each
// is written in pieces, so this file holds none of them whole.
const (
	plantedHex    = "0123456789abcdef0123456789abcdef" + "0123456789abcdef0123456789abcdef"
	plantedNsec   = "nsec1" + "qpzry9x8gf2tvdw0s3jn54khce6mua7l" + "qpzry9x8gf2tvdw0s3jn54kh"
	plantedPEM    = "-----BEGIN " + "PRIVATE KEY-----"
	plantedBearer = "Bearer " + "0123456789abcdefghij"
)

// planting is a key PlantKeys plants, and the marker it takes the place of.
type planting struct {
	marker, key string
}

// plantings are the keys PlantKeys plants, by their markers, no marker the start of another's.
func plantings() []planting {
	return []planting{{"$KEY", plantedHex}, {"$NSEC", plantedNsec}, {"$PEM", plantedPEM}, {"$BEARER", plantedBearer}}
}

// PlantKeys gives doc with each marker in it replaced by a key of a shape config.RefuseInlineKeys refuses: "$KEY" by a
// raw key's 64 hex digits, "$NSEC" by a Nostr secret key, "$PEM" by a private key block's first line, and "$BEARER"
// by an HTTP credential. A fuzz test of a reader that refuses inline keys plants them in the documents its seeds give,
// wherever a document may hold text, so CheckRefusal can tell that no refusal repeats one, and its seeds hold markers,
// not keys.
func PlantKeys(doc []byte) []byte {
	planted := string(doc)
	for _, p := range plantings() {
		planted = strings.ReplaceAll(planted, p.marker, p.key)
	}
	return []byte(planted)
}
