package layout

import (
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"
)

// The notices rules. THIRD-PARTY-NOTICES.md, at the repository's root, names every module go.mod requires, under
// one heading, at the version go.mod requires and with its licence, each once, on a bullet of its own:
//
//	- [golang.org/x/text](https://pkg.go.dev/golang.org/x/text) v0.45.0, under the 3-clause BSD licence (…): …
//
// and names no module go.mod doesn't require, so the notices never fall behind go.mod or run ahead of it.
//
// They also name what others published that the module's test data holds. The README of a testdata folder gives each
// such file a section, headed by the file's name, whose first link outside the repository is where the file comes
// from, named by what it links: "[github.com/owner/repo](https://…)". The notices have a section that links the file
// and names that source. A section with no such link is about the module's own data, and needs no notice. And every
// file under relay/ the notices link is there, so a notice never outlives its file.

// The rules the notices can break, as their problems name them.
const (
	ruleNoNotice      = "a module the notices don't name"
	ruleNoticeVersion = "a notice for another version"
	ruleNoticeLicence = "a notice without its licence"
	ruleStaleNotice   = "a notice for a module go.mod doesn't require"
	ruleNoticeTwice   = "a module the notices name more than once"
	ruleNoDataNotice  = "test data from elsewhere the notices don't name with its source"
	ruleNoticeNoFile  = "a notice for a file that isn't there"
	noticesFile       = "THIRD-PARTY-NOTICES.md"
	goModulesHeading  = "### Go modules of the relay parts"
)

// moduleNotice is one bullet under the Go modules heading: the module it names, the version, whether it names a
// licence, and its line in the file.
type moduleNotice struct {
	module, version string
	hasLicence      bool
	line            int
}

// moduleNotices reads the bullets under the Go modules heading, up to the next heading. A bullet that wraps carries
// on in indented lines, which are joined to it. A bullet reads "[module](link) version, under the … licence".
func moduleNotices(notices string) []moduleNotice {
	pattern := regexp.MustCompile(`^- \[([^\]]+)\]\([^)]*\) ([^ ,]+)(, under the [^,:;]*licence)?`)
	var found []moduleNotice
	var bullet strings.Builder
	start, inSection := 0, false
	flush := func() {
		if bullet.Len() > 0 {
			if parts := pattern.FindStringSubmatch(bullet.String()); parts != nil {
				found = append(found, moduleNotice{parts[1], parts[2], parts[3] != "", start})
			}
			bullet.Reset()
		}
	}
	for index, line := range strings.Split(notices, "\n") {
		switch {
		case strings.HasPrefix(line, "#"):
			flush()
			inSection = strings.TrimSpace(line) == goModulesHeading
		case !inSection:
		case strings.HasPrefix(line, "- ["):
			flush()
			bullet.WriteString(line)
			start = index + 1
		case bullet.Len() > 0 && strings.HasPrefix(line, "  "):
			bullet.WriteString(" " + strings.TrimSpace(line))
		default:
			flush()
		}
	}
	flush()
	return found
}

// noticeProblems checks the notices against go.mod: each module it requires named once, at its version, with its
// licence, and no other module named. A module's first bullet is the one checked against go.mod; each later bullet
// for it is a problem of its own, so a stale copy can't sit beside the right one.
func noticeProblems(goMod, notices string) []problem {
	var problems []problem
	found := moduleNotices(notices)
	required := requirements(goMod)
	for _, r := range required {
		index := slices.IndexFunc(found, func(n moduleNotice) bool { return n.module == r.module })
		if index < 0 {
			problems = append(problems, problem{noticesFile, ruleNoNotice, r.module})
			continue
		}
		at := noticesFile + ":" + strconv.Itoa(found[index].line)
		if found[index].version != r.version {
			problems = append(problems, problem{at, ruleNoticeVersion, r.module + " " + found[index].version})
		}
		if !found[index].hasLicence {
			problems = append(problems, problem{at, ruleNoticeLicence, r.module})
		}
	}
	for index, n := range found {
		at := noticesFile + ":" + strconv.Itoa(n.line)
		switch {
		case !slices.ContainsFunc(required, func(r requirement) bool { return r.module == n.module }):
			problems = append(problems, problem{at, ruleStaleNotice, n.module})
		case slices.ContainsFunc(found[:index], func(earlier moduleNotice) bool { return earlier.module == n.module }):
			problems = append(problems, problem{at, ruleNoticeTwice, n.module})
		}
	}
	return problems
}

