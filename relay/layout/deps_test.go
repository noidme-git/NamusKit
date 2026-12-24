package layout

import (
	"fmt"
	"path"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"testing"
)

// The dependency rules. The module is written for one Go version and uses the standard library only, so go.mod
// declares the module, its Go version and nothing else but a require line for a module the allowlist names; go.work,
// at the repository's root, uses ./relay alone, so go test ./relay/... runs from there and SwiftPM never reads relay/.
// A package imports only the standard library, the module's own packages, and a module the allowlist gives it; and
// test support (fakes, a manual clock, fixtures) is imported only by tests and by other test support.

// The rules an import or the allowlist can break, as their problems name them.
const (
	ruleOutside       = "an import from outside the standard library and the module"
	ruleTestSupport   = "test support outside a test"
	ruleIncomplete    = "an allowlist entry without its module, importer or decision"
	ruleTwoImporters  = "a module the allowlist gives more than one package"
	ruleGoneImporter  = "an allowlist entry for a package the tree doesn't have"
	allowlistLocation = "allowlist"
)

// allowedModule is a module from outside the standard library the module may use: the one package that may import
// it, as a folder under relay/ with slashes, and the owner's decision behind it.
type allowedModule struct {
	module, importer, decision string
}

// allowedModules lists every module from outside the standard library the module may use. It is empty: an entry
// comes only with the owner's decision, which it names.
func allowedModules() []allowedModule {
	return nil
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

// moduleProblems checks go.mod's text: the module's path, its Go version, and a require line only for a module the
// allowlist names. Any other directive is a problem: a toolchain line names another Go version, and a replace,
// exclude, tool or godebug line changes what the module builds with.
func moduleProblems(goMod string, allowed []allowedModule) []problem {
	var problems []problem
	hasModule, hasVersion := false, false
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
			module := firstArgument(d)
			if !slices.ContainsFunc(allowed, func(a allowedModule) bool { return a.module == module }) {
				problems = append(problems, problem{at, "a module the allowlist doesn't name", module})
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

// isStandard reports whether an import path names a standard library package: its first element has no dot. "C",
// which calls C through cgo, is not one.
func isStandard(importPath string) bool {
	first, _, _ := strings.Cut(importPath, "/")
	return importPath != "C" && !strings.Contains(first, ".")
}

// isTestSupport reports whether a package, by its import path or folder, is test support: fakes, a manual clock or
// fixtures that only tests use. A new test-support package joins this list.
func isTestSupport(importPath string) bool {
	return slices.Contains([]string{"testkit", "nostrtest", "policytest", "contracttest", "followtest", "vectors",
		"blobstoretest"}, path.Base(importPath))
}

// inModule reports whether an import path is a module's own package, or one of the module's packages.
func inModule(importPath, module string) bool {
	return importPath == module || strings.HasPrefix(importPath, module+"/")
}

// allowlistProblems checks that every allowlist entry is whole, gives its module to one package, and names a
// package the tree has.
func allowlistProblems(read tree, allowed []allowedModule) []problem {
	var problems []problem
	for index, entry := range allowed {
		switch {
		case entry.module == "" || entry.importer == "" || entry.decision == "":
			problems = append(problems, problem{allowlistLocation, ruleIncomplete, entry.module})
		case slices.ContainsFunc(allowed[:index], func(a allowedModule) bool { return a.module == entry.module }):
			problems = append(problems, problem{allowlistLocation, ruleTwoImporters, entry.module})
		case !slices.ContainsFunc(read.packages, func(p goPackage) bool { return p.dir == entry.importer }):
			problems = append(problems, problem{allowlistLocation, ruleGoneImporter, entry.importer})
		}
	}
	return problems
}

// dependencyProblems checks every import in the tree, and the allowlist, against the dependency rules.
func dependencyProblems(read tree, module string, allowed []allowedModule) []problem {
	problems := allowlistProblems(read, allowed)
	for _, p := range read.packages {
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
					if isTestSupport(importPath) && !f.test && !isTestSupport(p.dir) {
						problems = append(problems, problem{at, ruleTestSupport, importPath})
					}
				case !slices.ContainsFunc(allowed, func(a allowedModule) bool {
					return inModule(importPath, a.module) && a.importer == p.dir
				}):
					problems = append(problems, problem{at, ruleOutside, importPath})
				}
			}
		}
	}
	return problems
}

