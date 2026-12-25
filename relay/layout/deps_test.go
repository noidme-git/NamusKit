package layout

import (
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"fmt"
	"io/fs"
	"path"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"testing"
)

// The dependency rules. The module is written for one Go version and uses the standard library only, so go.mod
// declares the module, its Go version and nothing else but a require line for each module the allowlist names, at
// the version it pins; go.work, at the repository's root, uses ./relay alone, so go test ./relay/... runs from there
// and SwiftPM never reads relay/. A package imports only the standard library, the module's own packages, and the
// packages of a module the allowlist gives it; and test support (fakes, a manual clock, fixtures), which says so on a
// line of its doc comment beside its level line ("Test support."), is imported only by tests and by other test
// support. A package that looks like test support, in a folder named for its parent's tests (nostr/nostrtest) or
// importing testing outside its tests, says so too. An entry may come before the package it names, but once that
// package is in the tree, its files or its tests import one of the packages the entry gives it, so an entry nothing
// uses fails here and doesn't wait for go mod tidy to drop its module.

// The rules an import or the allowlist can break, as their problems name them.
const (
	ruleOutside         = "an import from outside the standard library and the module"
	ruleTestSupport     = "test support outside a test"
	ruleTestSupportLine = "a test-support line written another way"
	ruleUnmarked        = "test support without its line"
	ruleIncomplete      = "an allowlist entry without its module, version, packages, importer or decision"
	ruleTwoImporters    = "a module the allowlist gives more than one package"
	ruleForeign         = "an allowlist package outside its module"
	ruleUnused          = "an allowlist entry its package doesn't use"
	ruleNoSum           = "a module without its pinned sum"
	allowlistLocation   = "allowlist"
)

// allowedModule is a module from outside the standard library the module may use: its version, which go.mod
// requires and go.sum pins; the packages of it that may be imported; the one package that may import them, as a
// folder under relay/ with slashes; and the owner's decision behind it, with the option he chose.
type allowedModule struct {
	module, version, importer, decision string
	packages                            []string
}

// allowedModules lists every module from outside the standard library the module may use. An entry comes only with
// the owner's decision, which it names with the option he chose.
func allowedModules() []allowedModule {
	return []allowedModule{
		{
			module:   "golang.org/x/text",
			version:  "v0.45.0",
			packages: []string{"golang.org/x/text/unicode/norm"},
			importer: "fold",
			decision: "decision 2a, option i (23 Dec 2026): Normalization Form KC for folding from the Go team's " +
				"x/text, rather than tables generated here",
		},
		{
			module:   "github.com/decred/dcrd/dcrec/secp256k1/v4",
			version:  "v4.4.1",
			packages: []string{"github.com/decred/dcrd/dcrec/secp256k1/v4"},
			importer: "seal",
			decision: "decision 2b, option i (23 Dec 2026): the secp256k1 curve for secret keys from decred's " +
				"module, rather than signing only on the operator's machine; only the curve's own package, " +
				"since its schnorr package is EC-Schnorr-DCRv0, not BIP-340",
		},
		{
			module:   "golang.org/x/crypto",
			version:  "v0.48.0",
			packages: []string{"golang.org/x/crypto/chacha20"},
			importer: "seal",
			decision: "decision 2b, option i, its ChaCha20 (23 Dec 2026, kept 24 Dec 2026): ChaCha20 for NIP-44 " +
				"from the Go team's x/crypto, rather than written here; only the cipher's own package",
		},
	}
}

// directive is one directive of a go.mod or go.work file, with comments removed: its verb, its arguments and its
// line. A line inside a block, such as require ( … ), carries the block's verb.
type directive struct {
	verb string
	args []string
	line int
}

// parseDirectives reads the directives of a go.mod or go.work file.
func parseDirectives(text string) []directive {
	var found []directive
	block := ""
	for index, line := range strings.Split(text, "\n") {
		if at := strings.Index(line, "//"); at >= 0 {
			line = line[:at]
		}
		fields := strings.Fields(line)
		switch {
		case len(fields) == 0:
			continue
		case block != "" && fields[0] == ")":
			block = ""
		case block != "":
			found = append(found, directive{verb: block, args: fields, line: index + 1})
		case len(fields) == 2 && fields[1] == "(":
			block = fields[0]
		default:
			found = append(found, directive{verb: fields[0], args: fields[1:], line: index + 1})
		}
	}
	return found
}

