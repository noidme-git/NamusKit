package render_test

import (
	"bytes"
	"encoding/json"
	"errors"
	"io/fs"
	"regexp"
	"slices"
	"strings"
	"testing"
	"testing/fstest"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/render"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// seededInstance is where a seed's folder holds its instance file, whatever a unit test calls its own.
const seededInstance = "instance.json"

// hookFolder checks that the seeds of FuzzRender hold folder, whose instance file is file: as one JSON object of each
// file's text by its path.
func hookFolder(t testing.TB, folder fstest.MapFS, file string) {
	t.Helper()
	texts := map[string]string{}
	for path, held := range folder {
		texts[path] = string(held.Data)
	}
	texts[seededInstance] = texts[file]
	if file != seededInstance {
		delete(texts, file)
	}
	seed, err := json.Marshal(texts)
	if err != nil {
		t.Fatal(err)
	}
	testkit.CheckSeeds(t, "FuzzRender", seed)
}

// seededFolder is the folder a seed gives, with the keys testkit.PlantKeys plants in it; false when it gives none.
func seededFolder(seed []byte) (fstest.MapFS, bool) {
	var texts map[string]string
	if json.Unmarshal(testkit.PlantKeys(seed), &texts) != nil {
		return nil, false
	}
	folder := fstest.MapFS{}
	for path, text := range texts {
		if !fs.ValidPath(path) || path == "." {
			return nil, false
		}
		folder[path] = &fstest.MapFile{Data: []byte(text)}
	}
	return folder, true
}

// FuzzRender renders any folder an operator may keep, an instance and the files it names, and holds Render to its
// doc: it refuses with one of its own refusals, a file the folder lacks, or a package's refusal within strict's
// bounds that repeats no key (testkit.CheckRefusal), and gives no files; or it gives files that hold no key, each at
// a path of its own under the folder a render is written to, by path, with a file's permissions or a program's, the
// same again from the instance with its sets in another order. And whatever the instance's texts hold, each file
// stays what it is (checkRendered). Its seeds hold every folder a unit test renders.
func FuzzRender(f *testing.F) {
	for _, gate := range []string{`{"v":1,"budget":"$KEY"}`, `{"v":1,"$NSEC":1}`} {
		hookFolder(f, miniFolder(relayOnly+gateOn, map[string]string{"gate.json": gate}), "mini.json")
	}
	hookFolder(f, miniFolder(relayWithPolicy, map[string]string{
		"policy.json": policyOf(acceptOneAndSeven + `,{"rule":"$PEM","options":"$BEARER"}`)}), "mini.json")
	hookFolder(f, miniFolder(relayWithCataloguedPolicy, map[string]string{"policy.json": policyOf(checkedListings),
		"lists/catalogue.json": `{"v":1,"version":1,"namespace":"$KEY","attributes":[],"categories":[{"id":"$NSEC"}]}`}),
		"mini.json")
	f.Fuzz(func(t *testing.T, seed []byte) {
		folder, isFolder := seededFolder(seed)
		if !isFolder || folder[seededInstance] == nil {
			return
		}
		in, err := instance.Parse(folder[seededInstance].Data)
		if err != nil {
			return // FuzzParse's, in package instance
		}
		files, err := render.Render(in, folder)
		if err != nil {
			checkRenderRefusal(t, err)
			if len(files) != 0 {
				t.Errorf("refused with %v, giving %v", err, pathsOf(files))
			}
			return
		}
		checkSameFiles(t, renderFiles(t, reordered(in), folder), files)
		if list := pathsOf(files); !slices.IsSorted(list) || len(slices.Compact(list)) != len(files) {
			t.Errorf("gave the files %v, want each once, by path", list)
		}
		for _, file := range files {
			checkRendered(t, in, file)
		}
	})
}

// checkRenderRefusal checks a refusal of Render's: one of its own, a file the folder doesn't hold, or a package's,
// within strict's bounds.
func checkRenderRefusal(t *testing.T, err error) {
	t.Helper()
	_, isOwn := errors.AsType[render.Error](err)
	_, isPackages := errors.AsType[strict.Errors](err)
	if isPackages {
		testkit.CheckRefusal(t, err)
	} else if !isOwn && !errors.Is(err, fs.ErrNotExist) {
		t.Errorf("refused with %v, which is none of the refusals Render's doc gives", err)
	}
}

// secretsLine is the line that makes the secrets' folder: root's, which a service passes through but can't list.
const secretsLine = "d " + secretsFolder + " 0711 root root -"

// The lines the files the render writes for systemd hold: a unit's comments, sections and settings; and a service's
// user, the folders and the ban list one keeps, each its user's alone, and the secrets' folder, root's, which a service
// passes through but can't list.
var (
	unitLine = regexp.MustCompile(`^(#( .*)?|\[(Unit|Service|Timer|Install)\]|[A-Z][A-Za-z]*=[^\t\r]*)?$`)
	hostLine = regexp.MustCompile(`^(# .*|u [a-z][a-z0-9_-]*-[a-z]+ -|` +
		`(d (/[A-Za-z0-9._-]+)+ 0700|f (/[A-Za-z0-9._-]+)+/bans/bans\.jsonl 0600)( [a-z][a-z0-9_-]*-[a-z]+){2} -|` +
		secretsLine + `)?$`)
	pluginLine = regexp.MustCompile(`^exec '[A-Za-z0-9/._-]+'( --[a-z]+ '/[A-Za-z0-9/._-]+')+$`)
	// configText is one of strfry.conf's strings.
	configText = regexp.MustCompile(`"(?:[^"\\\x00-\x1f]|\\.)*"$`)
)

// checkRendered checks a file Render gave for in: under host/ or the tunnel's routes, readable or a program, text
// with no key in it, no line of it another than its format's: strfry.conf with the settings the sample's has, in their
// order, each value one; a unit, whose command lines systemd reads with no specifier and no variable; the plugin,
// which runs one program with words a shell takes as they are; and JSON that is one value.
func checkRendered(t *testing.T, in instance.Instance, file render.File) {
	t.Helper()
	isProgram := strings.HasSuffix(file.Path, "/policy-plugin")
	if !fs.ValidPath(file.Path) || !strings.HasPrefix(file.Path, "host/") && file.Path != "tunnel/routes.json" ||
		(file.Mode == 0o755) != isProgram || !isProgram && file.Mode != 0o644 {
		t.Errorf("gave %s with the mode %v", file.Path, file.Mode)
	}
	text := string(file.Data)
	if (testkit.JSONRead{Texts: []string{text}}).HoldsKey() || !strings.HasSuffix(text, "\n") {
		t.Errorf("%s holds a key, or ends with no newline:\n%s", file.Path, text)
	}
	lines := strings.Split(strings.TrimSuffix(text, "\n"), "\n")
	each := func(shape *regexp.Regexp) {
		for _, line := range lines {
			if !shape.MatchString(line) {
				t.Errorf("%s has the line %q, which isn't one of its format's", file.Path, line)
			}
		}
	}
	switch {
	case strings.HasSuffix(file.Path, "/strfry.conf"):
		golden := readFile(t, "testdata/golden/sample/host/opt/relay/sample/strfry.conf")
		if got, want := settingsOf(text), settingsOf(string(golden)); !slices.Equal(got, want) {
			t.Errorf("strfry.conf's settings are %q, want the sample's, %q", got, want)
		}
	case strings.HasSuffix(file.Path, ".json"):
		if !testkit.ReadJSON(file.Data).IsOneValue {
			t.Errorf("%s isn't one JSON value:\n%s", file.Path, text)
		}
	case isProgram:
		if lines[0] != "#!/bin/sh" || !pluginLine.MatchString(lines[len(lines)-1]) ||
			slices.ContainsFunc(lines[1:len(lines)-1], func(line string) bool { return !strings.HasPrefix(line, "# ") }) {
			t.Errorf("the plugin is\n%s", text)
		}
	case strings.HasPrefix(file.Path, "host/etc/systemd/system/"):
		each(unitLine)
		checkCommands(t, in, file.Path, lines)
	default:
		each(hostLine)
		for _, line := range lines {
			if strings.HasPrefix(line, "d "+secretsFolder+" ") && line != secretsLine {
				t.Errorf("%s makes the secrets' folder with %q, want %q", file.Path, line, secretsLine)
			}
		}
	}
}

// settingsOf is the lines of a strfry.conf but its comments, each value that is one, a string or a number, as "…", so
// that two configurations with other values have the same lines.
func settingsOf(text string) []string {
	number := regexp.MustCompile(`= \d+$`)
	var settings []string
	for line := range strings.Lines(text) {
		line = strings.TrimSpace(line)
		if line == "" || line[0] == '#' {
			continue
		}
		settings = append(settings, number.ReplaceAllString(configText.ReplaceAllString(line, "…"), "= …"))
	}
	return settings
}

// checkCommands checks the command lines of a unit: each starts a program of the instance's own, and systemd reads
// each of its words as the render means it, the search relay's client-address header as the instance names it.
func checkCommands(t *testing.T, in instance.Instance, path string, lines []string) {
	t.Helper()
	for _, line := range lines {
		command, isCommand := strings.CutPrefix(line, "ExecStart=")
		if !isCommand {
			continue
		}
		words, isRead := systemdWords(command)
		if !isRead || !strings.HasPrefix(words[0], "/opt/relay/"+in.Name+"/bin/") {
			t.Errorf("%s runs %s, which systemd reads as %q", path, command, words)
			continue
		}
		header := slices.Index(words, "-client-address-header")
		search := slices.IndexFunc(in.Modules, func(m instance.Module) bool { return m.Module == instance.Search })
		if header >= 0 && (search < 0 || header+2 != len(words) ||
			words[header+1] != in.Modules[search].ClientAddressHeader) {
			t.Errorf("%s gives the header as %q", path, words[header+1:])
		}
	}
}

// systemdWords are the words systemd reads a command line as (systemd.service's "Command lines"): apart at spaces but
// within quotes, in which a backslash keeps the mark after it, and "%%" and "$$" are "%" and "$"; false for a line that
// ends within quotes, or has a specifier or a variable, or a mark on its own systemd reads as more than itself.
func systemdWords(command string) ([]string, bool) {
	var words []string
	var word bytes.Buffer
	quote, isWord := byte(0), false
	for at := 0; at < len(command); at++ {
		c := command[at]
		switch {
		case c == '%' || c == '$':
			if at+1 == len(command) || command[at+1] != c {
				return words, false
			}
			at++
			word.WriteByte(c)
			isWord = true
		case c == '\\':
			if quote != '"' || at+1 == len(command) || !strings.ContainsRune(`\"`, rune(command[at+1])) {
				return words, false
			}
			at++
			word.WriteByte(command[at])
		case c == quote:
			quote = 0
		case quote == 0 && (c == '"' || c == '\''):
			quote, isWord = c, true
		case quote == 0 && c == ' ':
			if isWord {
				words = append(words, word.String())
			}
			word.Reset()
			isWord = false
		case quote == 0 && c == ';':
			return words, false
		default:
			word.WriteByte(c)
			isWord = true
		}
	}
	if isWord {
		words = append(words, word.String())
	}
	return words, quote == 0 && len(words) > 0
}

// FuzzDiff diffs any two texts, a seed's before and after its first NUL, as one file before and after, and holds Diff
// to its doc: nothing for two that are the same; for two that are text, hunks that, applied as patch applies them, make
// the one into the other; and for any other two, a line that says they're binary and nothing they hold.
func FuzzDiff(f *testing.F) {
	const dashes, header = "--- a\n+++ b\n", "@@ -1 +1 @@\n"
	testkit.CheckSeeds(f, f.Name(), nil, []byte("a\n\x00a\n"), []byte("a\nb\nc\x00a\nc"), []byte("a\x00a\n"),
		[]byte("\n\n\n\x00\n\n"), []byte("\x00one\r\ntwo"), []byte("a\nb\na\nb\n\x00b\na\nb\na\n"),
		[]byte(dashes+header+"\x00"+header+dashes), []byte("a\xff\n\x00a\n"), []byte("a\n\x00a\n\x00\n"),
		[]byte(numbered(30, nil)+"\x00"+numbered(30, map[int]string{2: "two", 14: "fourteen", 15: "fifteen"})))
	f.Fuzz(func(t *testing.T, seed []byte) {
		before, after, _ := strings.Cut(string(seed), "\x00")
		diff := string(render.Diff([]render.File{file("f", 0o644, before)}, []render.File{file("f", 0o644, after)}))
		isText := !strings.ContainsRune(after, 0) && utf8.ValidString(before) && utf8.ValidString(after)
		switch {
		case before == after:
			if diff != "" {
				t.Errorf("two files that are the same differ:\n%s", diff)
			}
		case !isText:
			if want := "diff a/f b/f\nBinary files a/f and b/f differ\n"; diff != want {
				t.Errorf("gave %q for files that aren't text, want %q", diff, want)
			}
		default:
			if made := strings.Join(patched(t, before, diff), ""); made != after {
				t.Errorf("the hunks of\n%s\nmake %q of %q, want %q", diff, made, before, after)
			}
		}
	})
}

// patched is the lines of before with diff applied, as applied applies it, once the lines each side ends without a line
// break, which the diff marks, have none again.
func patched(t *testing.T, before, diff string) []string {
	t.Helper()
	// applied reads one line a time, so a last line with no line break takes its mark into the line itself.
	const mark = "\n\\ No newline at end of file\n"
	lines := slices.DeleteFunc(strings.SplitAfter(before, "\n"), func(line string) bool { return line == "" })
	if len(lines) > 0 && !strings.HasSuffix(before, "\n") {
		lines[len(lines)-1] += "\x00\n"
	}
	made := applied(t, lines, strings.ReplaceAll(diff, mark, "\x00\n"))
	for index := range made {
		made[index] = strings.ReplaceAll(made[index], "\x00\n", "")
	}
	return made
}