func TestModuleRules(t *testing.T) {
	const header = "module " + modulePath + "\n\ngo " + goVersion + "\n"
	allowed := []allowedModule{{module: "example.com/allowed", importer: "atom", decision: "a decision"}}
	tests := []struct {
		name  string
		goMod string
		want  []problem
	}{
		{"clean", header, nil},
		{"a comment", "// the module\n" + header, nil},
		{"Go 1.26 as the go command writes it", "module " + modulePath + "\n\ngo 1.26.0\n", nil},
		{"a patch version", "module " + modulePath + "\n\ngo 1.26.3\n",
			[]problem{{"go.mod:3", "another Go version", "1.26.3"}}},
		{"another Go version", "module " + modulePath + "\n\ngo 1.27\n",
			[]problem{{"go.mod:3", "another Go version", "1.27"}}},
		{"another module path", "module example.com/other\n\ngo 1.26\n",
			[]problem{{"go.mod:1", "another module path", "example.com/other"}}},
		{"a require line", header + "\nrequire example.com/other v1.0.0\n",
			[]problem{{"go.mod:5", "a module the allowlist doesn't name", "example.com/other"}}},
		{"a require block", header + "\nrequire (\n\texample.com/other v1.0.0 // indirect\n)\n",
			[]problem{{"go.mod:6", "a module the allowlist doesn't name", "example.com/other"}}},
		{"an allowed module", header + "\nrequire example.com/allowed v1.0.0\n", nil},
		{"a toolchain line", header + "\ntoolchain go1.26.3\n",
			[]problem{{"go.mod:5", "a directive the module doesn't use", "toolchain"}}},
		{"a replace line", header + "\nreplace example.com/allowed => ../fork\n",
			[]problem{{"go.mod:5", "a directive the module doesn't use", "replace"}}},
		{"empty", "", []problem{{"go.mod", "no module line", ""}, {"go.mod", "no go line", ""}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := moduleProblems(test.goMod, allowed); !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", got, test.want)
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
	goWork, err := readFile("../go.work")
	if err != nil {
		t.Fatal(err)
	}
	for _, p := range workspaceProblems(goWork) {
		t.Error(p)
	}
}

func TestDependencyRules(t *testing.T) {
	const decision = "a decision"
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
		{"one allowed, to its tests too", "outside", []allowedModule{{"example.com/other", "atom", decision}}, []problem{
			{"atom/atom.go:5", ruleOutside, "example.com/fixtures/lookalike"},
			{"atom/atom.go:7", ruleOutside, "golang.org/x/text/unicode/norm"},
			{"cgo/cgo.go:4", ruleOutside, "C"},
			{"molecule/molecule.go:4", ruleOutside, "example.com/other/thing"},
		}},
		{"each allowed to one package", "outside", []allowedModule{
			{"golang.org/x/text", "atom", decision}, {"example.com/other", "molecule", decision},
		}, []problem{
			{"atom/atom.go:5", ruleOutside, "example.com/fixtures/lookalike"},
			{"atom/atom.go:6", ruleOutside, "example.com/other/thing"},
			{"atom/atom_test.go:3", ruleOutside, "example.com/other/thing"},
			{"cgo/cgo.go:4", ruleOutside, "C"},
		}},
		{"an entry without its decision", "clean", []allowedModule{{"example.com/other", "atom", ""}}, []problem{
			{allowlistLocation, ruleIncomplete, "example.com/other"},
		}},
		{"a module given to two packages", "clean", []allowedModule{
			{"example.com/other", "atom", decision}, {"example.com/other", "molecule", decision},
		}, []problem{
			{allowlistLocation, ruleTwoImporters, "example.com/other"},
		}},
		{"an entry for a package the tree doesn't have", "clean", []allowedModule{
			{"example.com/other", "gone", decision},
		}, []problem{
			{allowlistLocation, ruleGoneImporter, "gone"},
		}},
		{"test support outside a test", "testsupport", nil, []problem{
			{"atom/atom.go:5", ruleTestSupport, "example.com/fixture/contract/contracttest"},
			{"atom/atom.go:6", ruleTestSupport, "example.com/fixture/follow/followtest"},
			{"atom/atom.go:7", ruleTestSupport, "example.com/fixture/nostr/nostrtest"},
			{"atom/atom.go:8", ruleTestSupport, "example.com/fixture/policy/policytest"},
			{"atom/atom.go:9", ruleTestSupport, "example.com/fixture/testkit"},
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

func TestDependencies(t *testing.T) {
	read, err := readTree(moduleRoot)
	if err != nil {
		t.Fatal(err)
	}
	for _, p := range dependencyProblems(read, modulePath, allowedModules()) {
		t.Error(p)
	}
}
