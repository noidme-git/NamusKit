package layout

import (
	"go/ast"
	"path"
	"path/filepath"
	"slices"
	"strconv"
	"testing"
)

// The secrets rule. Package keyfile alone reads a secret from its file: it refuses a file others may read, and keeps
// the bytes from printing. So the path of a secret's file, which a profile names with "#secret:name" and the
// instance maps to a file, goes nowhere else. Two things give one. A Scope's SecretPath gives a secret's path: any
// other package may call it only to learn whether the instance names a secret, its path dropped (`_, err :=
// scope.SecretPath(secret)`). A field named Secrets holds the paths themselves, by name: only the packages that
// declare and carry them read its values, config, whose Scope holds them, and instance, whose file names them; any
// other package may give the map whole, add to it and range over its names. Tests may read a path as they like.

// The rule a package breaks by reading a secret's path, as its problem names it.
const ruleSecretPath = "a secret's path read outside keyfile"

// secretReader is the folder of the one package that reads secrets' files.
const secretReader = "keyfile"

// secretCarriers lists the folders of the packages that declare secrets' paths and carry them to keyfile.
func secretCarriers() []string {
	return []string{"config", "instance"}
}

// importedNames lists the names a file imports packages by: each import's own name, or the last element of its path.
func importedNames(f goFile) []string {
	var names []string
	for _, spec := range f.syntax.Imports {
		imported, err := strconv.Unquote(spec.Path.Value)
		switch {
		case err != nil:
		case spec.Name != nil:
			names = append(names, spec.Name.Name)
		default:
			names = append(names, path.Base(imported))
		}
	}
	return names
}

// isBlank reports whether an expression is the blank identifier.
func isBlank(expression ast.Expr) bool {
	name, isName := expression.(*ast.Ident)
	return isName && name.Name == "_"
}

// isSecretPathCall reports whether a call is a value's SecretPath method, as a Scope's is: not a name of a package
// the file imports by one of packages, as a conversion to instance.SecretPath is.
func isSecretPathCall(call *ast.CallExpr, packages []string) bool {
	selector, isSelector := call.Fun.(*ast.SelectorExpr)
	if !isSelector || selector.Sel.Name != "SecretPath" {
		return false
	}
	pkg, isName := selector.X.(*ast.Ident)
	return !isName || !slices.Contains(packages, pkg.Name)
}

// isSecretsField reports whether an expression is a field named Secrets, which holds secrets' paths by name.
func isSecretsField(expression ast.Expr) bool {
	selector, isSelector := expression.(*ast.SelectorExpr)
	return isSelector && selector.Sel.Name == "Secrets"
}

// secretProblems checks every non-test file of the tree against the secrets rule.
func secretProblems(read tree) []problem {
	var problems []problem
	for _, p := range read.packages {
		if p.dir == secretReader {
			continue
		}
		carries := slices.Contains(secretCarriers(), p.dir)
		for _, f := range p.files {
			if f.test {
				continue
			}
			packages := importedNames(f)
			dropped := map[*ast.CallExpr]bool{}  // calls whose first result goes to the blank identifier
			written := map[*ast.IndexExpr]bool{} // a map's elements assigned to, which reads nothing
			ast.Inspect(f.syntax, func(node ast.Node) bool {
				switch n := node.(type) {
				case *ast.AssignStmt:
					if call, isCall := n.Rhs[0].(*ast.CallExpr); isCall && len(n.Rhs) == 1 && isBlank(n.Lhs[0]) {
						dropped[call] = true
					}
					for _, target := range n.Lhs {
						if element, isElement := target.(*ast.IndexExpr); isElement {
							written[element] = true
						}
					}
				case *ast.ValueSpec:
					if len(n.Values) == 1 && n.Names[0].Name == "_" {
						if call, isCall := n.Values[0].(*ast.CallExpr); isCall {
							dropped[call] = true
						}
					}
				case *ast.CallExpr:
					if isSecretPathCall(n, packages) && !dropped[n] {
						problems = append(problems, problem{read.position(n.Pos()), ruleSecretPath, "SecretPath"})
					}
				case *ast.IndexExpr:
					if !carries && isSecretsField(n.X) && !written[n] {
						problems = append(problems, problem{read.position(n.Pos()), ruleSecretPath, "Secrets[…]"})
					}
				case *ast.RangeStmt:
					if !carries && isSecretsField(n.X) && n.Value != nil && !isBlank(n.Value) {
						problems = append(problems, problem{read.position(n.Pos()), ruleSecretPath,
							"range over Secrets"})
					}
				}
				return true
			})
		}
	}
	return problems
}

func TestSecretRules(t *testing.T) {
	tests := []struct {
		name string
		want []problem
	}{
		{"clean", nil},
		{"leaky", []problem{
			{"profile/options.go:15", ruleSecretPath, "SecretPath"},
			{"profile/options.go:21", ruleSecretPath, "SecretPath"},
			{"reader/reader.go:15", ruleSecretPath, "Secrets[…]"},
			{"reader/reader.go:21", ruleSecretPath, "range over Secrets"},
			{"reader/reader.go:30", ruleSecretPath, "SecretPath"},
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			read, err := readTree(filepath.Join("testdata", "secrets", test.name))
			if err != nil {
				t.Fatal(err)
			}
			got, want := sortedProblems(secretProblems(read)), sortedProblems(test.want)
			if !slices.Equal(got, want) {
				t.Errorf("got %v\nwant %v", got, want)
			}
		})
	}
}

func TestSecrets(t *testing.T) {
	read, err := readTree(moduleRoot)
	if err != nil {
		t.Fatal(err)
	}
	if !slices.ContainsFunc(read.packages, func(p goPackage) bool { return p.dir == secretReader }) {
		t.Fatalf("read no %s package from %s", secretReader, moduleRoot)
	}
	for _, p := range secretProblems(read) {
		t.Error(p)
	}
}
