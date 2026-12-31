package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"testing/fstest"

	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/render"
)

// TestTheRenderedPluginRunsThePolicyOnTheFilesTheRenderRead: the plugin script the render writes for an instance's
// write policy runs relay-policy with flags its own parser takes: the profile and the catalogue in force the render
// read, in the instance's folder on the host; the policy's data folder; the relay's ban list; and, as the instance runs
// the moderation worker, the spool the worker takes ticket drafts from. tmpfiles.d makes the last three for the
// services' user, whom strfry runs the plugin as. With those files in place, the plugin builds the profile the render
// took, whose content rule flags.
func TestTheRenderedPluginRunsThePolicyOnTheFilesTheRenderRead(t *testing.T) {
	folder := fstest.MapFS{
		"shop.json": {Data: []byte(`{"v":1,"name":"shop","host":{"provider":"p","region":"r","size":"s"},` +
			`"hostnames":["relay.example.org"],"modules":[{"module":"relay","data":"/var/lib/shop/relay","port":7777},` +
			`{"module":"policy","data":"/var/lib/shop/policy","profile":"profiles/listings.json",` +
			`"catalogue":"profiles/catalogue.json"},{"module":"moderation","data":"/var/lib/shop/moderation",` +
			`"profile":"profiles/moderation.json","retention":{"cases":"30d","evidence":"180d"}}]}`)},
		"profiles/listings.json":     {Data: []byte(profileJSON("", kindsRule, inCatalogue, contentRule))},
		"profiles/lists/screen.json": {Data: []byte(watchScreen)},
		"profiles/catalogue.json":    {Data: []byte(catalogueJSON(3))},
	}
	in, err := instance.Parse(folder["shop.json"].Data)
	if err != nil {
		t.Fatal(err)
	}
	rendered, err := render.Render(in, folder)
	if err != nil {
		t.Fatal(err)
	}
	files := map[string]string{}
	for _, file := range rendered {
		files[file.Path] = string(file.Data)
	}
	words := shellWords(t, execLine(t, files["host/opt/relay/shop/policy-plugin"]))
	if len(words) < 2 || words[0] != "exec" || words[1] != "/opt/relay/shop/bin/relay-policy" {
		t.Fatalf("the plugin runs %q, want exec /opt/relay/shop/bin/relay-policy and its flags", words)
	}
	o, err := parseOptions(words[2:])
	if err != nil {
		t.Fatalf("relay-policy's flags refuse the plugin's %q: %v", words[2:], err)
	}
	want := options{profile: "/etc/relay/shop/profiles/listings.json", state: "/var/lib/shop/policy",
		bans: "/var/lib/shop/relay/bans/bans.jsonl", catalogue: "/etc/relay/shop/profiles/catalogue.json",
		drafts: "/var/lib/shop/relay/drafts"}
	if o != want {
		t.Fatalf("the plugin runs relay-policy with %+v, want %+v", o, want)
	}
	made := files["host/etc/tmpfiles.d/shop.conf"]
	for _, line := range []string{"d /var/lib/shop/policy 0700 shop-services shop-services -",
		"f /var/lib/shop/relay/bans/bans.jsonl 0600 shop-services shop-services -",
		"d /var/lib/shop/relay/drafts 0700 shop-services shop-services -"} {
		if !strings.Contains(made, line+"\n") {
			t.Errorf("tmpfiles.d:\n%s\nwant the line %q", made, line)
		}
	}

	root := t.TempDir() // the host's root, for the files the flags name
	onRoot := func(path string) string { return filepath.Join(root, filepath.FromSlash(path)) }
	for name, file := range folder {
		writeFile(t, onRoot("/etc/relay/shop/"+name), file.Data)
	}
	writeFile(t, onRoot(o.bans), nil)
	for _, made := range []string{o.state, o.drafts} {
		if err := os.MkdirAll(onRoot(made), 0o700); err != nil {
			t.Fatal(err)
		}
	}
	o.profile, o.state, o.bans, o.catalogue = onRoot(o.profile), onRoot(o.state), onRoot(o.bans), onRoot(o.catalogue)
	o.drafts = onRoot(o.drafts)
	o.testClock = clockAt(10, 0, 0)
	p, err := start(o, func(string) {}, func(chan<- os.Signal) {})
	if err != nil {
		t.Fatalf("the plugin doesn't start on the files the render read: %v", err)
	}
	if err := p.stop(); err != nil {
		t.Error(err)
	}
}

// execLine is the line of script that runs the plugin's program.
func execLine(t *testing.T, script string) string {
	t.Helper()
	for line := range strings.Lines(script) {
		if strings.HasPrefix(line, "exec ") {
			return strings.TrimSuffix(line, "\n")
		}
	}
	t.Fatalf("no line of the script runs a program:\n%s", script)
	return ""
}

// shellWords reads line's words as a POSIX shell reads a simple command's, in the quoting the render writes: text in
// single quotes, a character after a backslash outside them, and plain text.
func shellWords(t *testing.T, line string) []string {
	t.Helper()
	var words []string
	var word strings.Builder
	inWord, quoted, escaped := false, false, false
	for _, r := range line {
		switch {
		case escaped:
			word.WriteRune(r)
			escaped = false
		case quoted && r == '\'':
			quoted = false
		case quoted:
			word.WriteRune(r)
		case r == '\\':
			escaped, inWord = true, true
		case r == '\'':
			quoted, inWord = true, true
		case r == ' ' || r == '\t':
			if inWord {
				words, inWord = append(words, word.String()), false
				word.Reset()
			}
		default:
			word.WriteRune(r)
			inWord = true
		}
	}
	if quoted || escaped {
		t.Fatalf("a quote or a backslash left open in %q", line)
	}
	if inWord {
		words = append(words, word.String())
	}
	return words
}

// writeFile writes data to path, making its folders, each the writer's alone.
func writeFile(t *testing.T, path string, data []byte) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, data, 0o600); err != nil {
		t.Fatal(err)
	}
}
