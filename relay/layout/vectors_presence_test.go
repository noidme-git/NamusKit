package layout

import (
	"go/ast"
	"go/token"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/vectors"
)

// The vectors' presence rules. The kit writes the contract's vectors, an area a file, and lists every area in
// relay-vectors/MANIFEST.json; each is read on the relay's side too, by a Go test that calls the vectors package's
// Require with the area's name in quotes, so the relay and the kit can't drift apart on an area unseen. An area no Go
// test reads yet is on the kit-only list below, with the reason; the list names only areas the manifest lists and no Go
// test reads, so it can't fall behind the tests. A test reads an area the manifest lists with Require, never Load,
// which would skip the test unseen were the area gone. A call that names its area any other way, or a package other
// than the module's vectors, reads nothing here.

// The rules the tests and the kit-only list can break, as their problems name them.
const (
	ruleUnreadArea     = "an area no Go test reads"
	ruleLoadedArea     = "an area the kit wrote, read with Load"
	ruleKitOnlyRead    = "a kit-only area a Go test reads"
	ruleKitOnlyUnknown = "a kit-only area the manifest doesn't list"
	ruleKitOnlyReason  = "a kit-only area without its reason"
	kitOnlyLocation    = "kit-only list"
)

// kitOnlyArea is an area of the kit's vectors that no Go test reads yet, and the reason.
type kitOnlyArea struct {
	area, reason string
}

// kitOnlyAreas lists the areas of the kit's vectors that no Go test reads yet, each with the reason.
func kitOnlyAreas() []kitOnlyArea {
	return []kitOnlyArea{
		{"attest-client-data", "its Go reader comes with the gate's App Attest login check, when that moves into " +
			"the module"},
		{"push-passes", "its Go reader comes with the push relay, which reads its passes and lines, when that " +
			"moves into the module; the module holds only the side that sends a push relay its requests"},
		{"store-rules", "strfry applies these, keeping events and answering as NIP-01, NIP-09 and NIP-40 say; " +
			"the strfry harness's untagged facts test reads them once it lands"},
	}
}

// vectorRead is a call that reads an area of the kit's vectors: the area it names, where the call is, and whether it
// reads with Load rather than Require.
type vectorRead struct {
	area, at string
	load     bool
}

// vectorReads finds the tree's reads of the kit's vectors: each call of Require or Load of module's vectors package,
// under the name the file imports it by, whose area is text in quotes.
func vectorReads(read tree, module string) []vectorRead {
	var reads []vectorRead
	for _, p := range read.packages {
		for _, f := range p.files {
			name := importName(f.syntax, module+"/vectors")
			if name == "" {
				continue
			}
			ast.Inspect(f.syntax, func(node ast.Node) bool {
				call, isCall := node.(*ast.CallExpr)
				if !isCall || len(call.Args) != 2 {
					return true
				}
				selector, isSelector := call.Fun.(*ast.SelectorExpr)
				if !isSelector || selector.Sel.Name != "Require" && selector.Sel.Name != "Load" {
					return true
				}
				pkg, isName := selector.X.(*ast.Ident)
				literal, isLiteral := call.Args[1].(*ast.BasicLit)
				if !isName || pkg.Name != name || !isLiteral || literal.Kind != token.STRING {
					return true
				}
				if area, err := strconv.Unquote(literal.Value); err == nil {
					reads = append(reads, vectorRead{area, read.position(call.Pos()), selector.Sel.Name == "Load"})
				}
				return true
			})
		}
	}
	return reads
}

// importName is the name a file imports importPath by: its last element, or the name the import gives it; empty when
// the file doesn't import it, or imports it with a dot or as the blank identifier.
func importName(f *ast.File, importPath string) string {
	for _, spec := range f.Imports {
		if path, err := strconv.Unquote(spec.Path.Value); err != nil || path != importPath {
			continue
		}
		switch {
		case spec.Name == nil:
			return importPath[strings.LastIndex(importPath, "/")+1:]
		case spec.Name.Name != "." && spec.Name.Name != "_":
			return spec.Name.Name
		}
	}
	return ""
}

