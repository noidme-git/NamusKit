package bip340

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

// signingCalls lists, as "file:line: name", every use of this package's functions other than Verify in the non-test
// Go files under root, outside nostrtest: the code that would sign on math/big, which only test support may do.
func signingCalls(root string) ([]string, error) {
	var found []string
	positions := token.NewFileSet()
	err := filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() && (entry.Name() == "nostrtest" || entry.Name() == "testdata") {
			return filepath.SkipDir
		}
		if entry.IsDir() || !strings.HasSuffix(path, ".go") || strings.HasSuffix(path, "_test.go") {
			return nil
		}
		file, err := parser.ParseFile(positions, path, nil, parser.SkipObjectResolution)
		if err != nil {
			return err
		}
		names := map[string]bool{}
		for _, spec := range file.Imports {
			if importPath, _ := strconv.Unquote(spec.Path.Value); !strings.HasSuffix(importPath, "/internal/bip340") {
				continue
			}
			name := "bip340"
			if spec.Name != nil {
				name = spec.Name.Name
			}
			names[name] = true
		}
		ast.Inspect(file, func(node ast.Node) bool {
			selector, isSelector := node.(*ast.SelectorExpr)
			if !isSelector {
				return true
			}
			if pkg, isName := selector.X.(*ast.Ident); isName && names[pkg.Name] && selector.Sel.Name != "Verify" {
				at := positions.Position(selector.Pos())
				relative, _ := filepath.Rel(root, at.Filename)
				found = append(found, filepath.ToSlash(relative)+":"+strconv.Itoa(at.Line)+": "+selector.Sel.Name)
			}
			return true
		})
		return nil
	})
	return found, err
}

// Sign and PublicKey take secret keys on math/big, so only test support calls them: Go's internal rule keeps every
// package outside relay/nostr from importing this one, and this test keeps relay/nostr's own code, but nostrtest's,
// to Verify.
func TestOnlyTestSupportSigns(t *testing.T) {
	found, err := signingCalls("../..") // relay/nostr
	if err != nil {
		t.Fatal(err)
	}
	for _, call := range found {
		t.Errorf("%s outside test support", call)
	}
}

func TestSigningCallsFindsEachUse(t *testing.T) {
	use := func(pkg, importPath, call string) string {
		return "package " + pkg + "\n\nimport \"" + importPath + "\"\n\nvar _ = bip340." + call + "\n"
	}
	const this = "example.com/relay/nostr/internal/bip340"
	root := testkit.TempDir(t, map[string]string{
		"verify.go":           use("p", this, "Verify"),
		"sign.go":             use("p", this, "Sign"),
		"alias.go":            "package p\n\nimport (\n\tb \"" + this + "\"\n)\n\nvar _ = b.PublicKey\n",
		"other.go":            use("p", "other.example.com/bip340", "Sign"),
		"sign_test.go":        use("p", this, "Sign"),
		"nostrtest/signer.go": use("nostrtest", this, "Sign"),
	})
	found, err := signingCalls(root)
	if err != nil {
		t.Fatal(err)
	}
	slices.Sort(found)
	if want := []string{"alias.go:7: PublicKey", "sign.go:5: Sign"}; !slices.Equal(found, want) {
		t.Errorf("signingCalls: got %q, want %q", found, want)
	}
}
