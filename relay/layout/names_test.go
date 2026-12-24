package layout

import (
	"bufio"
	"bytes"
	"errors"
	"fmt"
	"io/fs"
	"net/netip"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/testkit"
)

// The names rules. The public tree names no app, host or brand: the test reads a word list from the file the
// RELAY_NAMES_FILE environment variable names, which is kept outside the public tree so the tree doesn't carry the
// list, and fails on any of its words, in any case, in a file's path or contents under relay/ or relay-vectors/,
// outside the module's own path, which every import holds. Without the list it says so and checks the rest. Either
// way it fails on what no public tree should hold: a private key block, a Nostr secret key, a path into someone's
// home folder, and an IPv4 address outside the ranges kept for documentation (192.0.2.0/24, 198.51.100.0/24 and
// 203.0.113.0/24, RFC 5737). A problem says where, and which entry of the list, but never what it found, so a run's
// output doesn't spread a secret or the list.

// The rules a file can break, as their problems name them.
const (
	ruleListedName = "a name on the names list"
	rulePrivateKey = "a private key block"
	ruleSecretKey  = "a Nostr secret key"
	ruleHomeFolder = "a path into a home folder"
	ruleAddress    = "an IPv4 address outside the documentation ranges"
)

// The environment variable that names the names list's file.
const namesListVariable = "RELAY_NAMES_FILE"

// scannedRoots are the folders the names test reads, from this package's folder: the module, and the vectors the
// kit makes for it, beside it at the repository's root.
func scannedRoots() []string {
	return []string{moduleRoot, filepath.Join(moduleRoot, "..", "relay-vectors")}
}

// readNamesList reads a names list: one word or phrase a line, in any case; blank lines and lines starting with #
// are skipped. A list with no words is an error, so a wrong path to an empty file can't pass.
func readNamesList(file string) ([]string, error) {
	data, err := os.ReadFile(file)
	if err != nil {
		return nil, err
	}
	var words []string
	for line := range strings.Lines(string(data)) {
		if word := strings.TrimSpace(line); word != "" && !strings.HasPrefix(word, "#") {
			words = append(words, strings.ToLower(word))
		}
	}
	if len(words) == 0 {
		return nil, errors.New("the names list has no words")
	}
	return words, nil
}

// secretPattern is a rule found by a pattern in a file's lines.
type secretPattern struct {
	rule  string
	match *regexp.Regexp
}

// scanner finds what a file breaks: its patterns are compiled once for a whole scan.
type scanner struct {
	words         []string // the names list's words, in lower case
	secrets       []secretPattern
	numbers       *regexp.Regexp
	documentation []netip.Prefix
}

// newScanner makes a scanner for a names list's words. Each pattern is written so that its own source doesn't
// match it.
func newScanner(words []string) scanner {
	return scanner{
		words: words,
		secrets: []secretPattern{
			{rulePrivateKey, regexp.MustCompile("-----BEGIN [A-Z0-9 ]*PRIVATE" + " KEY-----")},
			{ruleSecretKey, regexp.MustCompile(`(?i)\bnsec1[ac-hj-np-z02-9]{50,}`)},
			{ruleHomeFolder, regexp.MustCompile(`(?:/Users|/home)/[A-Za-z0-9._-]+|[A-Za-z]:\\Users\\[A-Za-z0-9._ -]+`)},
		},
		numbers: regexp.MustCompile(`[0-9]+(?:\.[0-9]+)+`),
		documentation: []netip.Prefix{
			netip.MustParsePrefix("192.0.2.0/24"),
			netip.MustParsePrefix("198.51.100.0/24"),
			netip.MustParsePrefix("203.0.113.0/24"),
		},
	}
}

// isWordByte reports whether a byte can be part of a word or a dotted run around a number.
func isWordByte(c byte) bool {
	return c == '_' || c == '.' || c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9'
}

// hasPublicAddress reports whether a line holds an IPv4 address outside the documentation ranges: four dotted
// numbers, not part of a longer dotted run or a word such as a version (v1.2.3.4).
func (s scanner) hasPublicAddress(line string) bool {
	for _, at := range s.numbers.FindAllStringIndex(line, -1) {
		start, end := at[0], at[1]
		if start > 0 && isWordByte(line[start-1]) || end < len(line) && isWordByte(line[end]) && line[end] != '.' {
			continue
		}
		address, err := netip.ParseAddr(line[start:end])
		if err != nil || !address.Is4() {
			continue
		}
		if !slices.ContainsFunc(s.documentation, func(p netip.Prefix) bool { return p.Contains(address) }) {
			return true
		}
	}
	return false
}

