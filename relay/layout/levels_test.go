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
// values; so neither does I/O, reads or waits on the clock, nor draws on randomness the program shares (crypto/rand,
// or math/rand's functions over its shared source), which organisms own. An atom or molecule reads random bytes from
// an io.Reader it was given, or makes a source of its own from a seed (rand.New, rand.NewPCG, rand.NewChaCha8). The
// rules read a package's non-test files: its tests may read fixtures and use test support.

// The rules a package can break, as its problems name them.
const (
	ruleNoLevel      = "no level"
	ruleUnknownLevel = "an unknown level"
	ruleTwoLevels    = "two levels"
	ruleUpward       = "an upward import"
	ruleIO           = "I/O in an atom or molecule"
	ruleClock        = "the clock in an atom or molecule"
	ruleRandom       = "shared randomness in an atom or molecule"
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

// drawsShared reports whether a name of math/rand or math/rand/v2 draws from the source the program shares: every
// name but the types and the constructors of a source of one's own, made from a seed or a source the code was given.
func drawsShared(name string) bool {
	return !slices.Contains([]string{"New", "NewSource", "NewPCG", "NewChaCha8", "NewZipf", "Rand", "Source",
		"Source64", "PCG", "ChaCha8", "Zipf"}, name)
}

// sharedSource is a standard library package whose functions read what the whole program shares, which an atom or
// molecule takes as a value instead: its import path, the name it is imported by unless renamed, the rule a read
// breaks, and which of its names read.
type sharedSource struct {
	importPath, name, rule string
	reads                  func(name string) bool
}

// sharedSources lists the packages whose functions read a shared source: the real clock, and the random source the
// program seeds as it starts. crypto/rand, which is all shared randomness, is refused at its import.
func sharedSources() []sharedSource {
	return []sharedSource{
		{"time", "time", ruleClock, readsClock},
		{"math/rand", "rand", ruleRandom, drawsShared},
		{"math/rand/v2", "rand", ruleRandom, drawsShared},
	}
}

// packageLevel reads the level a package's non-test files declare, with the problems of its level lines.
func packageLevel(read tree, p goPackage) (string, []problem) {
	var levels []string
	var problems []problem
	for _, line := range p.docLines() {
		text, found := strings.CutPrefix(line.text, "Level:")
		if !found {
			continue
		}
		text = strings.TrimSpace(text)
		level, isSentence := strings.CutSuffix(text, ".")
		if !isSentence || levelRank(level) == 0 {
			problems = append(problems, problem{read.position(line.at), ruleUnknownLevel, text})
		} else if !slices.Contains(levels, level) {
			levels = append(levels, level)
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

// sharedSourceProblems finds a file's reads of a shared source: a function of a package sharedSources lists that
// reads it, called or taken as a value, under any name the file imports the package by.
func sharedSourceProblems(read tree, f goFile) []problem {
	var problems []problem
	sources, names := sharedSources(), map[string]sharedSource{}
	for _, spec := range f.syntax.Imports {
		importPath, err := strconv.Unquote(spec.Path.Value)
		index := slices.IndexFunc(sources, func(s sharedSource) bool { return s.importPath == importPath })
		if err != nil || index < 0 {
			continue
		}
		source := sources[index]
		switch {
		case spec.Name == nil:
			names[source.name] = source
		case spec.Name.Name == ".":
			problems = append(problems, problem{read.position(spec.Pos()), source.rule,
				importPath + " imported with a dot"})
		case spec.Name.Name != "_":
			names[spec.Name.Name] = source
		}
	}
	ast.Inspect(f.syntax, func(node ast.Node) bool {
		selector, isSelector := node.(*ast.SelectorExpr)
		if !isSelector {
			return true
		}
		if pkg, isName := selector.X.(*ast.Ident); isName {
			if source, imported := names[pkg.Name]; imported && source.reads(selector.Sel.Name) {
				problems = append(problems, problem{read.position(selector.Pos()), source.rule,
					source.importPath + "." + selector.Sel.Name})
			}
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
				if below && importPath == "crypto/rand" {
					problems = append(problems, problem{at, ruleRandom, importPath})
				}
			}
			if below {
				problems = append(problems, sharedSourceProblems(read, f)...)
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
		{"cryptorand", []problem{
			{"atom/atom.go:6", ruleRandom, "crypto/rand"},
			{"molecule/molecule.go:7", ruleRandom, "crypto/rand"},
		}},
		{"mathrand", []problem{
			{"dotted/dotted.go:6", ruleRandom, "math/rand/v2 imported with a dot"},
			{"molecule/molecule.go:9", ruleRandom, "math/rand/v2.IntN"},
			{"molecule/molecule.go:12", ruleRandom, "math/rand/v2.Uint64"},
			{"molecule/molecule.go:15", ruleRandom, "math/rand/v2.Shuffle"},
			{"older/older.go:9", ruleRandom, "math/rand.Intn"},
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
