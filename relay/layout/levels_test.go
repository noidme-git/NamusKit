package layout

import (
	"go/ast"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"testing"
)

// The level rules. Every package names its level in its doc comment, on a line of its own: "Level: atom.",
// "Level: molecule.", "Level: organism." or "Level: template.". A package uses only its own level and those below.
// An atom is a value, a rule, a parser or a seam; a molecule composes atoms and takes the time and randomness as
// values; so neither does I/O nor reads or waits on the clock, which organisms own. The rules read a package's
// non-test files: its tests may read fixtures and use test support.

// The rules a package can break, as its problems name them.
const (
	ruleNoLevel      = "no level"
	ruleUnknownLevel = "an unknown level"
	ruleTwoLevels    = "two levels"
	ruleUpward       = "an upward import"
	ruleIO           = "I/O in an atom or molecule"
	ruleClock        = "the clock in an atom or molecule"
)

// The module path the fixture trees under testdata/levels import their own packages by.
const fixtureModule = "example.com/fixture"

// levelNames lists the levels a package may declare, lowest first. The README gives the same list.
func levelNames() []string {
	return []string{"atom", "molecule", "organism", "template"}
}

// levelRank orders the levels a package may declare, lowest first; zero for a word that names none.
func levelRank(level string) int {
	return slices.Index(levelNames(), level) + 1
}

// doesIO reports whether a standard library package does I/O: files, processes, the network or a log. The value
// packages beneath net, for addresses and links, do none.
func doesIO(importPath string) bool {
	if importPath == "net/netip" || importPath == "net/url" {
		return false
	}
	for _, root := range []string{"os", "net", "log", "syscall", "io/ioutil"} {
		if importPath == root || strings.HasPrefix(importPath, root+"/") {
			return true
		}
	}
	return false
}

// readsClock reports whether a function of package time reads or waits on the real clock.
func readsClock(name string) bool {
	return slices.Contains([]string{"Now", "Since", "Until", "Sleep", "After", "AfterFunc", "Tick", "NewTimer",
		"NewTicker"}, name)
}

// packageLevel reads the level a package's non-test files declare, with the problems of its level lines.
func packageLevel(read tree, p goPackage) (string, []problem) {
	var levels []string
	var problems []problem
	for _, f := range p.files {
		if f.test || f.syntax.Doc == nil {
			continue
		}
		for _, line := range f.syntax.Doc.List {
			text, found := strings.CutPrefix(strings.TrimSpace(strings.TrimPrefix(line.Text, "//")), "Level:")
			if !found {
				continue
			}
			text = strings.TrimSpace(text)
			level, isSentence := strings.CutSuffix(text, ".")
			if !isSentence || levelRank(level) == 0 {
				problems = append(problems, problem{read.position(line.Slash), ruleUnknownLevel, text})
			} else if !slices.Contains(levels, level) {
				levels = append(levels, level)
			}
		}
	}
	switch {
	case len(levels) > 1:
		return "", append(problems, problem{p.dir, ruleTwoLevels, strings.Join(levels, ", ")})
	case len(levels) == 1:
		return levels[0], problems
	case len(problems) == 0:
		return "", []problem{{p.dir, ruleNoLevel, ""}}
	}
	return "", problems
}

// clockProblems finds a file's reads of the real clock: a function of package time that reads or waits on it,
// called or taken as a value, under any name the file imports time by.
func clockProblems(read tree, f goFile) []problem {
	var problems []problem
	names := map[string]bool{}
	for _, spec := range f.syntax.Imports {
		if spec.Path.Value != `"time"` {
			continue
		}
		switch {
		case spec.Name == nil:
			names["time"] = true
		case spec.Name.Name == ".":
			problems = append(problems, problem{read.position(spec.Pos()), ruleClock, "time imported with a dot"})
		case spec.Name.Name != "_":
			names[spec.Name.Name] = true
		}
	}
	ast.Inspect(f.syntax, func(node ast.Node) bool {
		selector, isSelector := node.(*ast.SelectorExpr)
		if !isSelector {
			return true
		}
		if pkg, isName := selector.X.(*ast.Ident); isName && names[pkg.Name] && readsClock(selector.Sel.Name) {
			problems = append(problems, problem{read.position(selector.Pos()), ruleClock, "time." + selector.Sel.Name})
		}
		return true
	})
	return problems
}

