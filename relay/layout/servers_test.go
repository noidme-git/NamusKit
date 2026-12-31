package layout

import (
	"go/ast"
	"go/token"
	"path"
	"path/filepath"
	"slices"
	"strconv"
	"testing"
)

// The server rule. Package httpserver alone makes an HTTP server: it refuses a bound of zero, and counts its error
// log, so every server of the relay's services keeps its bounds. Every HTTP server a package's non-test files make is
// an http.Server literal, in httpserver, that bounds what one client may hold of it: the time to send a request's
// header (ReadHeaderTimeout) and the whole request (ReadTimeout), the time to take its answer (WriteTimeout), the time
// an idle connection stays open (IdleTimeout), the bytes of a request's header (MaxHeaderBytes), and the bytes of its
// body, as its Handler is http.MaxBytesHandler's, so no route the server answers reads more, whatever that route
// bounds of its own. A bound set to the literal 0 bounds nothing. A server that can't show its bounds is refused too:
// those net/http's own functions serve on (ListenAndServe, ListenAndServeTLS, Serve and ServeTLS), one new makes, and
// one declared without a value. So is net/http imported with a dot, which hides its servers from the rule. Tests
// serve as they like.

// The rules an HTTP server can break, as their problems name them.
const (
	ruleServerBound     = "an HTTP server without a bound"
	ruleServerBody      = "an HTTP server without a body limit"
	ruleServerUnbounded = "an HTTP server that can't show its bounds"
	ruleServerOwner     = "an HTTP server outside httpserver"
)

// serverOwner is the folder of the one package that makes HTTP servers.
const serverOwner = "httpserver"

// serverBounds lists the fields of an http.Server that every server literal sets, each to something other than 0.
func serverBounds() []string {
	return []string{"ReadHeaderTimeout", "ReadTimeout", "WriteTimeout", "IdleTimeout", "MaxHeaderBytes"}
}

// serverlessServing lists net/http's functions that serve on a server of their own, which bounds nothing.
func serverlessServing() []string {
	return []string{"ListenAndServe", "ListenAndServeTLS", "Serve", "ServeTLS"}
}

// importNames lists the names f imports importPath by, and a problem under rule for an import of it with a dot,
// whose names the rule can't tell from the file's own. A blank import gives no name.
func importNames(read tree, f goFile, importPath, rule string) ([]string, []problem) {
	var names []string
	var problems []problem
	for _, spec := range f.syntax.Imports {
		if imported, err := strconv.Unquote(spec.Path.Value); err != nil || imported != importPath {
			continue
		}
		switch {
		case spec.Name == nil:
			names = append(names, path.Base(importPath))
		case spec.Name.Name == ".":
			problems = append(problems, problem{read.position(spec.Pos()), rule, importPath + " imported with a dot"})
		case spec.Name.Name != "_":
			names = append(names, spec.Name.Name)
		}
	}
	return names, problems
}

// selected reports which name of a package's an expression selects, as http.Server does, when the package is one
// the file imports by one of names; "" otherwise.
func selected(expression ast.Expr, names []string) string {
	selector, isSelector := expression.(*ast.SelectorExpr)
	if !isSelector {
		return ""
	}
	if pkg, isName := selector.X.(*ast.Ident); isName && slices.Contains(names, pkg.Name) {
		return selector.Sel.Name
	}
	return ""
}

// isZero reports whether an expression is the literal 0.
func isZero(expression ast.Expr) bool {
	literal, isLiteral := expression.(*ast.BasicLit)
	return isLiteral && literal.Kind == token.INT && literal.Value == "0"
}

// serverLiteralProblems finds what an http.Server literal leaves out: each bound it doesn't set, or sets to 0, and a
// Handler that isn't http.MaxBytesHandler's, under any name of names, those the file imports net/http by.
func serverLiteralProblems(read tree, literal *ast.CompositeLit, names []string) []problem {
	fields := map[string]ast.Expr{}
	for _, element := range literal.Elts {
		if pair, isPair := element.(*ast.KeyValueExpr); isPair {
			if key, isName := pair.Key.(*ast.Ident); isName {
				fields[key.Name] = pair.Value
			}
		}
	}
	at := read.position(literal.Pos())
	var problems []problem
	for _, bound := range serverBounds() {
		if value, set := fields[bound]; !set || isZero(value) {
			problems = append(problems, problem{at, ruleServerBound, bound})
		}
	}
	handler, isCall := fields["Handler"].(*ast.CallExpr)
	if !isCall || selected(handler.Fun, names) != "MaxBytesHandler" {
		problems = append(problems, problem{at, ruleServerBody, "Handler"})
	}
	return problems
}