// firstArgument is a directive's first argument without quotes, or "" when it has none.
func firstArgument(d directive) string {
	if len(d.args) == 0 {
		return ""
	}
	return strings.Trim(d.args[0], "\"`")
}

// requirement is a module go.mod requires: its path, its version and its line.
type requirement struct {
	module, version string
	line            int
}

// requirementOf reads a require directive's module and version; a version left out reads as "".
func requirementOf(d directive) requirement {
	r := requirement{module: firstArgument(d), line: d.line}
	if len(d.args) > 1 {
		r.version = d.args[1]
	}
	return r
}

// requirements lists the modules go.mod requires, in its order.
func requirements(goMod string) []requirement {
	var found []requirement
	for _, d := range parseDirectives(goMod) {
		if d.verb == "require" {
			found = append(found, requirementOf(d))
		}
	}
	return found
}

// moduleProblems checks go.mod's text: the module's path, its Go version, and a require line for each module the
// allowlist names, at the version it pins, and for no other. Any other directive is a problem: a toolchain line names
// another Go version, and a replace, exclude, tool or godebug line changes what the module builds with.
func moduleProblems(goMod string, allowed []allowedModule) []problem {
	var problems []problem
	hasModule, hasVersion := false, false
	var required []string
	for _, d := range parseDirectives(goMod) {
		at := fmt.Sprintf("go.mod:%d", d.line)
		switch d.verb {
		case "module":
			hasModule = true
			if path := firstArgument(d); path != modulePath {
				problems = append(problems, problem{at, "another module path", path})
			}
		case "go":
			hasVersion = true
			if version := firstArgument(d); !isGoVersion(version) {
				problems = append(problems, problem{at, "another Go version", version})
			}
		case "require":
			r := requirementOf(d)
			required = append(required, r.module)
			index := slices.IndexFunc(allowed, func(a allowedModule) bool { return a.module == r.module })
			switch {
			case index < 0:
				problems = append(problems, problem{at, "a module the allowlist doesn't name", r.module})
			case r.version != allowed[index].version:
				problems = append(problems, problem{at, "a version the allowlist doesn't pin", r.module + " " + r.version})
			}
		default:
			problems = append(problems, problem{at, "a directive the module doesn't use", d.verb})
		}
	}
	if !hasModule {
		problems = append(problems, problem{"go.mod", "no module line", ""})
	}
	if !hasVersion {
		problems = append(problems, problem{"go.mod", "no go line", ""})
	}
	for _, a := range allowed {
		if !slices.Contains(required, a.module) {
			problems = append(problems, problem{"go.mod", "a module the allowlist names and go.mod doesn't require", a.module})
		}
	}
	return problems
}

// workspaceProblems checks go.work's text: the Go version, and ./relay as the one module it uses.
func workspaceProblems(goWork string) []problem {
	var problems []problem
	var uses []string
	for _, d := range parseDirectives(goWork) {
		at := fmt.Sprintf("go.work:%d", d.line)
		switch d.verb {
		case "go":
			if version := firstArgument(d); !isGoVersion(version) {
				problems = append(problems, problem{at, "another Go version", version})
			}
		case "use":
			uses = append(uses, firstArgument(d))
		default:
			problems = append(problems, problem{at, "a directive the workspace doesn't use", d.verb})
		}
	}
	if !slices.Equal(uses, []string{"./relay"}) {
		problems = append(problems, problem{"go.work", "uses other than ./relay alone", strings.Join(uses, " ")})
	}
	return problems
}

