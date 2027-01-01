package layout

import (
	"regexp"
	"slices"
	"strings"
	"testing"
)

// The README rules. The module's README gives the levels as packages declare them, in code ("`Level: atom.`"), and
// gives the levels the levels test accepts, no more and no fewer, lowest first, so the two can't drift apart. It
// lists levels, not packages, so a new package never needs it changed.
//
// The sections that say how the relay modules are run, changed and kept safe each state the rules statedRules lists,
// in the words it gives, so an edit can't drop a rule unseen. Words the code owns, such as a variable's name, come
// from the code.

// The rules the documents can break, as their problems name them.
const (
	ruleReadmeLevels = "levels other than the levels test's"
	ruleNoSection    = "a document without its section"
	ruleUnstated     = "a section that leaves out a rule"
)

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

// statedRule is a rule a section of a document states: the document, by its path from the module's root, the
// section's heading, the rule's name for a problem, and the words the section states it in.
type statedRule struct {
	file, heading, rule string
	words               []string
}

// statedRules lists the rules the documents' sections state.
func statedRules() []statedRule {
	const readme, relayModules = "../README.md", "## Relay modules"
	return []statedRule{
		{readme, relayModules, "where the modules are", []string{"[`relay/`](relay/README.md)"}},
		{readme, relayModules, "the Go version", []string{"Go " + goVersion}},
		{readme, relayModules, "how to test", []string{"go vet ./relay/... && go test ./relay/..."}},
		{readme, relayModules, "nothing deploys", []string{"Nothing deploys from"}},
	}
}

// headingLevel is how many # start a heading, or 0 for a line that isn't one.
func headingLevel(line string) int {
	marks := len(line) - len(strings.TrimLeft(line, "#"))
	if marks == 0 || !strings.HasPrefix(line[marks:], " ") {
		return 0
	}
	return marks
}

// sectionLines gives the lines under a heading, up to the next heading of its level or above. A # inside a fenced
// block is a shell's comment, not a heading.
func sectionLines(text, heading string) ([]string, bool) {
	var lines []string
	found, fenced := false, false
	for line := range strings.Lines(text) {
		line = strings.TrimRight(line, "\n")
		if strings.HasPrefix(strings.TrimSpace(line), "```") {
			fenced = !fenced
		}
		level := 0
		if !fenced {
			level = headingLevel(line)
		}
		switch {
		case !found:
			found = level > 0 && line == heading
		case level > 0 && level <= headingLevel(heading):
			return lines, true
		default:
			lines = append(lines, line)
		}
	}
	return lines, found
}

// statedProblems checks one document's text against the rules its sections state. Words match across a line's wrap.
func statedProblems(file, text string, rules []statedRule) []problem {
	var problems []problem
	for _, r := range rules {
		if r.file != file {
			continue
		}
		lines, found := sectionLines(text, r.heading)
		if !found {
			missing := problem{file, ruleNoSection, r.heading}
			if !slices.Contains(problems, missing) {
				problems = append(problems, missing)
			}
			continue
		}
		section := strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
		if slices.ContainsFunc(r.words, func(words string) bool { return !strings.Contains(section, words) }) {
			problems = append(problems, problem{file, ruleUnstated, r.heading + ": " + r.rule})
		}
	}
	return problems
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

func TestStatedRules(t *testing.T) {
	rules := []statedRule{
		{"A.md", "## Safety", "secrets", []string{"mode 0600", "never printed"}},
		{"A.md", "## Safety", "logs", []string{"counts only"}},
		{"B.md", "## Other", "another document's", []string{"anything"}},
	}
	const secrets, logs = "A key file is mode\n0600 and never printed.\n", "Logs hold counts only.\n"
	tests := []struct {
		name string
		text string
		want []problem
	}{
		{"every rule, one across a wrap", "# A\n\n## Safety\n\n" + secrets + logs + "\n## Next\n", nil},
		{"a rule under a smaller heading", "## Safety\n\n" + secrets + "\n### Logs\n\n" + logs, nil},
		{"a rule after a shell's comment", "## Safety\n\n```sh\n# a comment\n```\n\n" + secrets + logs, nil},
		{"no section", "# A\n\n" + secrets + logs, []problem{{"A.md", ruleNoSection, "## Safety"}}},
		{"a heading only inside a block", "```md\n## Safety\n```\n" + secrets + logs,
			[]problem{{"A.md", ruleNoSection, "## Safety"}}},
		{"a rule left out", "## Safety\n\n" + secrets, []problem{{"A.md", ruleUnstated, "## Safety: logs"}}},
		{"half a rule", "## Safety\n\nA key file is mode 0600.\n" + logs,
			[]problem{{"A.md", ruleUnstated, "## Safety: secrets"}}},
		{"a rule in the next section", "## Safety\n\n" + secrets + "\n## Logs\n\n" + logs,
			[]problem{{"A.md", ruleUnstated, "## Safety: logs"}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := statedProblems("A.md", test.text, rules); !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", got, test.want)
			}
		})
	}
}

func TestDocumentsStateTheirRules(t *testing.T) {
	rules := statedRules()
	checked := map[string]bool{}
	for _, r := range rules {
		if checked[r.file] {
			continue
		}
		checked[r.file] = true
		text, err := readFile(r.file)
		if err != nil {
			t.Fatal(err)
		}
		for _, p := range statedProblems(r.file, text, rules) {
			t.Error(p)
		}
	}
}
