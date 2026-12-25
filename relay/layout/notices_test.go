package layout

import (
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

// The rules the notices can break, as their problems name them.
const (
	ruleNoNotice      = "a module the notices don't name"
	ruleNoticeVersion = "a notice for another version"
	ruleNoticeLicence = "a notice without its licence"
	ruleStaleNotice   = "a notice for a module go.mod doesn't require"
	ruleNoticeTwice   = "a module the notices name more than once"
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