// dataSource is what a testdata folder's README says comes from elsewhere: the file, by its path from the
// repository's root, or the folder with a slash when the section isn't headed by a file's name; and its source.
type dataSource struct {
	file, source string
}

// headedSection is a heading's text and the text under it, up to the next heading of any level.
type headedSection struct {
	heading, text string
}

// headedSections splits a document at its headings. A # inside a fenced block isn't one.
func headedSections(text string) []headedSection {
	var sections []headedSection
	fenced := false
	for line := range strings.Lines(text) {
		if strings.HasPrefix(strings.TrimSpace(line), "```") {
			fenced = !fenced
		}
		if level := headingLevel(line); level > 0 && !fenced {
			sections = append(sections, headedSection{heading: strings.TrimSpace(line[level:])})
		} else if len(sections) > 0 {
			sections[len(sections)-1].text += line
		}
	}
	return sections
}

// dataSources reads the README of a testdata folder, given by its path from the repository's root.
func dataSources(folder, readme string) []dataSource {
	link := regexp.MustCompile(`\[([^\]]+)\]\(https?://[^)]*\)`)
	var sources []dataSource
	for _, section := range headedSections(readme) {
		found := link.FindStringSubmatch(section.text)
		if found == nil {
			continue
		}
		file := folder + "/"
		if name := strings.Trim(section.heading, "`"); !strings.Contains(name, " ") {
			file += name
		}
		sources = append(sources, dataSource{file, found[1]})
	}
	return sources
}

// dataNoticeProblems checks that one section of the notices links each file and names its source.
func dataNoticeProblems(notices string, sources []dataSource) []problem {
	sections := headedSections(notices)
	var problems []problem
	for _, s := range sources {
		link := "](" + s.file
		if !strings.HasSuffix(s.file, "/") {
			link += ")"
		}
		if !slices.ContainsFunc(sections, func(section headedSection) bool {
			return strings.Contains(section.text, link) && strings.Contains(section.text, s.source)
		}) {
			problems = append(problems, problem{noticesFile, ruleNoDataNotice, s.file + " from " + s.source})
		}
	}
	return problems
}

// linkedFiles lists the files under relay/ a document links, by their paths from the repository's root.
func linkedFiles(text string) []string {
	var files []string
	for _, found := range regexp.MustCompile(`\]\((relay/[^)#]+)`).FindAllStringSubmatch(text, -1) {
		files = append(files, found[1])
	}
	return files
}

func TestNoticeRules(t *testing.T) {
	const goMod = "module " + modulePath + "\n\ngo " + goVersion + "\n\nrequire example.com/text v1.2.0\n"
	const intro = "# Third-party notices\n\n## Packages fetched\n\n- [a Swift package](https://example.com/a), " +
		"under the MIT licence.\n\n" + goModulesHeading + "\n\nThe modules go.mod requires.\n\n"
	tests := []struct {
		name    string
		goMod   string
		notices string
		want    []problem
	}{
		{"named", goMod, intro + "- [example.com/text](https://example.com/text) v1.2.0, under the 3-clause BSD " +
			"licence (its authors): its norm package.\n", nil},
		{"named on a bullet that wraps", goMod, intro + "- [example.com/text](https://example.com/text) v1.2.0, " +
			"under the 3-clause\n  BSD licence (its authors).\n", nil},
		{"nothing required, nothing named", "module " + modulePath + "\n\ngo " + goVersion + "\n", intro, nil},
		{"not named", goMod, intro, []problem{{noticesFile, ruleNoNotice, "example.com/text"}}},
		{"named only outside the heading", goMod, "## Packages fetched\n\n- [example.com/text](https://example.com/" +
			"text) v1.2.0, under the MIT licence.\n\n" + goModulesHeading + "\n",
			[]problem{{noticesFile, ruleNoNotice, "example.com/text"}}},
		{"another version", goMod, intro + "- [example.com/text](https://example.com/text) v1.1.0, under the ISC " +
			"licence.\n", []problem{{noticesFile + ":11", ruleNoticeVersion, "example.com/text v1.1.0"}}},
		{"no licence", goMod, intro + "- [example.com/text](https://example.com/text) v1.2.0, for folding.\n",
			[]problem{{noticesFile + ":11", ruleNoticeLicence, "example.com/text"}}},
		{"a module go.mod doesn't require", goMod, intro + "- [example.com/text](https://example.com/text) v1.2.0, " +
			"under the ISC licence.\n- [example.com/gone](https://example.com/gone) v0.1.0, under the ISC licence.\n",
			[]problem{{noticesFile + ":12", ruleStaleNotice, "example.com/gone"}}},
		{"named twice, the second time at a version go.mod no longer requires", goMod, intro + "- [example.com/text]" +
			"(https://example.com/text) v1.2.0, under the ISC licence.\n- [example.com/text](https://example.com/text) " +
			"v1.1.0, under the ISC licence.\n", []problem{{noticesFile + ":12", ruleNoticeTwice, "example.com/text"}}},
		{"the next heading ends the list", goMod, intro + "- [example.com/text](https://example.com/text) v1.2.0, " +
			"under the ISC licence.\n\n## Data\n\n- [example.com/gone](https://example.com/gone) v0.1.0, under the " +
			"ISC licence.\n", nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got := sortedProblems(noticeProblems(test.goMod, test.notices))
			if want := sortedProblems(test.want); !slices.Equal(got, want) {
				t.Errorf("got %v\nwant %v", got, want)
			}
		})
	}
}