// sumProblems checks that go.sum pins every module go.mod requires, as the go command writes it: a hash of the
// module's files on one line and of its go.mod on another, each an h1 hash (SHA-256, in standard base64). In
// workspace mode the go command keeps a missing hash in go.work.sum and builds; this check keeps go.sum whole, which
// a build of the module on its own needs.
func sumProblems(goMod, goSum string) []problem {
	pinned := map[string]bool{}
	for line := range strings.Lines(goSum) {
		if fields := strings.Fields(line); len(fields) == 3 && isHash(fields[2]) {
			pinned[fields[0]+" "+fields[1]] = true
		}
	}
	var problems []problem
	for _, r := range requirements(goMod) {
		for _, version := range []string{r.version, r.version + "/go.mod"} {
			if !pinned[r.module+" "+version] {
				problems = append(problems, problem{"go.sum", ruleNoSum, r.module + " " + version})
			}
		}
	}
	return problems
}

// isHash reports whether a go.sum hash is an h1 hash: "h1:" and a SHA-256 digest in standard base64.
func isHash(hash string) bool {
	digest, isH1 := strings.CutPrefix(hash, "h1:")
	decoded, err := base64.StdEncoding.DecodeString(digest)
	return isH1 && err == nil && len(decoded) == sha256.Size
}

// isStandard reports whether an import path names a standard library package: its first element has no dot. "C",
// which calls C through cgo, is not one.
func isStandard(importPath string) bool {
	first, _, _ := strings.Cut(importPath, "/")
	return importPath != "C" && !strings.Contains(first, ".")
}

// testSupportLine is the line of a doc comment, beside the level line, that makes a package test support.
const testSupportLine = "Test support."

// testSupportPackages reads which of the tree's packages are test support, by import path, from their doc comments
// as packageLevel reads their levels. A package left unmarked leaves the rule blind to what imports it, so there is
// a problem for each line that says so another way ("test support"), and for each package without the line that
// looks like test support.
func testSupportPackages(read tree, module string) (map[string]bool, []problem) {
	support := map[string]bool{}
	var problems []problem
	for _, p := range read.packages {
		for _, line := range p.docLines() {
			switch {
			case line.text == testSupportLine:
				support[p.importPath(module)] = true
			case strings.EqualFold(strings.TrimSuffix(line.text, "."), strings.TrimSuffix(testSupportLine, ".")):
				problems = append(problems, problem{read.position(line.at), ruleTestSupportLine, line.text})
			}
		}
		if !support[p.importPath(module)] {
			problems = append(problems, unmarkedProblems(read, p)...)
		}
	}
	return support, problems
}

// unmarkedProblems finds what makes a package without the test-support line look like test support: a folder named
// for its parent's tests, as Go names its own (net/http/httptest), or an import of testing, or a package under it,
// outside its tests.
func unmarkedProblems(read tree, p goPackage) []problem {
	var problems []problem
	if parent := path.Base(path.Dir(p.dir)); parent != "." && path.Base(p.dir) == parent+"test" {
		problems = append(problems, problem{p.dir, ruleUnmarked, "a folder named for " + parent + "'s tests"})
	}
	for _, f := range p.files {
		for _, spec := range f.syntax.Imports {
			importPath, err := strconv.Unquote(spec.Path.Value)
			if err == nil && !f.test && (importPath == "testing" || strings.HasPrefix(importPath, "testing/")) {
				problems = append(problems, problem{read.position(spec.Pos()), ruleUnmarked, importPath})
			}
		}
	}
	return problems
}

// inModule reports whether an import path is a module's own package, or one of the module's packages.
func inModule(importPath, module string) bool {
	return importPath == module || strings.HasPrefix(importPath, module+"/")
}

// allowlistProblems checks that every allowlist entry is whole, gives its module to one package, and names only
// packages of its own module.
func allowlistProblems(allowed []allowedModule) []problem {
	var problems []problem
	for index, entry := range allowed {
		switch {
		case entry.module == "" || entry.version == "" || len(entry.packages) == 0 || entry.importer == "" ||
			entry.decision == "":
			problems = append(problems, problem{allowlistLocation, ruleIncomplete, entry.module})
		case slices.ContainsFunc(allowed[:index], func(a allowedModule) bool { return a.module == entry.module }):
			problems = append(problems, problem{allowlistLocation, ruleTwoImporters, entry.module})
		}
		for _, p := range entry.packages {
			if !inModule(p, entry.module) {
				problems = append(problems, problem{allowlistLocation, ruleForeign, p})
			}
		}
	}
	return problems
}

