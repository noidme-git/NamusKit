package testkit_test

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// seedFolder is the corpus folder of the fuzz test FuzzSample, from a test's folder.
var seedFolder = filepath.Join("testdata", "fuzz", "FuzzSample")

// seedFiles reads each seed file in seedFolder, by its name.
func seedFiles(t *testing.T) map[string]string {
	t.Helper()
	entries, err := os.ReadDir(seedFolder)
	if err != nil {
		t.Fatal(err)
	}
	files := map[string]string{}
	for _, entry := range entries {
		data, err := os.ReadFile(filepath.Join(seedFolder, entry.Name()))
		if err != nil {
			t.Fatal(err)
		}
		files[entry.Name()] = string(data)
	}
	return files
}

func TestCheckSeedsFailsForEachInputTheCorpusLacks(t *testing.T) {
	t.Chdir(t.TempDir())
	t.Setenv(testkit.SeedsWrite, "")
	r := &recorder{TB: t}
	testkit.CheckSeeds(r, "FuzzSample", []byte(`{"v":1}`), []byte("x"))
	if len(r.reported) != 2 {
		t.Fatalf("failed %d times, want twice: %q", len(r.reported), r.reported)
	}
	if !strings.Contains(r.reported[0], testkit.SeedsWrite) {
		t.Errorf("the failure %q doesn't say how to write the seed", r.reported[0])
	}
	if _, err := os.Stat(seedFolder); err == nil {
		t.Error("wrote seeds without being asked")
	}
}

