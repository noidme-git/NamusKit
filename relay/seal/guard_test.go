package seal

import (
	"go/ast"
	"go/parser"
	"go/token"
	"io/fs"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/testkit"
)

// curveModule is the import path of the curve module's package.
const curveModule = "github.com/decred/dcrd/dcrec/secp256k1/v4"

// constantTimeNames are the curve package's names this package may use: its field and scalar types, whose arithmetic
// is constant time, and DecompressY, which reads a public key.
func constantTimeNames() []string {
	return []string{"FieldVal", "ModNScalar", "DecompressY"}
}

// variableTimeUses lists, as "file:line: name", every use in the non-test Go files under root of a name of the curve
// package other than constantTimeNames, and every use of any name that ends in NonConst, the curve module's mark for
// what isn't constant time, as its scalars' InverseNonConst: the code that would let a secret's time show.
func variableTimeUses(root string) ([]string, error) {
	var found []string
	positions := token.NewFileSet()
	err := filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() || !strings.HasSuffix(path, ".go") || strings.HasSuffix(path, "_test.go") {
			return err
		}
		file, err := parser.ParseFile(positions, path, nil, parser.SkipObjectResolution)
		if err != nil {
			return err
		}
		names := map[string]bool{}
		for _, spec := range file.Imports {
			if importPath, _ := strconv.Unquote(spec.Path.Value); importPath == curveModule {
				name := "secp256k1"
				if spec.Name != nil {
					name = spec.Name.Name
				}
				names[name] = true
			}
		}
		ast.Inspect(file, func(node ast.Node) bool {
			selector, isSelector := node.(*ast.SelectorExpr)
			if !isSelector {
				return true
			}
			pkg, isName := selector.X.(*ast.Ident)
			fromCurve := isName && names[pkg.Name]
			if fromCurve && !slices.Contains(constantTimeNames(), selector.Sel.Name) ||
				!fromCurve && strings.HasSuffix(selector.Sel.Name, "NonConst") {
				relative, _ := filepath.Rel(root, positions.Position(selector.Pos()).Filename)
				line := strconv.Itoa(positions.Position(selector.Pos()).Line)
				found = append(found, filepath.ToSlash(relative)+":"+line+": "+selector.Sel.Name)
			}
			return true
		})
		return nil
	})
	return found, err
}

// The package's own code uses the curve module's constant-time parts only.
func TestUsesOnlyTheCurvesConstantTimeParts(t *testing.T) {
	found, err := variableTimeUses(".")
	if err != nil {
		t.Fatal(err)
	}
	for _, use := range found {
		t.Errorf("%s isn't constant time", use)
	}
}

func TestVariableTimeUsesFindsEachUse(t *testing.T) {
	use := func(importLine, body string) string {
		return "package p\n\nimport " + importLine + "\n\nfunc f() {\n" + body + "\n}\n"
	}
	module := strconv.Quote(curveModule)
	root := testkit.TempDir(t, map[string]string{
		"field.go":   use(module, "var v secp256k1.FieldVal\n_ = v"),
		"base.go":    use(module, "secp256k1.ScalarBaseMultNonConst(nil, nil)"),
		"alias.go":   use("curve "+module, "_ = curve.PrivKeyFromBytes"),
		"inverse.go": use(module, "var s secp256k1.ModNScalar\ns.InverseNonConst()"),
		"other.go":   use(`secp256k1 "example.com/other"`, "secp256k1.ScalarBaseMultNonConst(nil, nil)"),
		"x_test.go":  use(module, "secp256k1.ScalarMultNonConst(nil, nil, nil)"),
	})
	found, err := variableTimeUses(root)
	if err != nil {
		t.Fatal(err)
	}
	slices.Sort(found)
	want := []string{"alias.go:6: PrivKeyFromBytes", "base.go:6: ScalarBaseMultNonConst",
		"inverse.go:7: InverseNonConst", "other.go:6: ScalarBaseMultNonConst"}
	if !slices.Equal(found, want) {
		t.Errorf("variableTimeUses: got %q, want %q", found, want)
	}
}
