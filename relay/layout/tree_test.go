package layout

import (
	"go/ast"
	"go/parser"
	"go/token"
	"io/fs"
	"os"
	"path"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
)

// The module's path, as go.mod declares it and every package in it is imported by.
const modulePath = "github.com/noidme-git/NamusKit/relay"

// The Go version the module is written for, as go.mod and go.work declare it.
const goVersion = "1.26"

// isGoVersion reports whether a go line names the module's Go version: as written, or as the go command writes it
// when it changes go.mod (1.26.0). A patch version would refuse the earlier toolchains of the same release.
func isGoVersion(version string) bool {
	return version == goVersion || version == goVersion+".0"
}

// The module's root, relay/, seen from this package's folder, where go test runs its tests.
const moduleRoot = ".."

// problem is one way the tree breaks a layout rule: where (a file and line, or a package's folder), which rule, and
// what broke it (an import path, a call, a directive). It never holds a file's contents.
type problem struct {
	at, rule, what string
}

// String renders the problem as one line of a test's failure.
func (p problem) String() string {
	return p.at + ": " + p.rule + ": " + p.what
}

// sortedProblems sorts problems by where they are, then rule, then what, so two lists compare in one order.
func sortedProblems(problems []problem) []problem {
	slices.SortFunc(problems, func(a, b problem) int { return strings.Compare(a.String(), b.String()) })
	return problems
}

// readFile reads a file under the module's root, given with slashes.
func readFile(name string) (string, error) {
	data, err := os.ReadFile(filepath.Join(moduleRoot, filepath.FromSlash(name)))
	return string(data), err
}

// goFile is one Go file of a package, parsed with its comments.
type goFile struct {
	name   string // its path under the tree's root, with slashes
	test   bool   // a _test.go file
	syntax *ast.File
}

// goPackage is one folder of Go files.
type goPackage struct {
	dir   string // its folder under the tree's root, with slashes; "." for the root
	files []goFile
}

// importPath is the package's import path in a module with the given path.
func (p goPackage) importPath(module string) string {
	if p.dir == "." {
		return module
	}
	return module + "/" + p.dir
}

// docLine is one line of a package's doc comment, without its comment marker and the spaces around it, and where it
// is.
type docLine struct {
	text string
	at   token.Pos
}

// docLines lists the lines of the doc comments of a package's non-test files, which say what the package is: its
// level, and whether it is test support. A test file's comment doesn't count.
func (p goPackage) docLines() []docLine {
	var lines []docLine
	for _, f := range p.files {
		if f.test || f.syntax.Doc == nil {
			continue
		}
		for _, line := range f.syntax.Doc.List {
			lines = append(lines, docLine{strings.TrimSpace(strings.TrimPrefix(line.Text, "//")), line.Slash})
		}
	}
	return lines
}

// tree is every Go package under a root, parsed, with the positions of what's in them.
type tree struct {
	positions *token.FileSet
	packages  []goPackage
}

// position renders a place in one of the tree's files as its path under the root and its line.
func (t tree) position(at token.Pos) string {
	p := t.positions.Position(at)
	return p.Filename + ":" + strconv.Itoa(p.Line)
}

// readTree parses every Go file under root, folder by folder, as the go command finds packages: it skips testdata
// and vendor folders and those whose names start with "." or "_". It reads every file whatever its build
// constraints, so a file built only for another system is checked too.
func readTree(root string) (tree, error) {
	read := tree{positions: token.NewFileSet()}
	byDir := map[string]int{}
	err := filepath.WalkDir(root, func(file string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		name := entry.Name()
		if entry.IsDir() {
			if file != root && (name == "testdata" || name == "vendor" || strings.HasPrefix(name, ".") ||
				strings.HasPrefix(name, "_")) {
				return filepath.SkipDir
			}
			return nil
		}
		if !strings.HasSuffix(name, ".go") || strings.HasPrefix(name, ".") || strings.HasPrefix(name, "_") ||
			!entry.Type().IsRegular() {
			return nil
		}
		relative, err := filepath.Rel(root, file)
		if err != nil {
			return err
		}
		relative = filepath.ToSlash(relative)
		source, err := os.ReadFile(file)
		if err != nil {
			return err
		}
		syntax, err := parser.ParseFile(read.positions, relative, source, parser.ParseComments|parser.SkipObjectResolution)
		if err != nil {
			return err
		}
		dir := path.Dir(relative)
		index, known := byDir[dir]
		if !known {
			index = len(read.packages)
			byDir[dir] = index
			read.packages = append(read.packages, goPackage{dir: dir})
		}
		read.packages[index].files = append(read.packages[index].files,
			goFile{name: relative, test: strings.HasSuffix(name, "_test.go"), syntax: syntax})
		return nil
	})
	return read, err
}