func TestCheckSeedsReadsTheSeedsGoTestWrites(t *testing.T) {
	t.Chdir(t.TempDir())
	t.Setenv(testkit.SeedsWrite, "")
	// Two files as go test -fuzz writes them, one with escapes, and one with a CRLF line break and a raw string.
	if err := os.MkdirAll(seedFolder, 0o755); err != nil {
		t.Fatal(err)
	}
	for name, contents := range map[string]string{
		"first":  "go test fuzz v1\n[]byte(\"{\\\"v\\\":1,\\\"a\\\":\\\"\\x00\\\"}\")\n",
		"second": "go test fuzz v1\r\n[]byte(`plain`)\n",
	} {
		if err := os.WriteFile(filepath.Join(seedFolder, name), []byte(contents), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	r := &recorder{TB: t}
	testkit.CheckSeeds(r, "FuzzSample", []byte("{\"v\":1,\"a\":\"\x00\"}"), []byte("plain"))
	if len(r.reported) != 0 {
		t.Errorf("failed with seeds the corpus holds: %q", r.reported)
	}
}

func TestCheckSeedsFailsOnAFileThatIsntOneByteSlice(t *testing.T) {
	for _, contents := range []string{
		"go test fuzz v1\nstring(\"x\")\n",
		"go test fuzz v1\n[]byte(\"x\")\n[]byte(\"y\")\n",
		"go test fuzz v2\n[]byte(\"x\")\n",
		"go test fuzz v1\n[]byte(\"x\n",
		"",
	} {
		t.Run(fmt.Sprintf("%q", contents), func(t *testing.T) {
			t.Chdir(t.TempDir())
			if err := os.MkdirAll(seedFolder, 0o755); err != nil {
				t.Fatal(err)
			}
			if err := os.WriteFile(filepath.Join(seedFolder, "bad"), []byte(contents), 0o644); err != nil {
				t.Fatal(err)
			}
			r := &recorder{TB: t}
			testkit.CheckSeeds(r, "FuzzSample", []byte("x"))
			if len(r.reported) != 1 {
				t.Errorf("failed %d times, want once: %q", len(r.reported), r.reported)
			}
		})
	}
}

func TestCheckSeedsWritesTheSeedsTheCorpusLacksWhenAsked(t *testing.T) {
	t.Chdir(t.TempDir())
	t.Setenv(testkit.SeedsWrite, "1")
	r := &recorder{TB: t}
	testkit.CheckSeeds(r, "FuzzSample", []byte("a"), []byte("a"))
	if len(r.reported) != 0 {
		t.Fatalf("failed while writing: %q", r.reported)
	}
	// As go test -fuzz writes it: the version line, one []byte value, and a name from the SHA-256 of the contents.
	want := map[string]string{"a564d03307332bc8": "go test fuzz v1\n[]byte(\"a\")\n"}
	if got := seedFiles(t); len(got) != 1 || got["a564d03307332bc8"] != want["a564d03307332bc8"] {
		t.Errorf("wrote %q, want %q", got, want)
	}
	t.Setenv(testkit.SeedsWrite, "")
	testkit.CheckSeeds(r, "FuzzSample", []byte("a"))
	if len(r.reported) != 0 {
		t.Errorf("the seed written isn't read back: %q", r.reported)
	}
}

// TestASeedNeverHoldsAnAddressAsText: an IPv4 address in an input, such as the loopback one a unit table gives in
// pieces, isn't text in its seed, as no file of the tree may hold one outside the documentation ranges; the seed reads
// back as the input.
func TestASeedNeverHoldsAnAddressAsText(t *testing.T) {
	t.Chdir(t.TempDir())
	t.Setenv(testkit.SeedsWrite, "1")
	loopback := "127.0." + "0.1"
	inputs := [][]byte{[]byte("http://" + loopback + ":80/ and [::ffff:" + loopback + "]"), []byte("\x7f" + loopback)}
	r := &recorder{TB: t}
	testkit.CheckSeeds(r, "FuzzSample", inputs...)
	for name, contents := range seedFiles(t) {
		if strings.Contains(contents, loopback) {
			t.Errorf("the seed %s holds an address as text: %q", name, contents)
		}
	}
	t.Setenv(testkit.SeedsWrite, "")
	testkit.CheckSeeds(r, "FuzzSample", inputs...)
	if len(r.reported) != 0 {
		t.Errorf("the seeds written aren't read back as what they were: %q", r.reported)
	}
}

func TestASeedNeverHoldsAKeyBlockOrANostrSecretKeyAsText(t *testing.T) {
	t.Chdir(t.TempDir())
	t.Setenv(testkit.SeedsWrite, "1")
	block := "-----BEGIN " + "PRIVATE KEY-----\nAAAA\n------END " + "PRIVATE KEY------"
	secret := "NSEC1" + strings.Repeat("q", 58) + " nsec1" + strings.Repeat("p", 58)
	r := &recorder{TB: t}
	testkit.CheckSeeds(r, "FuzzSample", []byte(block), []byte(secret))
	if len(r.reported) != 0 {
		t.Fatalf("failed while writing: %q", r.reported)
	}
	// The patterns of the layout's names test, which no file of the tree may hold.
	keyBlock := regexp.MustCompile("-----BEGIN [A-Z0-9 ]*PRIVATE" + " KEY-----")
	nostrSecret := regexp.MustCompile(`(?i)\bnsec1[ac-hj-np-z02-9]{50,}`)
	for name, contents := range seedFiles(t) {
		if keyBlock.MatchString(contents) || nostrSecret.MatchString(contents) || strings.Contains(contents, "-----") {
			t.Errorf("the seed %s holds a key as text: %q", name, contents)
		}
	}
	t.Setenv(testkit.SeedsWrite, "")
	testkit.CheckSeeds(r, "FuzzSample", []byte(block), []byte(secret))
	if len(r.reported) != 0 {
		t.Errorf("the seeds written aren't read back as what they were: %q", r.reported)
	}
}

func TestCheckRefusalTakesNoRefusalAndOneWithinStrictsBounds(t *testing.T) {
	most := make(strict.Errors, strict.MaximumRefusals+1)
	for index := range most {
		most[index] = strict.Error{Path: "$.rules[" + fmt.Sprint(index) + "]", Problem: strict.UnknownKey}
	}
	most[strict.MaximumRefusals].Problem = strict.TooManyRefusals
	for _, err := range []error{
		nil,
		strict.Errors{{Path: "$.v", Problem: strict.MissingVersion}},
		fmt.Errorf("--profile: %w", strict.Errors{{Path: "$", Problem: strict.Syntax}}),
		most,
		// A reader that copies a nested reader's refusals keeps its TooManyRefusals, last.
		strict.Errors{{Path: "$.a", Problem: strict.UnknownKey}, {Path: "$.b", Problem: strict.TooManyRefusals}},
		strict.Errors{{Path: "$." + strings.Repeat("a", strict.LongestPath-2), Problem: strict.UnknownKey}},
	} {
		r := &recorder{TB: t}
		testkit.CheckRefusal(r, err)
		if len(r.reported) != 0 {
			t.Errorf("CheckRefusal(%v) failed: %q", err, r.reported)
		}
	}
}

func TestCheckRefusalFailsOnARefusalPastStrictsBounds(t *testing.T) {
	many := make(strict.Errors, strict.MaximumRefusals+2)
	for index := range many {
		many[index] = strict.Error{Path: "$.a", Problem: strict.UnknownKey}
	}
	full := make(strict.Errors, strict.MaximumRefusals+1)
	for index := range full {
		full[index] = strict.Error{Path: "$.a", Problem: strict.UnknownKey}
	}
	tests := []struct {
		name string
		err  error
	}{
		{"not a strict.Errors", fmt.Errorf("profile: unknown rule %q", "kinds")},
		{"no refusal", strict.Errors{}},
		{"more refusals than strict gives", many},
		{"as many as strict gives, without TooManyRefusals last", full},
		{"TooManyRefusals before the last", strict.Errors{{Path: "$.a", Problem: strict.TooManyRefusals},
			{Path: "$.b", Problem: strict.UnknownKey}}},
		{"a path past the longest", strict.Errors{{Path: "$." + strings.Repeat("a", strict.LongestPath),
			Problem: strict.UnknownKey}}},
		{"a path that isn't one", strict.Errors{{Path: "rules", Problem: strict.UnknownKey}}},
		{"a refusal that repeats a planted key", strict.Errors{{Path: "$." + string(testkit.PlantKeys([]byte("$KEY"))),
			Problem: strict.UnknownKey}}},
		{"one that repeats it in other words", fmt.Errorf("%s: %w", testkit.PlantKeys([]byte("$BEARER")),
			strict.Errors{{Path: "$", Problem: strict.Syntax}})},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			r := &recorder{TB: t}
			testkit.CheckRefusal(r, test.err)
			if len(r.reported) == 0 {
				t.Errorf("CheckRefusal(%v) passed", test.err)
			}
		})
	}
}

func TestPlantKeysPlantsKeysThatConfigRefuses(t *testing.T) {
	doc := testkit.PlantKeys([]byte(`{"a":"$KEY","b":"$NSEC","c":"$PEM","d":"$BEARER","e":"$KEYS and $"}`))
	if strings.Contains(string(doc), `"$KEY"`) || strings.Contains(string(doc), "$NSEC") {
		t.Fatalf("left a marker: %s", doc)
	}
	var read map[string]string
	err := strict.Decode(doc, &read, config.RefuseInlineKeys())
	want := strict.Errors{{Path: "$.a", Problem: config.InlineKey}, {Path: "$.b", Problem: config.InlineKey},
		{Path: "$.c", Problem: config.InlineKey}, {Path: "$.d", Problem: config.InlineKey},
		{Path: "$.e", Problem: config.InlineKey}}
	if got, isRefusals := err.(strict.Errors); !isRefusals || fmt.Sprint(got) != fmt.Sprint(want) {
		t.Errorf("config refuses the planted keys with %v, want %v", err, want)
	}
	if got := string(testkit.PlantKeys([]byte(`{"v":1}`))); got != `{"v":1}` {
		t.Errorf("changed a document with no marker: %s", got)
	}
}
