package layout

import (
	"go/ast"
	"go/token"
	"path"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"
)

// The bounds rule. A map grows with what goes into it, so every map an organism keeps in a struct's field, which
// outlives the call that fills it, says what bounds it in a note: a paragraph of the field's comment, or of its
// struct's doc comment, that starts "Bound:". A note that goes on with "fixed" is for a map that holds a set its
// configuration or its code gives as it starts, which nothing the program is sent adds to. Any other note names a
// test, "Test" and a name, that the package's own tests declare and that shows the bound kept: the map evicting, or
// its owner refusing, past it. A struct's note covers every map it has as a field. A field's type is a map when it's
// written as one, or as a pointer to one, or names a type that is one, of its own package or another of the
// module's. Test support (the test-support line) is left out: only tests run it.

// The rule a map with no bound breaks, as its problem names it.
const ruleBound = "a map with no bound"

// boundNote starts a note that says what bounds a map.
const boundNote = "Bound:"

// boundFixed starts the rest of a note for a map that holds a fixed set.
const boundFixed = "fixed"

// testName finds the names of tests in a note.
func testName() *regexp.Regexp {
	return regexp.MustCompile(`\bTest[A-Z0-9_][A-Za-z0-9_]*`)
}

// mapTypes lists the types the tree's non-test files declare that are maps, each as its package's import path in
// module, a dot and its name.
func mapTypes(read tree, module string) map[string]bool {
	types := map[string]bool{}
	for _, p := range read.packages {
		for _, f := range p.files {
			if f.test {
				continue
			}
			for _, declaration := range f.syntax.Decls {
				general, isGeneral := declaration.(*ast.GenDecl)
				if !isGeneral || general.Tok != token.TYPE {
					continue
				}
				for _, spec := range general.Specs {
					if named := spec.(*ast.TypeSpec); isMapExpression(named.Type) {
						types[p.importPath(module)+"."+named.Name.Name] = true
					}
				}
			}
		}
	}
	return types
}

// isMapExpression reports whether a type is written as a map, or a pointer to one.
func isMapExpression(written ast.Expr) bool {
	switch t := written.(type) {
	case *ast.MapType:
		return true
	case *ast.StarExpr:
		return isMapExpression(t.X)
	case *ast.ParenExpr:
		return isMapExpression(t.X)
	}
	return false
}

// fileImports maps the names f imports packages by to their import paths: an import's own name, or its path's last
// element.
func fileImports(f goFile) map[string]string {
	imports := map[string]string{}
	for _, spec := range f.syntax.Imports {
		imported, err := strconv.Unquote(spec.Path.Value)
		if err != nil {
			continue
		}
		name := path.Base(imported)
		if spec.Name != nil {
			name = spec.Name.Name
		}
		imports[name] = imported
	}
	return imports
}

// isMapField reports whether a field's type is a map: written as one, or a pointer to one, or naming a type types
// lists, of the package at here or one f imports.
func isMapField(written ast.Expr, here string, imports map[string]string, types map[string]bool) bool {
	switch t := written.(type) {
	case *ast.StarExpr:
		return isMapField(t.X, here, imports, types)
	case *ast.ParenExpr:
		return isMapField(t.X, here, imports, types)
	case *ast.Ident:
		return types[here+"."+t.Name]
	case *ast.SelectorExpr:
		named, isIdent := t.X.(*ast.Ident)
		return isIdent && imports[named.Name] != "" && types[imports[named.Name]+"."+t.Sel.Name]
	}
	return isMapExpression(written)
}

// note is the note a comment holds that says what bounds a map, from boundNote to the end of its paragraph, with its
// lines joined by spaces; false when it holds none.
func note(comment *ast.CommentGroup) (string, bool) {
	if comment == nil {
		return "", false
	}
	var lines []string
	for line := range strings.SplitSeq(comment.Text(), "\n") {
		line = strings.TrimSpace(line)
		switch {
		case len(lines) > 0 && line == "":
			return strings.Join(lines, " "), true
		case len(lines) > 0:
			lines = append(lines, line)
		case strings.HasPrefix(line, boundNote):
			lines = append(lines, strings.TrimSpace(strings.TrimPrefix(line, boundNote)))
		}
	}
	return strings.Join(lines, " "), len(lines) > 0
}

// testsDeclared lists the tests p's test files declare, by name.
func testsDeclared(p goPackage) map[string]bool {
	declared := map[string]bool{}
	for _, f := range p.files {
		if !f.test {
			continue
		}
		for _, declaration := range f.syntax.Decls {
			if function, isFunction := declaration.(*ast.FuncDecl); isFunction && function.Recv == nil {
				declared[function.Name.Name] = true
			}
		}
	}
	return declared
}

// noteProblem is the problem a note makes for the map named what: none, the problem, false, for a note of a fixed set
// or one whose every test the package's tests declare.
func noteProblem(text, what string, declared map[string]bool) (string, bool) {
	if strings.HasPrefix(text, boundFixed) {
		return "", false
	}
	names := testName().FindAllString(text, -1)
	if len(names) == 0 {
		return what + ": a note that names no test", true
	}
	for _, name := range names {
		if !declared[name] {
			return what + ": " + name + ", which the package's tests don't declare", true
		}
	}
	return "", false
}

