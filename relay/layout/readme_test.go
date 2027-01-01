package layout

import (
	"errors"
	"os"
	"path"
	"path/filepath"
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
//
// The README's links and commands match the tree: each link to a file of the repository leads to one, each link to a
// heading to one in the file it names, and each folder a command in a block names is there. The same holds for the
// relay modules' section of the repository's README.
//
// docs/KITS.md lists the packages, each in code by its folder ("`search/index`"), under its level's heading, and the
// template level's ready-made settings, the folders of templates/, under that level's. The list is the tree's: a new
// package, or one whose level changes, is red here until its line follows.

// The rules the documents can break, as their problems name them.
const (
	ruleReadmeLevels = "levels other than the levels test's"
	ruleNoSection    = "a document without its section"
	ruleUnstated     = "a section that leaves out a rule"
	ruleUnlisted     = "a package the list leaves out of its level"
	ruleNotThere     = "a listed package that isn't at that level"
	ruleListedTwice  = "a package listed twice at its level"
	ruleBrokenLink   = "a link that leads nowhere"
	ruleBrokenPath   = "a command on a folder that isn't there"
	kitsFile         = "../docs/KITS.md"
	packagesHeading  = "## Relay modules"
	kitsLink         = "[docs/KITS.md](../docs/KITS.md#relay-modules)"
	harnessTag       = "harness"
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
	const (
		readme, relayModules  = "../README.md", "## Relay modules"
		relayReadme, changing = "README.md", "## Contributing to the relay modules"
		security              = "## Security of the relay modules"
	)
	return []statedRule{
		{readme, relayModules, "where the modules are", []string{"[`relay/`](relay/README.md)"}},
		{readme, relayModules, "the Go version", []string{"Go " + goVersion}},
		{readme, relayModules, "how to test", []string{"go vet ./relay/... && go test ./relay/..."}},
		{readme, relayModules, "nothing deploys", []string{"Nothing deploys from",
			"no test or CI job", "a command reaches only"}},
		{relayReadme, "## What's here", "where each kind of part is", []string{"`cmd/`", "`templates/`", "`testkit/`",
			"`vectors/`", "`harness/`", "`layout/`", kitsLink}},
		{relayReadme, changing, "levels", []string{"[level](#levels)", kitsLink}},
		{relayReadme, changing, "fakes and an injected clock", []string{"fakes", "`testkit.NewManualClock`"}},
		{relayReadme, changing, "no network", []string{"no network"}},
		{relayReadme, changing, "the harness tag", []string{"`" + harnessTag + "` build tag"}},
		{relayReadme, changing, "how to run the harness", []string{
			"go test -tags " + harnessTag + " -count=1 -timeout 40m -v ./relay/harness/...", "first run builds strfry",
			"`-v` shows"}},
		{relayReadme, changing, "the names list", []string{"`" + namesListVariable + "`", "outside the tree"}},
		{relayReadme, changing, "what stays out", []string{"instance pages", "runbooks", "never enter"}},
		{relayReadme, changing, "nothing deploys", []string{"Nothing here deploys", "no test or CI job",
			"a command reaches only"}},
		{relayReadme, security, "how to report an issue", []string{"[SECURITY.md](../SECURITY.md)", "privately"}},
		{relayReadme, security, "secrets", []string{"mode 0600", "never printed"}},
		{relayReadme, security, "logs", []string{"Logs hold counts and codes only"}},
		{relayReadme, security, "what a public pass shows", []string{"public pass", "a key and a device together"}},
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

// templateFolders lists the folders of ready-made settings, as the package list names them: "templates/blob".
func templateFolders() ([]string, error) {
	entries, err := os.ReadDir(filepath.Join(moduleRoot, "templates"))
	var folders []string
	for _, entry := range entries {
		if entry.IsDir() {
			folders = append(folders, "templates/"+entry.Name())
		}
	}
	return folders, err
}

// packagesByLevel lists the tree's packages by level, each by its folder, with the template level's settings folders.
func packagesByLevel(read tree, templates []string) map[string][]string {
	byLevel := map[string][]string{"template": slices.Clone(templates)}
	for _, p := range read.packages {
		level, _ := packageLevel(read, p) // the levels test reports a package with no level
		byLevel[level] = append(byLevel[level], p.dir)
	}
	return byLevel
}

// listProblems checks the package list in a document's text against the packages at each level. Under a level's
// heading ("### Atoms") everything in code is a package.
func listProblems(text string, byLevel map[string][]string) []problem {
	section, found := sectionLines(text, packagesHeading)
	if !found {
		return []problem{{kitsFile, ruleNoSection, packagesHeading}}
	}
	var problems []problem
	code := regexp.MustCompile("`([^`]+)`")
	for _, level := range levelNames() {
		heading := "### " + strings.ToUpper(level[:1]) + level[1:] + "s"
		lines, found := sectionLines(strings.Join(section, "\n"), heading)
		if !found {
			problems = append(problems, problem{kitsFile, ruleNoSection, heading})
			continue
		}
		var listed []string
		for _, match := range code.FindAllStringSubmatch(strings.Join(lines, "\n"), -1) {
			name := match[1]
			switch {
			case slices.Contains(listed, name):
				problems = append(problems, problem{kitsFile, ruleListedTwice, heading + ": " + name})
			case !slices.Contains(byLevel[level], name):
				problems = append(problems, problem{kitsFile, ruleNotThere, heading + ": " + name})
			}
			listed = append(listed, name)
		}
		for _, name := range byLevel[level] {
			if !slices.Contains(listed, name) {
				problems = append(problems, problem{kitsFile, ruleUnlisted, heading + ": " + name})
			}
		}
	}
	return problems
}

// anchor is the fragment a heading is linked by: in lower case, its spaces as hyphens, and no other punctuation.
func anchor(heading string) string {
	dropped := regexp.MustCompile(`[^\p{L}\p{N} _-]`).ReplaceAllString(strings.ToLower(heading), "")
	return strings.ReplaceAll(dropped, " ", "-")
}

// pathProblems checks a document's links to files of the repository, and the folders its blocks' commands name from
// the repository's root ("./relay/harness/..."). It reads a file by its path from the module's root.
func pathProblems(file, text string, read func(name string) (string, error)) []problem {
	var problems []problem
	for _, found := range regexp.MustCompile(`\]\(([^)#:]*)(?:#([^)]*))?\)`).FindAllStringSubmatch(text, -1) {
		target, fragment := found[1], found[2]
		linked := text
		if target != "" {
			contents, err := read(path.Join(path.Dir(file), target))
			if err != nil {
				problems = append(problems, problem{file, ruleBrokenLink, target})
				continue
			}
			linked = contents
		}
		if fragment != "" && !slices.ContainsFunc(headedSections(linked), func(s headedSection) bool {
			return anchor(s.heading) == fragment
		}) {
			problems = append(problems, problem{file, ruleBrokenLink, target + "#" + fragment})
		}
	}
	for _, block := range regexp.MustCompile("(?s)```sh\n(.*?)```").FindAllStringSubmatch(text, -1) {
		for _, found := range regexp.MustCompile(`\./(relay[a-z0-9/]*)`).FindAllStringSubmatch(block[1], -1) {
			folder := strings.TrimSuffix(found[1], "/")
			if _, err := read(path.Join("..", folder)); err != nil {
				problems = append(problems, problem{file, ruleBrokenPath, folder})
			}
		}
	}
	return problems
}

// readPath reads a file under the module's root, or says with no error that a folder there is one.
func readPath(name string) (string, error) {
	info, err := os.Stat(filepath.Join(moduleRoot, filepath.FromSlash(name)))
	if err != nil || info.IsDir() {
		return "", err
	}
	return readFile(name)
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

func TestPackageListRules(t *testing.T) {
	byLevel := map[string][]string{"atom": {"bans", "nostr"}, "molecule": {"gate"}, "organism": {"cmd/relay"},
		"template": {"templates/blob"}}
	const atoms, rest = "## Relay modules\n\nPackages, with `go list`.\n\n### Atoms\n\n- Bans: `bans`.\n- Events: " +
		"`nostr`.\n", "\n### Molecules\n\n- `gate`\n\n### Organisms\n\n- `cmd/relay`\n\n### Templates\n\n- `templates/blob`\n"
	tests := []struct {
		name string
		text string
		want []problem
	}{
		{"each at its level", "# Map\n\n" + atoms + rest + "\n## Next\n\n`elsewhere`\n", nil},
		{"no section", "# Map\n", []problem{{kitsFile, ruleNoSection, "## Relay modules"}}},
		{"a level left out", atoms + strings.Replace(rest, "### Templates", "### Others", 1),
			[]problem{{kitsFile, ruleNoSection, "### Templates"}}},
		{"a package left out", strings.Replace(atoms, "`nostr`", "", 1) + rest,
			[]problem{{kitsFile, ruleUnlisted, "### Atoms: nostr"}}},
		{"a package that has gone", atoms + strings.Replace(rest, "`gate`", "`gate`, `gone`", 1),
			[]problem{{kitsFile, ruleNotThere, "### Molecules: gone"}}},
		{"a package at another level", strings.Replace(atoms, "`nostr`", "", 1) +
			strings.Replace(rest, "`gate`", "`gate`, `nostr`", 1),
			[]problem{{kitsFile, ruleUnlisted, "### Atoms: nostr"}, {kitsFile, ruleNotThere, "### Molecules: nostr"}}},
		{"a package listed twice", atoms + strings.Replace(rest, "`gate`", "`gate`, `gate`", 1),
			[]problem{{kitsFile, ruleListedTwice, "### Molecules: gate"}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := listProblems(test.text, byLevel); !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", got, test.want)
			}
		})
	}
}

func TestPackageList(t *testing.T) {
	read, err := readTree(moduleRoot)
	if err != nil {
		t.Fatal(err)
	}
	templates, err := templateFolders()
	if err != nil {
		t.Fatal(err)
	}
	text, err := readFile(kitsFile)
	if err != nil {
		t.Fatal(err)
	}
	for _, p := range listProblems(text, packagesByLevel(read, templates)) {
		t.Error(p)
	}
}

func TestPathRules(t *testing.T) {
	files := map[string]string{"../GUIDE.md": "# Guide\n\n## What's new, and when\n", "../relay/layout": "", "../relay": ""}
	read := func(name string) (string, error) {
		contents, found := files[name]
		if !found {
			return "", errors.New("no such file")
		}
		return contents, nil
	}
	tests := []struct {
		name string
		text string
		want []problem
	}{
		{"links that lead somewhere", "# A page\n\n[guide](../GUIDE.md) [new](../GUIDE.md#whats-new-and-when) " +
			"[top](#a-page) [site](https://example.com/gone#x)\n", nil},
		{"a file that isn't there", "[gone](../GONE.md)\n", []problem{{"README.md", ruleBrokenLink, "../GONE.md"}}},
		{"a heading that isn't there", "# A page\n\n[old](../GUIDE.md#old) [end](#end)\n",
			[]problem{{"README.md", ruleBrokenLink, "../GUIDE.md#old"}, {"README.md", ruleBrokenLink, "#end"}}},
		{"commands on folders that are there", "```sh\ngo test ./relay/... && go test ./relay/layout\n```\n", nil},
		{"a command on a folder that isn't", "  ```sh\n  go test ./relay/gone/...\n  ```\n",
			[]problem{{"README.md", ruleBrokenPath, "relay/gone"}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := pathProblems("README.md", test.text, read); !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", got, test.want)
			}
		})
	}
}

func TestReadmePaths(t *testing.T) {
	text, err := readFile("README.md")
	if err != nil {
		t.Fatal(err)
	}
	for _, p := range pathProblems("README.md", text, readPath) {
		t.Error(p)
	}
	front, err := readFile("../README.md")
	if err != nil {
		t.Fatal(err)
	}
	section, _ := sectionLines(front, packagesHeading) // the stated rules report a README without it
	for _, p := range pathProblems("../README.md", strings.Join(section, "\n"), readPath) {
		t.Error(p)
	}
}