// levelProblems checks every package in the tree against the level rules.
func levelProblems(read tree, module string) []problem {
	var problems []problem
	levels := map[string]string{}
	for _, p := range read.packages {
		level, found := packageLevel(read, p)
		problems = append(problems, found...)
		levels[p.importPath(module)] = level
	}
	for _, p := range read.packages {
		level := levels[p.importPath(module)]
		if level == "" {
			continue
		}
		below := levelRank(level) <= levelRank("molecule")
		for _, f := range p.files {
			if f.test {
				continue
			}
			for _, spec := range f.syntax.Imports {
				importPath, err := strconv.Unquote(spec.Path.Value)
				if err != nil {
					continue
				}
				at := read.position(spec.Pos())
				if used, inTree := levels[importPath]; inTree && levelRank(used) > levelRank(level) {
					problems = append(problems, problem{at, ruleUpward, importPath + " (" + used + ")"})
				}
				if below && doesIO(importPath) {
					problems = append(problems, problem{at, ruleIO, importPath})
				}
			}
			if below {
				problems = append(problems, clockProblems(read, f)...)
			}
		}
	}
	return problems
}

func TestLevelRules(t *testing.T) {
	tests := []struct {
		name string
		want []problem
	}{
		{"clean", nil},
		{"upward", []problem{
			{"atom/atom.go:7", ruleUpward, "example.com/fixture/molecule (molecule)"},
			{"atom/atom.go:8", ruleUpward, "example.com/fixture/organism (organism)"},
			{"molecule/molecule.go:6", ruleUpward, "example.com/fixture/organism (organism)"},
			{"organism/organism.go:6", ruleUpward, "example.com/fixture/template (template)"},
		}},
		{"nolevel", []problem{
			{"bare", ruleNoLevel, ""},
			{"capital/capital.go:3", ruleUnknownLevel, "Atom"},
			{"page/page.go:3", ruleUnknownLevel, "page."},
			{"prose", ruleNoLevel, ""},
			{"testonly", ruleNoLevel, ""},
			{"twolevels", ruleTwoLevels, "atom, molecule"},
		}},
		{"io", []problem{
			{"atom/atom.go:7", ruleIO, "log"},
			{"atom/atom.go:8", ruleIO, "net"},
			{"atom/atom.go:9", ruleIO, "os"},
			{"atom/atom.go:10", ruleIO, "os/exec"},
			{"atom/atom.go:11", ruleIO, "syscall"},
			{"molecule/molecule.go:7", ruleIO, "io/ioutil"},
			{"molecule/molecule.go:8", ruleIO, "log/slog"},
			{"molecule/molecule.go:9", ruleIO, "net/http"},
		}},
		{"clock", []problem{
			{"atom/atom.go:9", ruleClock, "time.Now"},
			{"dotted/dotted.go:6", ruleClock, "time imported with a dot"},
			{"molecule/molecule.go:9", ruleClock, "time.Now"},
			{"molecule/molecule.go:12", ruleClock, "time.Since"},
			{"molecule/molecule.go:15", ruleClock, "time.Sleep"},
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			read, err := readTree(filepath.Join("testdata", "levels", test.name))
			if err != nil {
				t.Fatal(err)
			}
			got, want := sortedProblems(levelProblems(read, fixtureModule)), sortedProblems(test.want)
			if !slices.Equal(got, want) {
				t.Errorf("got %v\nwant %v", got, want)
			}
		})
	}
}

func TestLevels(t *testing.T) {
	read, err := readTree(moduleRoot)
	if err != nil {
		t.Fatal(err)
	}
	if !slices.ContainsFunc(read.packages, func(p goPackage) bool { return p.dir == "layout" }) {
		t.Fatalf("read no layout package from %s", moduleRoot)
	}
	for _, p := range levelProblems(read, modulePath) {
		t.Error(p)
	}
}