// presenceProblems checks the areas the manifest lists against the tree's reads of them, and the kit-only list against
// both.
func presenceProblems(read tree, module string, listed []string, kitOnly []kitOnlyArea) []problem {
	var problems []problem
	required, loaded := map[string]bool{}, map[string]bool{}
	for _, r := range vectorReads(read, module) {
		switch {
		case !slices.Contains(listed, r.area):
			continue // an area the kit hasn't written: Load skips its test, and Require fails it as it runs
		case r.load:
			loaded[r.area] = true
			problems = append(problems, problem{r.at, ruleLoadedArea, r.area})
		default:
			required[r.area] = true
		}
	}
	for _, area := range listed {
		isKitOnly := slices.ContainsFunc(kitOnly, func(k kitOnlyArea) bool { return k.area == area })
		if !required[area] && !loaded[area] && !isKitOnly {
			problems = append(problems, problem{vectors.Manifest, ruleUnreadArea, area})
		}
	}
	for _, k := range kitOnly {
		switch {
		case !slices.Contains(listed, k.area):
			problems = append(problems, problem{kitOnlyLocation, ruleKitOnlyUnknown, k.area})
		case required[k.area] || loaded[k.area]:
			problems = append(problems, problem{kitOnlyLocation, ruleKitOnlyRead, k.area})
		}
		if strings.TrimSpace(k.reason) == "" {
			problems = append(problems, problem{kitOnlyLocation, ruleKitOnlyReason, k.area})
		}
	}
	return problems
}

func TestVectorsPresenceRules(t *testing.T) {
	kitOnly := func(area, reason string) []kitOnlyArea { return []kitOnlyArea{{area, reason}} }
	const reason = "a test of its own comes later"
	tests := []struct {
		name    string
		tree    string
		listed  []string
		kitOnly []kitOnlyArea
		want    []problem
	}{
		{"each area read with Require, under any name, or kit-only", "clean",
			[]string{"fold", "geohash", "store-rules"}, kitOnly("store-rules", reason), nil},
		{"an area no test reads", "clean", []string{"fold", "geohash", "tokens"}, nil,
			[]problem{{vectors.Manifest, ruleUnreadArea, "tokens"}}},
		{"an area the kit hasn't written, read with Load", "clean", []string{"fold", "geohash"}, nil, nil},
		{"the same area, once the kit writes it", "clean", []string{"fold", "geohash", "sample"}, nil,
			[]problem{{"sample/sample_test.go:10", ruleLoadedArea, "sample"}}},
		{"a kit-only area a test reads", "clean", []string{"fold", "geohash"}, kitOnly("fold", reason),
			[]problem{{kitOnlyLocation, ruleKitOnlyRead, "fold"}}},
		{"a kit-only area the manifest doesn't list", "clean", []string{"fold", "geohash"}, kitOnly("gone", reason),
			[]problem{{kitOnlyLocation, ruleKitOnlyUnknown, "gone"}}},
		{"a kit-only area without its reason", "clean", []string{"fold", "geohash", "store-rules"},
			kitOnly("store-rules", " "), []problem{{kitOnlyLocation, ruleKitOnlyReason, "store-rules"}}},
		{"calls that read no area: another package's, or an area not in quotes", "calls", []string{"fold", "tokens"},
			nil, []problem{
				{"tokens/tokens_test.go:10", ruleLoadedArea, "tokens"},
				{vectors.Manifest, ruleUnreadArea, "fold"},
			}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			read, err := readTree(filepath.Join("testdata", "presence", test.tree))
			if err != nil {
				t.Fatal(err)
			}
			got := sortedProblems(presenceProblems(read, fixtureModule, test.listed, test.kitOnly))
			if want := sortedProblems(test.want); !slices.Equal(got, want) {
				t.Errorf("got %v\nwant %v", got, want)
			}
		})
	}
}

func TestVectorsPresence(t *testing.T) {
	listed := vectors.Areas(t)
	read, err := readTree(moduleRoot)
	if err != nil {
		t.Fatal(err)
	}
	if !slices.ContainsFunc(read.packages, func(p goPackage) bool { return p.dir == "layout" }) {
		t.Fatalf("read no layout package from %s", moduleRoot)
	}
	for _, p := range presenceProblems(read, modulePath, listed, kitOnlyAreas()) {
		t.Error(p)
	}
}