// grantFor finds the allowlist entry that lets a package, by its folder under relay/, import a package from outside
// the standard library and the module: the entry gives it to that folder and names that package.
func grantFor(allowed []allowedModule, importer, importPath string) (allowedModule, bool) {
	index := slices.IndexFunc(allowed, func(a allowedModule) bool {
		return a.importer == importer && slices.Contains(a.packages, importPath)
	})
	if index < 0 {
		return allowedModule{}, false
	}
	return allowed[index], true
}

// dependencyProblems checks every import in the tree, and the allowlist, against the dependency rules. An entry
// whose package is in the tree grants it at least one import, in its files or its tests; one that grants none is a
// problem, and one whose package hasn't landed yet waits for it.
func dependencyProblems(read tree, module string, allowed []allowedModule) []problem {
	support, problems := testSupportPackages(read, module)
	problems = append(problems, allowlistProblems(allowed)...)
	used := map[string]bool{} // the modules whose entries grant an import in the tree
	for _, p := range read.packages {
		importer := p.importPath(module)
		for _, f := range p.files {
			for _, spec := range f.syntax.Imports {
				importPath, err := strconv.Unquote(spec.Path.Value)
				if err != nil {
					continue
				}
				at := read.position(spec.Pos())
				switch {
				case isStandard(importPath):
				case inModule(importPath, module):
					if support[importPath] && !f.test && !support[importer] {
						problems = append(problems, problem{at, ruleTestSupport, importPath})
					}
				default:
					if grant, granted := grantFor(allowed, p.dir, importPath); granted {
						used[grant.module] = true
					} else {
						problems = append(problems, problem{at, ruleOutside, importPath})
					}
				}
			}
		}
	}
	for _, entry := range allowed {
		landed := slices.ContainsFunc(read.packages, func(p goPackage) bool { return p.dir == entry.importer })
		if landed && !used[entry.module] {
			problems = append(problems, problem{allowlistLocation, ruleUnused, entry.module})
		}
	}
	return problems
}

// grantTo is an allowlist entry for the tests: a module at v1.0.0, given to one importer, with the packages named.
func grantTo(module, importer string, packages ...string) allowedModule {
	return allowedModule{module: module, version: "v1.0.0", importer: importer, decision: "a decision",
		packages: packages}
}

func TestModuleRules(t *testing.T) {
	const header = "module " + modulePath + "\n\ngo " + goVersion + "\n"
	allowed := []allowedModule{grantTo("example.com/allowed", "atom", "example.com/allowed")}
	tests := []struct {
		name    string
		goMod   string
		allowed []allowedModule
		want    []problem
	}{
		{"clean", header, nil, nil},
		{"a comment", "// the module\n" + header, nil, nil},
		{"Go 1.26 as the go command writes it", "module " + modulePath + "\n\ngo 1.26.0\n", nil, nil},
		{"a patch version", "module " + modulePath + "\n\ngo 1.26.3\n", nil,
			[]problem{{"go.mod:3", "another Go version", "1.26.3"}}},
		{"another Go version", "module " + modulePath + "\n\ngo 1.27\n", nil,
			[]problem{{"go.mod:3", "another Go version", "1.27"}}},
		{"another module path", "module example.com/other\n\ngo 1.26\n", nil,
			[]problem{{"go.mod:1", "another module path", "example.com/other"}}},
		{"a require line", header + "\nrequire example.com/other v1.0.0\n", nil,
			[]problem{{"go.mod:5", "a module the allowlist doesn't name", "example.com/other"}}},
		{"a require block", header + "\nrequire (\n\texample.com/other v1.0.0 // indirect\n)\n", nil,
			[]problem{{"go.mod:6", "a module the allowlist doesn't name", "example.com/other"}}},
		{"an allowed module", header + "\nrequire example.com/allowed v1.0.0\n", allowed, nil},
		{"an allowed module that nothing imports yet, as go get writes it",
			header + "\nrequire example.com/allowed v1.0.0 // indirect\n", allowed, nil},
		{"an allowed module at another version", header + "\nrequire example.com/allowed v1.0.1\n", allowed,
			[]problem{{"go.mod:5", "a version the allowlist doesn't pin", "example.com/allowed v1.0.1"}}},
		{"an allowed module go.mod doesn't require", header, allowed,
			[]problem{{"go.mod", "a module the allowlist names and go.mod doesn't require", "example.com/allowed"}}},
		{"a toolchain line", header + "\ntoolchain go1.26.3\n", nil,
			[]problem{{"go.mod:5", "a directive the module doesn't use", "toolchain"}}},
		{"a replace line", header + "\nreplace example.com/other => ../fork\n", nil,
			[]problem{{"go.mod:5", "a directive the module doesn't use", "replace"}}},
		{"empty", "", nil, []problem{{"go.mod", "no module line", ""}, {"go.mod", "no go line", ""}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := moduleProblems(test.goMod, test.allowed); !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", got, test.want)
			}
		})
	}
}