func TestNotices(t *testing.T) {
	goMod, err := readFile("go.mod")
	if err != nil {
		t.Fatal(err)
	}
	notices, err := readFile("../" + noticesFile)
	if err != nil {
		t.Fatal(err)
	}
	for _, p := range noticeProblems(goMod, notices) {
		t.Error(p)
	}
}

func TestDataNoticeRules(t *testing.T) {
	const readme = "# Test data\n\n## cases.csv\n\nPublished cases, from\n[github.com/a/cases](https://github.com/a/" +
		"cases/blob/main/cases.csv), by [a person](https://example.com).\n\n## own.json\n\nThis module's own, as " +
		"[the layout](../README.md) says.\n"
	sources := dataSources("relay/x/testdata", readme)
	if want := []dataSource{{"relay/x/testdata/cases.csv", "github.com/a/cases"}}; !slices.Equal(sources, want) {
		t.Fatalf("got the sources %v, want %v", sources, want)
	}
	folder := dataSources("relay/x/testdata", "# Published cases\n\nFrom [github.com/a/cases]"+
		"(https://github.com/a/cases).\n")
	if want := []dataSource{{"relay/x/testdata/", "github.com/a/cases"}}; !slices.Equal(folder, want) {
		t.Fatalf("got the folder's sources %v, want %v", folder, want)
	}
	missing := []problem{{noticesFile, ruleNoDataNotice, "relay/x/testdata/cases.csv from github.com/a/cases"}}
	const file, source = "[`cases.csv`](relay/x/testdata/cases.csv)", "[github.com/a/cases](https://github.com/a/cases)"
	tests := []struct {
		name    string
		notices string
		want    []problem
	}{
		{"named", "# Notices\n\n### Cases\n\n" + file + " is from " + source + ".\n", nil},
		{"not named", "# Notices\n", missing},
		{"named without its source", "### Cases\n\n" + file + "\n", missing},
		{"its source named in another section", "### Cases\n\n" + file + "\n\n### Others\n\n" + source + "\n", missing},
		{"another file whose name starts the same", "### Cases\n\n[more](relay/x/testdata/cases.csv.more) is from " +
			source + "\n", missing},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := dataNoticeProblems(test.notices, sources); !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", got, test.want)
			}
		})
	}
	beside := "### Cases\n\n" + file + " is from " + source + "\n"
	if got := dataNoticeProblems(beside, folder); len(got) > 0 {
		t.Errorf("a folder's source, named beside one of its files: got %v, want none", got)
	}
}

func TestDataNotices(t *testing.T) {
	notices, err := readFile("../" + noticesFile)
	if err != nil {
		t.Fatal(err)
	}
	var sources []dataSource
	err = filepath.WalkDir(moduleRoot, func(file string, entry fs.DirEntry, err error) error {
		folder := filepath.Dir(file)
		if err != nil || entry.Name() != "README.md" || filepath.Base(folder) != "testdata" {
			return err
		}
		text, err := os.ReadFile(file)
		if err != nil {
			return err
		}
		relative, err := filepath.Rel(moduleRoot, folder)
		if err != nil {
			return err
		}
		sources = append(sources, dataSources("relay/"+filepath.ToSlash(relative), string(text))...)
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if len(sources) == 0 {
		t.Error("no testdata README names a source, so nothing was checked")
	}
	for _, p := range dataNoticeProblems(notices, sources) {
		t.Error(p)
	}
	for _, file := range linkedFiles(notices) {
		if _, err := os.Stat(filepath.Join(moduleRoot, "..", filepath.FromSlash(file))); err != nil {
			t.Error(problem{noticesFile, ruleNoticeNoFile, file})
		}
	}
}
