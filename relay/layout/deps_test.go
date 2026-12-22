package layout

import (
	"fmt"
	"slices"
	"strings"
	"testing"
)

// The dependency rules. The module is written for one Go version and uses the standard library only, so go.mod
// declares the module, its Go version and nothing else but a require line for a module the allowlist names; go.work,
// at the repository's root, uses ./relay alone, so go test ./relay/... runs from there and SwiftPM never reads relay/.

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
			if version := firstArgument(d); version != goVersion {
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
			if version := firstArgument(d); version != goVersion {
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
		{"another Go version", "module " + modulePath + "\n\ngo 1.26.3\n",
			[]problem{{"go.mod:3", "another Go version", "1.26.3"}}},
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