func TestSumRules(t *testing.T) {
	const header = "module " + modulePath + "\n\ngo " + goVersion + "\n"
	const goMod = header + "\nrequire example.com/text v1.2.0\n"
	files := "h1:" + base64.StdEncoding.EncodeToString(make([]byte, 32))
	manifest := "h1:" + base64.StdEncoding.EncodeToString(append(make([]byte, 31), 1))
	tests := []struct {
		name  string
		goMod string
		goSum string
		want  []problem
	}{
		{"pinned", goMod, "example.com/text v1.2.0 " + files + "\nexample.com/text v1.2.0/go.mod " + manifest + "\n",
			nil},
		{"nothing required, no go.sum", header, "", nil},
		{"no go.sum", goMod, "", []problem{
			{"go.sum", ruleNoSum, "example.com/text v1.2.0"}, {"go.sum", ruleNoSum, "example.com/text v1.2.0/go.mod"},
		}},
		{"only go.mod's hash, as a graph that doesn't load the module keeps it", goMod,
			"example.com/text v1.2.0/go.mod " + manifest + "\n",
			[]problem{{"go.sum", ruleNoSum, "example.com/text v1.2.0"}}},
		{"another version's hashes", goMod,
			"example.com/text v1.1.0 " + files + "\nexample.com/text v1.1.0/go.mod " + manifest + "\n", []problem{
				{"go.sum", ruleNoSum, "example.com/text v1.2.0"}, {"go.sum", ruleNoSum, "example.com/text v1.2.0/go.mod"},
			}},
		{"a hash that isn't h1", goMod,
			"example.com/text v1.2.0 h2:" + files[3:] + "\nexample.com/text v1.2.0/go.mod " + manifest + "\n",
			[]problem{{"go.sum", ruleNoSum, "example.com/text v1.2.0"}}},
		{"a cut-short hash", goMod,
			"example.com/text v1.2.0 " + files[:20] + "\nexample.com/text v1.2.0/go.mod " + manifest + "\n",
			[]problem{{"go.sum", ruleNoSum, "example.com/text v1.2.0"}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := sumProblems(test.goMod, test.goSum); !slices.Equal(got, test.want) {
				t.Errorf("got %v\nwant %v", got, test.want)
			}
		})
	}
}

func TestWorkspaceRules(t *testing.T) {
	tests := []struct {
		name   string
		goWork string
		want   []problem
	}{
		{"clean", "go 1.26\n\nuse ./relay\n", nil},
		{"a use block", "go 1.26\n\nuse (\n\t./relay\n)\n", nil},
		{"Go 1.26 as the go command writes it", "go 1.26.0\n\nuse ./relay\n", nil},
		{"another Go version", "go 1.25\n\nuse ./relay\n", []problem{{"go.work:1", "another Go version", "1.25"}}},
		{"another module", "go 1.26\n\nuse ./relay\nuse ./other\n",
			[]problem{{"go.work", "uses other than ./relay alone", "./relay ./other"}}},
		{"a replace line", "go 1.26\n\nuse ./relay\nreplace example.com/a => ../a\n",
			[]problem{{"go.work:4", "a directive the workspace doesn't use", "replace"}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := workspaceProblems(test.goWork); !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", got, test.want)
			}
		})
	}
}

