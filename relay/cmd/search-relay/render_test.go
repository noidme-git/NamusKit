package main

import (
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"testing"
	"testing/fstest"

	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/render"
)

// renderedSample renders the kit's sample instance from its folder as an operator keeps it, the instance file and
// the profiles the render reads, as package render's own tests give them; it gives the instance and each file the
// render gives, by its path.
func renderedSample(t *testing.T) (instance.Instance, map[string]string) {
	t.Helper()
	read := func(path string) []byte {
		data, err := os.ReadFile(filepath.FromSlash(path))
		if err != nil {
			t.Fatal(err)
		}
		return data
	}
	folder := fstest.MapFS{
		"sample.json":          {Data: read("../../templates/instance/sample.json")},
		"profiles/policy.json": {Data: read("../../templates/policy/private-mailbox.json")},
		"profiles/gate.json":   {Data: read("../../render/testdata/sample/gate.json")},
	}
	in, err := instance.Parse(folder["sample.json"].Data)
	if err != nil {
		t.Fatalf("instance.Parse: %v", err)
	}
	files, err := render.Render(in, folder)
	if err != nil {
		t.Fatalf("render.Render: %v", err)
	}
	byPath := map[string]string{}
	for _, file := range files {
		byPath[file.Path] = string(file.Data)
	}
	return in, byPath
}

// settingOf is the value text gives the setting named, on the first line that sets it, its spaces around it and the
// quotes around a string left out; the test fails when no line sets it.
func settingOf(t *testing.T, text, name string) string {
	t.Helper()
	for line := range strings.Lines(text) {
		if value, isSet := strings.CutPrefix(strings.TrimSpace(line), name); isSet {
			return strings.Trim(strings.TrimSpace(value), `"`)
		}
	}
	t.Fatalf("no line sets %s", name)
	return ""
}

// moduleOf is the module of kind the instance runs.
func moduleOf(t *testing.T, in instance.Instance, kind instance.ModuleKind) instance.Module {
	t.Helper()
	for _, module := range in.Modules {
		if module.Module == kind {
			return module
		}
	}
	t.Fatalf("the instance runs no %s", kind)
	return instance.Module{}
}

// commandWords reads line, a unit's command line, into its words as systemd does (systemd.service(5)): apart at each
// space outside quotes; the quotes, single or double, taken out wherever a word holds them; and the character after a
// backslash as it is, as the render escapes a quote and a backslash alone. It takes no line that holds "%" or "$",
// which systemd reads in ways of its own.
func commandWords(t *testing.T, line string) []string {
	t.Helper()
	var words []string
	var word strings.Builder
	var quote rune // the quote the text is in; zero outside one
	inWord, escaped := false, false
	for _, r := range line {
		switch {
		case escaped:
			word.WriteRune(r)
			escaped = false
		case r == '\\':
			escaped, inWord = true, true
		case r == quote:
			quote = 0
		case quote == 0 && (r == '"' || r == '\''):
			quote, inWord = r, true
		case quote == 0 && r == ' ':
			if inWord {
				words, inWord = append(words, word.String()), false
				word.Reset()
			}
		default:
			word.WriteRune(r)
			inWord = true
		}
	}
	if quote != 0 || escaped || strings.ContainsAny(line, "%$") {
		t.Fatalf("a quote or a backslash left open, or a mark systemd reads in a way of its own, in %q", line)
	}
	if inWord {
		words = append(words, word.String())
	}
	return words
}