// withoutModulePath lowers text's case and takes the module's own path out of it wherever the path stands alone
// ("\"…/relay/nostr\"", "pkg.go.dev/…/relay."), so a list word the path holds, such as the account the module is
// published under, counts only outside it. A longer path that only holds it stays: one that carries on a host before
// it ("x…", "www.…") or a path element after it ("…/relayx"). A NUL takes the path's place, which no list word holds,
// so no word forms from the text on either side of it.
func withoutModulePath(text string) string {
	lower, own := strings.ToLower(text), strings.ToLower(modulePath)
	var kept strings.Builder
	for start := 0; ; {
		at := strings.Index(lower[start:], own)
		if at < 0 {
			kept.WriteString(lower[start:])
			return kept.String()
		}
		at += start
		end := at + len(own)
		kept.WriteString(lower[start:at])
		if at > 0 && (lower[at-1] == '.' || isPathElementByte(lower[at-1])) ||
			end < len(lower) && isPathElementByte(lower[end]) {
			kept.WriteString(own)
		} else {
			kept.WriteByte(0)
		}
		start = end
	}
}

// isPathElementByte reports whether a byte, in lower case, carries on a host name or a path element beside the
// module's path.
func isPathElementByte(c byte) bool {
	return c == '-' || c == '_' || c == '~' || c >= 'a' && c <= 'z' || c >= '0' && c <= '9'
}

// fileProblems checks one file, by its path under the scanned folder's parent and its contents. The module's own
// path, in either, isn't matched against the list.
func (s scanner) fileProblems(name string, contents []byte) []problem {
	var problems []problem
	lowerName := withoutModulePath(name)
	for index, word := range s.words {
		if strings.Contains(lowerName, word) {
			problems = append(problems, problem{name, ruleListedName, "entry " + strconv.Itoa(index+1) + ", in the path"})
		}
	}
	lines := bufio.NewScanner(bytes.NewReader(contents))
	lines.Buffer(nil, len(contents)+1)
	for number := 1; lines.Scan(); number++ {
		line := lines.Text()
		at := fmt.Sprintf("%s:%d", name, number)
		lower := withoutModulePath(line)
		for index, word := range s.words {
			if strings.Contains(lower, word) {
				problems = append(problems, problem{at, ruleListedName, "entry " + strconv.Itoa(index+1)})
			}
		}
		for _, secret := range s.secrets {
			if secret.match.MatchString(line) {
				problems = append(problems, problem{at, secret.rule, ""})
			}
		}
		if s.hasPublicAddress(line) {
			problems = append(problems, problem{at, ruleAddress, ""})
		}
	}
	return problems
}

// nameProblems checks every file under each root that exists, text or binary, named by its path from the root's
// parent (relay/…, relay-vectors/…).
func nameProblems(roots []string, words []string) ([]problem, error) {
	var problems []problem
	scan := newScanner(words)
	for _, root := range roots {
		absolute, err := filepath.Abs(root)
		if err != nil {
			return nil, err
		}
		if _, err := os.Stat(absolute); errors.Is(err, fs.ErrNotExist) {
			continue
		}
		err = filepath.WalkDir(absolute, func(file string, entry fs.DirEntry, err error) error {
			if err != nil || !entry.Type().IsRegular() {
				return err
			}
			relative, err := filepath.Rel(filepath.Dir(absolute), file)
			if err != nil {
				return err
			}
			contents, err := os.ReadFile(file)
			if err != nil {
				return err
			}
			problems = append(problems, scan.fileProblems(filepath.ToSlash(relative), contents)...)
			return nil
		})
		if err != nil {
			return nil, err
		}
	}
	return problems, nil
}