// serverProblems checks every non-test file of the tree against the server rule.
func serverProblems(read tree) []problem {
	var problems []problem
	for _, p := range read.packages {
		owns := p.dir == serverOwner
		for _, f := range p.files {
			if f.test {
				continue
			}
			names, found := importNames(read, f, "net/http", ruleServerUnbounded)
			problems = append(problems, found...)
			if len(names) == 0 {
				continue
			}
			ast.Inspect(f.syntax, func(node ast.Node) bool {
				switch n := node.(type) {
				case *ast.CompositeLit:
					if selected(n.Type, names) != "Server" {
						break
					}
					if !owns {
						problems = append(problems, problem{read.position(n.Pos()), ruleServerOwner, "net/http.Server"})
					}
					problems = append(problems, serverLiteralProblems(read, n, names)...)
				case *ast.CallExpr:
					if called := selected(n.Fun, names); slices.Contains(serverlessServing(), called) {
						problems = append(problems, problem{read.position(n.Pos()), ruleServerUnbounded,
							"net/http." + called})
					}
					if made, isName := n.Fun.(*ast.Ident); isName && made.Name == "new" && len(n.Args) == 1 &&
						selected(n.Args[0], names) == "Server" {
						problems = append(problems, problem{read.position(n.Pos()), ruleServerUnbounded,
							"new(net/http.Server)"})
					}
				case *ast.ValueSpec:
					if len(n.Values) == 0 && n.Type != nil && selected(n.Type, names) == "Server" {
						for _, name := range n.Names {
							problems = append(problems, problem{read.position(name.Pos()), ruleServerUnbounded,
								"var " + name.Name + " net/http.Server"})
						}
					}
				}
				return true
			})
		}
	}
	return problems
}

func TestServerRules(t *testing.T) {
	bounds := func(at string, fields ...string) []problem {
		var problems []problem
		for _, field := range fields {
			problems = append(problems, problem{at, ruleServerBound, field})
		}
		return problems
	}
	tests := []struct {
		name string
		want []problem
	}{
		{"clean", nil},
		{"unbounded", slices.Concat(
			bounds("open/open.go:10", serverBounds()...),
			[]problem{{"open/open.go:10", ruleServerBody, "Handler"}},
			bounds("zero/zero.go:13", "ReadTimeout"),
			[]problem{{"zero/zero.go:13", ruleServerBody, "Handler"}},
			bounds("renamed/renamed.go:14", "IdleTimeout"),
			[]problem{
				{"open/open.go:10", ruleServerOwner, "net/http.Server"},
				{"zero/zero.go:13", ruleServerOwner, "net/http.Server"},
				{"renamed/renamed.go:14", ruleServerOwner, "net/http.Server"},
				{"elsewhere/elsewhere.go:13", ruleServerOwner, "net/http.Server"},
				{"renamed/renamed.go:14", ruleServerBody, "Handler"},
				{"renamed/renamed.go:25", ruleServerUnbounded, "net/http.ListenAndServe"},
				{"helpers/helpers.go:12", ruleServerUnbounded, "var plain net/http.Server"},
				{"helpers/helpers.go:16", ruleServerUnbounded, "net/http.ListenAndServe"},
				{"helpers/helpers.go:19", ruleServerUnbounded, "net/http.ListenAndServeTLS"},
				{"helpers/helpers.go:22", ruleServerUnbounded, "net/http.ServeTLS"},
				{"helpers/helpers.go:25", ruleServerUnbounded, "net/http.Serve"},
				{"helpers/helpers.go:30", ruleServerUnbounded, "new(net/http.Server)"},
				{"helpers/helpers.go:31", ruleServerUnbounded, "var local net/http.Server"},
				{"dotted/dotted.go:6", ruleServerUnbounded, "net/http imported with a dot"},
			})},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			read, err := readTree(filepath.Join("testdata", "servers", test.name))
			if err != nil {
				t.Fatal(err)
			}
			got, want := sortedProblems(serverProblems(read)), sortedProblems(test.want)
			if !slices.Equal(got, want) {
				t.Errorf("got %v\nwant %v", got, want)
			}
		})
	}
}

func TestServers(t *testing.T) {
	read, err := readTree(moduleRoot)
	if err != nil {
		t.Fatal(err)
	}
	if !slices.ContainsFunc(read.packages, func(p goPackage) bool { return p.dir == serverOwner }) {
		t.Fatalf("read no %s package from %s", serverOwner, moduleRoot)
	}
	for _, p := range serverProblems(read) {
		t.Error(p)
	}
}