// TestTheRenderedUnitRunsTheCommandAsItsFlagsTakeIt: the unit the render gives the kit's sample instance's search
// module runs the command with flags its own parser takes, and each meets what the render gives the rest of the
// instance: the instance file, beside the profiles; the relay's longest message, as strfry.conf sets it; the relay's
// scan, by the strfry and the strfry.conf the relay runs with, whose database the unit lets the command write, as
// strfry opens it to write even for a scan; the relay's ban list, which the render makes; a control socket in the
// service's runtime folder, which tmpfiles.d makes for its user alone and the unit lets it write; and the header the
// module's front gives each client's address in. The command listens where the instance's tunnel reaches it, and reads
// the relay where strfry listens.
func TestTheRenderedUnitRunsTheCommandAsItsFlagsTakeIt(t *testing.T) {
	in, files := renderedSample(t)
	unit := files["host/etc/systemd/system/sample-search.service"]
	words := commandWords(t, settingOf(t, unit, "ExecStart="))
	if len(words) == 0 || words[0] != "/opt/relay/sample/bin/search-relay" {
		t.Fatalf("the unit runs %q, want the instance's search-relay", words)
	}
	given, err := readFlags(words[1:])
	if err != nil {
		t.Fatalf("the command refuses the unit's flags %q: %v", words[1:], err)
	}
	search, relay, policy := moduleOf(t, in, instance.Search), moduleOf(t, in, instance.Relay),
		moduleOf(t, in, instance.Policy)

	if given.clientHeader != search.ClientAddressHeader {
		t.Errorf("-client-address-header %q, want the search module's %q", given.clientHeader,
			search.ClientAddressHeader)
	}
	beside := filepath.Join(filepath.Dir(given.instance), policy.Profile)
	if plugin := files["host/opt/relay/sample/policy-plugin"]; !strings.Contains(plugin, "'"+beside+"'") {
		t.Errorf("-instance %s: the policy's profile beside it, %s, isn't the one the render runs: %s",
			given.instance, beside, plugin)
	}
	strfry := files["host/opt/relay/sample/strfry.conf"]
	if want := settingOf(t, strfry, "maxWebsocketPayloadSize ="); strconv.FormatInt(given.maxMessage, 10) != want {
		t.Errorf("-relay-max-message %d, want strfry's %s", given.maxMessage, want)
	}
	tmpfiles, user := files["host/etc/tmpfiles.d/sample.conf"], settingOf(t, unit, "User=")
	if !strings.Contains(tmpfiles, "\nf "+given.bans+" ") {
		t.Errorf("-bans %s: a file the render doesn't make:\n%s", given.bans, tmpfiles)
	}
	const runtime = "/run/sample-search"
	if filepath.Dir(given.control) != runtime {
		t.Errorf("-control %s, want it in the service's runtime folder, %s", given.control, runtime)
	}
	if made := "\nd " + runtime + " 0700 " + user + " " + user + " -\n"; !strings.Contains(tmpfiles, made) {
		t.Errorf("tmpfiles.d doesn't make %s for %s alone:\n%s", runtime, user, tmpfiles)
	}
	scan := []string{"/opt/relay/sample/bin/strfry", "--config=/opt/relay/sample/strfry.conf", "scan"}
	if !slices.Equal(given.scan, scan) {
		t.Errorf("-scan %q, want the relay's own, %q", given.scan, scan)
	}
	runs := settingOf(t, files["host/etc/systemd/system/sample-relay.service"], "ExecStart=")
	if relayRuns := commandWords(t, runs); len(relayRuns) < 2 || !slices.Equal(relayRuns[:2], scan[:2]) {
		t.Errorf("-scan %q isn't by the strfry and the configuration the relay runs with, %q", given.scan, relayRuns)
	}
	database := strings.TrimSuffix(settingOf(t, strfry, "db ="), "/")
	for _, folder := range []string{runtime, database} {
		if writes := strings.Fields(settingOf(t, unit, "ReadWritePaths=")); !slices.Contains(writes, folder) {
			t.Errorf("the unit lets the command write %q, want %s among them", writes, folder)
		}
	}
	if routes := files["tunnel/routes.json"]; !strings.Contains(routes, `"http://`+loopback(search.Port)+`"`) {
		t.Errorf("the command listens on %s, where the tunnel doesn't reach it: %s", loopback(search.Port), routes)
	}
	bind, port := settingOf(t, strfry, "bind ="), settingOf(t, strfry, "port =")
	if listens := "[" + bind + "]:" + port; listens != loopback(relay.Port) {
		t.Errorf("the command reads its relay at %s, but strfry listens on %s", loopback(relay.Port), listens)
	}
}
