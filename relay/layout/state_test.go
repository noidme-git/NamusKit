package layout

import (
	"go/ast"
	"go/token"
	"path/filepath"
	"slices"
	"testing"
)

// The state rule. No package keeps state of its own, whatever its level: its non-test files declare no variable at the
// package's top level, but the blank identifier, which holds nothing. A refusal a package names is a constant of an
// error type of its own, and what a program keeps comes in through its constructors. Tests may keep state of their
// own.

// ruleState is the rule a variable at a package's top level breaks, as its problem names it.
const ruleState = "package-level state"

// stateProblems finds each variable a non-test file of the tree declares at its package's top level, by its name,
// but the blank identifier.
func stateProblems(read tree) []problem {
	var problems []problem
	for _, p := range read.packages {
		for _, f := range p.files {
			if f.test {
				continue
			}
			for _, declaration := range f.syntax.Decls {
				general, isGeneral := declaration.(*ast.GenDecl)
				if !isGeneral || general.Tok != token.VAR {
					continue
				}
				for _, spec := range general.Specs {
					for _, name := range spec.(*ast.ValueSpec).Names {
						if name.Name != "_" {
							problems = append(problems, problem{read.position(name.Pos()), ruleState, name.Name})
						}
					}
				}
			}
		}
	}
	return problems
}

func TestStateRules(t *testing.T) {
	tests := []struct {
		name string
		want []problem
	}{
		{"clean", nil},
		{"global", []problem{
			{"atom/atom.go:9", ruleState, "errTooLong"},
			{"atom/atom.go:12", ruleState, "count"},
			{"atom/atom.go:13", ruleState, "first"},
			{"atom/atom.go:13", ruleState, "second"},
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			read, err := readTree(filepath.Join("testdata", "state", test.name))
			if err != nil {
				t.Fatal(err)
			}
			got, want := sortedProblems(stateProblems(read)), sortedProblems(test.want)
			if !slices.Equal(got, want) {
				t.Errorf("got %v\nwant %v", got, want)
			}
		})
	}
}

func TestState(t *testing.T) {
	read, err := readTree(moduleRoot)
	if err != nil {
		t.Fatal(err)
	}
	if !slices.ContainsFunc(read.packages, func(p goPackage) bool { return p.dir == "layout" }) {
		t.Fatalf("read no layout package from %s", moduleRoot)
	}
	for _, p := range stateProblems(read) {
		t.Error(p)
	}
}
