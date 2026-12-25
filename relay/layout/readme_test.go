package layout

import (
	"regexp"
	"slices"
	"strings"
	"testing"
)

// The README rule. The module's README gives the levels as packages declare them, in code ("`Level: atom.`"), and
// gives the levels the levels test accepts, no more and no fewer, lowest first, so the two can't drift apart. It
// lists levels, not packages, so a new package never needs it changed.

// The rule the README can break, as its problem names it.
const ruleReadmeLevels = "levels other than the levels test's"

// readmeLevels lists the levels a README gives, in the order it first gives them: each as a package declares it, in
// code.
func readmeLevels(text string) []string {
	var levels []string
	for _, found := range regexp.MustCompile("`Level: ([^`]*)\\.`").FindAllStringSubmatch(text, -1) {
		if !slices.Contains(levels, found[1]) {
			levels = append(levels, found[1])
		}
	}
	return levels
}

// readmeProblems checks a README's levels against the levels test's.
func readmeProblems(text string) []problem {
	if levels := readmeLevels(text); !slices.Equal(levels, levelNames()) {
		return []problem{{"README.md", ruleReadmeLevels, strings.Join(levels, ", ")}}
	}
	return nil
}

func TestReadmeRules(t *testing.T) {
	const table = "| Atom | `Level: atom.` |\n| Molecule | `Level: molecule.` |\n" +
		"| Organism | `Level: organism.` |\n| Template | `Level: template.` |\n"
	tests := []struct {
		name string
		text string
		want []problem
	}{
		{"every level", table, nil},
		{"every level, one given again", table + "An atom declares `Level: atom.` on a line of its own.\n", nil},
		{"one more", table + "| Page | `Level: page.` |\n",
			[]problem{{"README.md", ruleReadmeLevels, "atom, molecule, organism, template, page"}}},
		{"one fewer", strings.ReplaceAll(table, "| Template | `Level: template.` |\n", ""),
			[]problem{{"README.md", ruleReadmeLevels, "atom, molecule, organism"}}},
		{"out of order", "`Level: molecule.` `Level: atom.` `Level: organism.` `Level: template.`",
			[]problem{{"README.md", ruleReadmeLevels, "molecule, atom, organism, template"}}},
		{"none", "# Relay\n", []problem{{"README.md", ruleReadmeLevels, ""}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := readmeProblems(test.text); !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", got, test.want)
			}
		})
	}
}

func TestReadme(t *testing.T) {
	text, err := readFile("README.md")
	if err != nil {
		t.Fatal(err)
	}
	for _, p := range readmeProblems(text) {
		t.Error(p)
	}
}