func TestModuleFiles(t *testing.T) {
	goMod, err := readFile("go.mod")
	if err != nil {
		t.Fatal(err)
	}
	for _, p := range moduleProblems(goMod, allowedModules()) {
		t.Error(p)
	}
	goSum, err := readFile("go.sum")
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		t.Fatal(err)
	}
	for _, p := range sumProblems(goMod, goSum) {
		t.Error(p)
	}
	goWork, err := readFile("../go.work")
	if err != nil {
		t.Fatal(err)
	}
	for _, p := range workspaceProblems(goWork) {
		t.Error(p)
	}
}

func TestDependencyRules(t *testing.T) {
	// What the granted fixture breaks under the owner's grants: the imports no entry gives their package.
	ownerGrants := []problem{
		{"fold/fold.go:5", ruleOutside, "github.com/decred/dcrd/dcrec/secp256k1/v4"},
		{"fold/fold.go:6", ruleOutside, "golang.org/x/text/transform"},
		{"nostr/nostr.go:5", ruleOutside, "github.com/decred/dcrd/dcrec/secp256k1/v4"},
		{"nostr/nostr.go:6", ruleOutside, "golang.org/x/crypto/chacha20"},
		{"nostr/nostr.go:7", ruleOutside, "golang.org/x/text/unicode/norm"},
		{"seal/seal.go:6", ruleOutside, "github.com/decred/dcrd/dcrec/secp256k1/v4/ecdsa"},
		{"seal/seal.go:7", ruleOutside, "github.com/decred/dcrd/dcrec/secp256k1/v4/schnorr"},
		{"seal/seal.go:9", ruleOutside, "golang.org/x/crypto/chacha20poly1305"},
		{"seal/seal.go:10", ruleOutside, "golang.org/x/text/unicode/norm"},
	}
	tests := []struct {
		name    string
		fixture string
		allowed []allowedModule
		want    []problem
	}{
		{"clean", "clean", nil, nil},
		{"none allowed", "outside", nil, []problem{
			{"atom/atom.go:5", ruleOutside, "example.com/fixtures/lookalike"},
			{"atom/atom.go:6", ruleOutside, "example.com/other/thing"},
			{"atom/atom.go:7", ruleOutside, "golang.org/x/text/unicode/norm"},
			{"atom/atom_test.go:3", ruleOutside, "example.com/other/thing"},
			{"cgo/cgo.go:4", ruleOutside, "C"},
			{"molecule/molecule.go:4", ruleOutside, "example.com/other/thing"},
		}},
		{"one allowed, to its tests too", "outside", []allowedModule{
			grantTo("example.com/other", "atom", "example.com/other/thing"),
		}, []problem{
			{"atom/atom.go:5", ruleOutside, "example.com/fixtures/lookalike"},
			{"atom/atom.go:7", ruleOutside, "golang.org/x/text/unicode/norm"},
			{"cgo/cgo.go:4", ruleOutside, "C"},
			{"molecule/molecule.go:4", ruleOutside, "example.com/other/thing"},
		}},
		{"each allowed to one package", "outside", []allowedModule{
			grantTo("golang.org/x/text", "atom", "golang.org/x/text/unicode/norm"),
			grantTo("example.com/other", "molecule", "example.com/other/thing"),
		}, []problem{
			{"atom/atom.go:5", ruleOutside, "example.com/fixtures/lookalike"},
			{"atom/atom.go:6", ruleOutside, "example.com/other/thing"},
			{"atom/atom_test.go:3", ruleOutside, "example.com/other/thing"},
			{"cgo/cgo.go:4", ruleOutside, "C"},
		}},
		{"an entry without its decision", "clean", []allowedModule{
			{module: "example.com/other", version: "v1.0.0", importer: "coming", packages: []string{"example.com/other"}},
		}, []problem{
			{allowlistLocation, ruleIncomplete, "example.com/other"},
		}},
		{"a module given to two packages", "clean", []allowedModule{
			grantTo("example.com/other", "coming", "example.com/other/thing"),
			grantTo("example.com/other", "later", "example.com/other/thing"),
		}, []problem{
			{allowlistLocation, ruleTwoImporters, "example.com/other"},
		}},
		{"an entry made before its package lands", "clean", []allowedModule{
			grantTo("example.com/other", "coming", "example.com/other/thing"),
		}, nil},
		{"an entry its package doesn't use, though the package is in the tree", "granted", slices.Concat(
			allowedModules(), []allowedModule{grantTo("example.com/other", "nostr", "example.com/other/thing")},
		), slices.Concat(ownerGrants, []problem{{allowlistLocation, ruleUnused, "example.com/other"}})},
		{"an entry without its version or packages", "clean", []allowedModule{
			{module: "example.com/other", importer: "coming", decision: "a decision"},
		}, []problem{
			{allowlistLocation, ruleIncomplete, "example.com/other"},
		}},
		{"an entry with a package of another module", "clean", []allowedModule{
			grantTo("example.com/other", "coming", "example.com/other/thing", "example.com/otherwise/thing"),
		}, []problem{
			{allowlistLocation, ruleForeign, "example.com/otherwise/thing"},
		}},
		{"a package of an allowed module its entry doesn't give", "outside", []allowedModule{
			grantTo("example.com/other", "atom", "example.com/other/else"),
		}, []problem{
			{"atom/atom.go:5", ruleOutside, "example.com/fixtures/lookalike"},
			{"atom/atom.go:6", ruleOutside, "example.com/other/thing"},
			{"atom/atom.go:7", ruleOutside, "golang.org/x/text/unicode/norm"},
			{"atom/atom_test.go:3", ruleOutside, "example.com/other/thing"},
			{"cgo/cgo.go:4", ruleOutside, "C"},
			{"molecule/molecule.go:4", ruleOutside, "example.com/other/thing"},
			{allowlistLocation, ruleUnused, "example.com/other"},
		}},
		{"the owner's grants", "granted", allowedModules(), ownerGrants},
		{"test support outside a test, as each package's doc comment says", "testsupport", nil, []problem{
			{"atom/atom.go:5", ruleTestSupport, "example.com/fixture/fakes"},
			{"atom/atom.go:7", ruleTestSupport, "example.com/fixture/nostr/nostrtest"},
			{"atom/atom.go:10", ruleTestSupport, "example.com/fixture/testkit"},
			{"helpers/helpers.go:6", ruleUnmarked, "testing"},
			{"misspelled/misspelled.go:4", ruleTestSupportLine, "test support"},
			{"seal/sealtest", ruleUnmarked, "a folder named for seal's tests"},
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			read, err := readTree(filepath.Join("testdata", "deps", test.fixture))
			if err != nil {
				t.Fatal(err)
			}
			got := sortedProblems(dependencyProblems(read, fixtureModule, test.allowed))
			if want := sortedProblems(test.want); !slices.Equal(got, want) {
				t.Errorf("got %v\nwant %v", got, want)
			}
		})
	}
}

