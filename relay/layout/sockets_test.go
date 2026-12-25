package layout

import (
	"go/ast"
	"go/token"
	"path/filepath"
	"slices"
	"strconv"
	"testing"
)

// The socket rule. Package control alone listens on a Unix socket: it makes the socket its owner's alone (mode
// 0600), in a folder only its owner may use (mode 0700), and refuses another user's, so every control socket of the
// relay's services keeps those modes. A package's non-test files elsewhere listen on none: no net.ListenUnix or
// net.ListenUnixgram, no net.Listen or net.ListenPacket on a Unix network ("unix", "unixgram" or "unixpacket"), nor
// on a network the rule can't read, one that isn't written out as a string, which might be one; and no Listen or
// ListenPacket of a value, as a net.ListenConfig's, on a Unix network written out. Nor is net imported with a dot,
// which hides those from the rule. Tests listen as they like.

// The rule a package breaks by listening on a Unix socket, as its problem names it.
const ruleSocket = "a Unix socket outside control"

// socketOwner is the folder of the one package that listens on Unix sockets.
const socketOwner = "control"

// unixNetworks lists the networks package net listens on a Unix socket for.
func unixNetworks() []string {
	return []string{"unix", "unixgram", "unixpacket"}
}

// network reads a network a call gives as a string written out, and reports whether it's written out.
func network(argument ast.Expr) (string, bool) {
	literal, isLiteral := argument.(*ast.BasicLit)
	if !isLiteral || literal.Kind != token.STRING {
		return "", false
	}
	text, err := strconv.Unquote(literal.Value)
	return text, err == nil
}

// socketCallProblem finds the Unix socket a call listens on, under names, those its file imports net by: the problem
// it makes, and whether it makes one.
func socketCallProblem(read tree, call *ast.CallExpr, names []string) (problem, bool) {
	at := read.position(call.Pos())
	switch called := selected(call.Fun, names); called {
	case "ListenUnix", "ListenUnixgram":
		return problem{at, ruleSocket, "net." + called}, true
	case "Listen", "ListenPacket":
		if len(call.Args) == 0 {
			return problem{}, false
		}
		given, isWritten := network(call.Args[0])
		if !isWritten {
			return problem{at, ruleSocket, "net." + called + " on a network the rule can't read"}, true
		}
		if slices.Contains(unixNetworks(), given) {
			return problem{at, ruleSocket, "net." + called + "(" + strconv.Quote(given) + ")"}, true
		}
		return problem{}, false
	}
	method, isMethod := call.Fun.(*ast.SelectorExpr)
	if !isMethod || (method.Sel.Name != "Listen" && method.Sel.Name != "ListenPacket") || len(call.Args) != 3 {
		return problem{}, false
	}
	if given, isWritten := network(call.Args[1]); isWritten && slices.Contains(unixNetworks(), given) {
		return problem{at, ruleSocket, method.Sel.Name + "(" + strconv.Quote(given) + ")"}, true
	}
	return problem{}, false
}

// socketProblems checks every non-test file of the tree against the socket rule.
func socketProblems(read tree) []problem {
	var problems []problem
	for _, p := range read.packages {
		if p.dir == socketOwner {
			continue
		}
		for _, f := range p.files {
			if f.test {
				continue
			}
			names, found := importNames(read, f, "net", ruleSocket)
			problems = append(problems, found...)
			if len(names) == 0 {
				continue
			}
			ast.Inspect(f.syntax, func(node ast.Node) bool {
				if call, isCall := node.(*ast.CallExpr); isCall {
					if found, listens := socketCallProblem(read, call, names); listens {
						problems = append(problems, found)
					}
				}
				return true
			})
		}
	}
	return problems
}

func TestSocketRules(t *testing.T) {
	tests := []struct {
		name string
		want []problem
	}{
		{"clean", nil},
		{"open", []problem{
			{"service/service.go:13", ruleSocket, `net.Listen("unix")`},
			{"service/service.go:16", ruleSocket, "net.ListenUnix"},
			{"service/service.go:19", ruleSocket, `net.ListenPacket("unixgram")`},
			{"service/service.go:22", ruleSocket, "net.ListenUnixgram"},
			{"service/service.go:25", ruleSocket, "net.Listen on a network the rule can't read"},
			{"service/service.go:29", ruleSocket, `Listen("unixpacket")`},
			{"dotted/dotted.go:6", ruleSocket, "net imported with a dot"},
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			read, err := readTree(filepath.Join("testdata", "sockets", test.name))
			if err != nil {
				t.Fatal(err)
			}
			got, want := sortedProblems(socketProblems(read)), sortedProblems(test.want)
			if !slices.Equal(got, want) {
				t.Errorf("got %v\nwant %v", got, want)
			}
		})
	}
}

func TestSockets(t *testing.T) {
	read, err := readTree(moduleRoot)
	if err != nil {
		t.Fatal(err)
	}
	if !slices.ContainsFunc(read.packages, func(p goPackage) bool { return p.dir == socketOwner }) {
		t.Fatalf("read no %s package from %s", socketOwner, moduleRoot)
	}
	for _, p := range socketProblems(read) {
		t.Error(p)
	}
}