// structDocs maps each struct a file declares as a type to its doc comment, and to its name.
func structDocs(f goFile) (map[*ast.StructType]*ast.CommentGroup, map[*ast.StructType]string) {
	docs := map[*ast.StructType]*ast.CommentGroup{}
	names := map[*ast.StructType]string{}
	for _, declaration := range f.syntax.Decls {
		general, isGeneral := declaration.(*ast.GenDecl)
		if !isGeneral || general.Tok != token.TYPE {
			continue
		}
		for _, spec := range general.Specs {
			named := spec.(*ast.TypeSpec)
			structure, isStruct := named.Type.(*ast.StructType)
			if !isStruct {
				continue
			}
			docs[structure], names[structure] = named.Doc, named.Name.Name
			if named.Doc == nil && len(general.Specs) == 1 {
				docs[structure] = general.Doc
			}
		}
	}
	return docs, names
}

// fieldNames lists the names a field declares, as a problem names them, under the struct's name when it has one; an
// embedded field is named for its type.
func fieldNames(field *ast.Field, structure string) []string {
	var names []string
	for _, name := range field.Names {
		names = append(names, name.Name)
	}
	if len(names) == 0 {
		names = append(names, embeddedName(field.Type))
	}
	if structure != "" {
		for i := range names {
			names[i] = structure + "." + names[i]
		}
	}
	return names
}

// embeddedName is the name an embedded field takes from its type.
func embeddedName(written ast.Expr) string {
	switch t := written.(type) {
	case *ast.StarExpr:
		return embeddedName(t.X)
	case *ast.SelectorExpr:
		return t.Sel.Name
	case *ast.Ident:
		return t.Name
	}
	return "embedded"
}

// fileBoundProblems checks the maps the structs of f, a file of the package at here, keep as fields.
func fileBoundProblems(read tree, f goFile, here string, types, declared map[string]bool) []problem {
	var problems []problem
	imports := fileImports(f)
	docs, names := structDocs(f)
	ast.Inspect(f.syntax, func(node ast.Node) bool {
		structure, isStruct := node.(*ast.StructType)
		if !isStruct {
			return true
		}
		structNote, structNoted := note(docs[structure])
		for _, field := range structure.Fields.List {
			if !isMapField(field.Type, here, imports, types) {
				continue
			}
			text, noted := note(field.Doc)
			if !noted {
				text, noted = note(field.Comment)
			}
			if !noted {
				text, noted = structNote, structNoted
			}
			for _, what := range fieldNames(field, names[structure]) {
				switch found, broken := noteProblem(text, what, declared); {
				case !noted:
					problems = append(problems, problem{read.position(field.Pos()), ruleBound, what})
				case broken:
					problems = append(problems, problem{read.position(field.Pos()), ruleBound, found})
				}
			}
		}
		return true
	})
	return problems
}

// boundProblems checks every map that an organism of the tree, whose packages module's path names, keeps as a field
// against the bounds rule.
func boundProblems(read tree, module string) []problem {
	types := mapTypes(read, module)
	support, _ := testSupportPackages(read, module)
	var problems []problem
	for _, p := range read.packages {
		if level, _ := packageLevel(read, p); level != "organism" || support[p.importPath(module)] {
			continue
		}
		declared := testsDeclared(p)
		for _, f := range p.files {
			if !f.test {
				problems = append(problems, fileBoundProblems(read, f, p.importPath(module), types, declared)...)
			}
		}
	}
	return problems
}

func TestBoundRules(t *testing.T) {
	tests := []struct {
		name string
		want []problem
	}{
		{"clean", nil},
		{"unbounded", []problem{
			{"cache/cache.go:16", ruleBound, "cache.entries"},
			{"cache/cache.go:17", ruleBound, "cache.byName"},
			{"cache/cache.go:18", ruleBound, "cache.said"},
			{"cache/cache.go:19", ruleBound, "cache.shared"},
			{"cache/cache.go:20", ruleBound, "cache.left"},
			{"cache/cache.go:20", ruleBound, "cache.right"},
			{"cache/cache.go:22", ruleBound, "cache.small: a note that names no test"},
			{"cache/cache.go:24", ruleBound, "cache.tested: TestCacheForgets, which the package's tests don't declare"},
			{"cache/cache.go:27", ruleBound, "inner"},
			{"cache/cache.go:38", ruleBound, "holder.table"},
			{"cache/cache.go:45", ruleBound, "pair.first: a note that names no test"},
			{"cache/cache.go:46", ruleBound, "pair.second: a note that names no test"},
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			read, err := readTree(filepath.Join("testdata", "bounds", test.name))
			if err != nil {
				t.Fatal(err)
			}
			got, want := sortedProblems(boundProblems(read, fixtureModule)), sortedProblems(test.want)
			if !slices.Equal(got, want) {
				t.Errorf("got %v\nwant %v", got, want)
			}
		})
	}
}

func TestBounds(t *testing.T) {
	read, err := readTree(moduleRoot)
	if err != nil {
		t.Fatal(err)
	}
	for _, p := range boundProblems(read, modulePath) {
		t.Error(p)
	}
}