func TestNameRules(t *testing.T) {
	nostrSecret := "nsec1" + strings.Repeat("q", 58)
	// The account the module is published under: a word a names list may hold, read from the module's path so
	// this file holds it only there.
	account := strings.ToLower(strings.Split(modulePath, "/")[1])
	tests := []struct {
		name     string
		file     string
		contents string
		words    []string
		want     []problem
	}{
		{"a clean file", "relay/clean.go", "documentation addresses 192.0.2.7, 198.51.100.1 and 203.0.113.255.\n" +
			"versions 1.26.3, v1.2.3.4 and 1.2.3.4.5; the word nsec1; /homepage and /Users alone\n", []string{"sampleapp"},
			nil},
		{"a private key block", "relay/key.pem", "-----BEGIN " + "EC PRIVATE KEY-----\n", nil,
			[]problem{{"relay/key.pem:1", rulePrivateKey, ""}}},
		{"an OpenSSH private key block", "relay/id", "\n-----BEGIN " + "OPENSSH PRIVATE KEY-----\n", nil,
			[]problem{{"relay/id:2", rulePrivateKey, ""}}},
		{"a Nostr secret key", "relay/a.go", "key = \"" + nostrSecret + "\"\n", nil,
			[]problem{{"relay/a.go:1", ruleSecretKey, ""}}},
		{"a Nostr secret key in capitals", "relay/a.txt", strings.ToUpper(nostrSecret), nil,
			[]problem{{"relay/a.txt:1", ruleSecretKey, ""}}},
		{"a home folder on a Mac", "relay/a.md", "see /Users" + "/someone/notes", nil,
			[]problem{{"relay/a.md:1", ruleHomeFolder, ""}}},
		{"a home folder on Linux", "relay/a.md", "see /home" + "/someone/notes", nil,
			[]problem{{"relay/a.md:1", ruleHomeFolder, ""}}},
		{"a home folder on Windows", "relay/a.md", "see C:" + `\Users\someone`, nil,
			[]problem{{"relay/a.md:1", ruleHomeFolder, ""}}},
		{"an address", "relay/a.json", `{"listen":"10.` + `0.0.1:7777"}`, nil,
			[]problem{{"relay/a.json:1", ruleAddress, ""}}},
		{"the loopback address, at a sentence's end", "relay/a.md", "it listens on 127.0." + "0.1.", nil,
			[]problem{{"relay/a.md:1", ruleAddress, ""}}},
		{"a listed word, in any case", "relay/a.go", "package a\n\n// SampleApp's relay\n", []string{"x", "sampleapp"},
			[]problem{{"relay/a.go:3", ruleListedName, "entry 2"}}},
		{"a listed word in a path", "relay/sampleapp/a.go", "package a\n", []string{"sampleapp"},
			[]problem{{"relay/sampleapp/a.go", ruleListedName, "entry 1, in the path"}}},
		{"a listed word in the vectors", "relay-vectors/area.json", `{"v":1,"name":"sampleapp"}`,
			[]string{"sampleapp"}, []problem{{"relay-vectors/area.json:1", ruleListedName, "entry 1"}}},
		{"a listed word the module's own path holds, which counts only outside it", "relay/a.go",
			"import \"" + modulePath + "/testkit\"\n// see https://pkg.go.dev/" + strings.ToUpper(modulePath) + ".\n" +
				"// " + modulePath + "x is another module\n// ask " + account + "\n// sample " + modulePath + " app\n" +
				"// x" + modulePath + " is another host\n// www." + modulePath + " too\n" +
				"// (" + modulePath + ") and `" + modulePath + "/fold`\n",
			[]string{account, "sample app"}, []problem{
				{"relay/a.go:3", ruleListedName, "entry 1"},
				{"relay/a.go:4", ruleListedName, "entry 1"},
				{"relay/a.go:6", ruleListedName, "entry 1"},
				{"relay/a.go:7", ruleListedName, "entry 1"},
			}},
		{"a listed word the module's own path holds, in a file's path", "relay/testdata/" + modulePath + "/a.txt",
			"a fixture\n", []string{account}, nil},
		{"a listed word in a longer path that only ends with the module's own", "relay/testdata/x" + modulePath +
			"/a.txt", "a fixture\n", []string{account},
			[]problem{{"relay/testdata/x" + modulePath + "/a.txt", ruleListedName, "entry 1, in the path"}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			root := testkit.TempDir(t, map[string]string{test.file: test.contents})
			roots := []string{filepath.Join(root, "relay"), filepath.Join(root, "relay-vectors")}
			got, err := nameProblems(roots, test.words)
			if err != nil {
				t.Fatal(err)
			}
			if !slices.Equal(got, test.want) {
				t.Errorf("got %v\nwant %v", got, test.want)
			}
		})
	}
}

func TestNamesList(t *testing.T) {
	list := testkit.TempDir(t, map[string]string{"names": "# app names\n\n  SampleApp \nsample.example\n",
		"empty": "# only a comment\n"})
	words, err := readNamesList(filepath.Join(list, "names"))
	if err != nil || !slices.Equal(words, []string{"sampleapp", "sample.example"}) {
		t.Errorf("got %v, %v", words, err)
	}
	if _, err := readNamesList(filepath.Join(list, "empty")); err == nil {
		t.Error("took a list with no words")
	}
}

func TestNames(t *testing.T) {
	var words []string
	if file := os.Getenv(namesListVariable); file == "" {
		t.Logf("%s is unset, so the tree was checked without the names list", namesListVariable)
	} else {
		var err error
		if words, err = readNamesList(file); err != nil {
			t.Fatalf("%s: %v", namesListVariable, err)
		}
	}
	problems, err := nameProblems(scannedRoots(), words)
	if err != nil {
		t.Fatal(err)
	}
	for _, p := range problems {
		t.Error(p)
	}
}