func TestGrantDecisions(t *testing.T) {
	// The owner's decisions behind the grants: 2a, option i (23 Dec 2026), Normalization Form KC from the Go team's
	// x/text for the fold; 2b, option i (23 Dec 2026), the secp256k1 curve from decred's module for the package that
	// holds secret keys, with ChaCha20 from the Go team's x/crypto, the default he kept on 24 Dec 2026 over writing it
	// here. Each is pinned at the version he approved.
	tests := []struct {
		importer, importPath, version, decision string
	}{
		{"fold", "golang.org/x/text/unicode/norm", "v0.45.0", "decision 2a, option i"},
		{"seal", "github.com/decred/dcrd/dcrec/secp256k1/v4", "v4.4.1", "decision 2b, option i"},
		{"seal", "golang.org/x/crypto/chacha20", "v0.48.0", "decision 2b, option i"},
	}
	for _, test := range tests {
		t.Run(test.importPath, func(t *testing.T) {
			grant, granted := grantFor(allowedModules(), test.importer, test.importPath)
			if !granted || grant.version != test.version || !strings.HasPrefix(grant.decision, test.decision) {
				t.Errorf("got %v, %s, %q; want %s, %q", granted, grant.version, grant.decision, test.version,
					test.decision)
			}
		})
	}
}

func TestDependencies(t *testing.T) {
	read, err := readTree(moduleRoot)
	if err != nil {
		t.Fatal(err)
	}
	for _, p := range dependencyProblems(read, modulePath, allowedModules()) {
		t.Error(p)
	}
}
