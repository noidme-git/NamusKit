package main

import (
	"net/netip"
	"path/filepath"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/render"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// TestWhatItWritesNamesNoValue: what the program writes to standard error, why it failed, names where in its files
// it failed, and never what they hold: not the host's address, a key a profile holds, the credentials of a backup's
// target or a hostname it refuses; and neither standard output nor standard error holds what a file only the folder
// it compares with holds. Its session renders an instance that gives its host's address, against a folder that
// holds a file the render doesn't, and is refused an instance and a profile that hold each value where it's refused.
func TestWhatItWritesNamesNoValue(t *testing.T) {
	const (
		address     = "2001:db8:9:1::5"
		credentials = "quokkauser:zanzibarpass"
		hostname    = "lantern_quokka.zanzibar.org"
		stray       = "brass lantern, quokka carved"
	)
	key := strings.Repeat("5e", 32)
	addressed := strings.Replace(miniInstance, `"size":"s"}`, `"size":"s","addresses":["`+address+`"]}`, 1)
	path := instanceFile(t, addressed)
	against := t.TempDir()
	writeFiles(t, against, append(rendered(t, path), render.File{Path: "host/etc/stray.conf", Mode: 0o600,
		Data: []byte(stray + "\n" + key + "\n")}))
	var stderr, stdout strings.Builder
	for _, run := range []struct {
		name   string
		args   []string
		status int
	}{
		{"a render", []string{"-instance", path, "-out", filepath.Join(t.TempDir(), "out")}, same},
		{"a render against a folder", []string{"-instance", path, "-out", filepath.Join(t.TempDir(), "out"),
			"-against", against}, differs},
		{"a hostname refused", []string{"-instance", instanceFile(t, strings.Replace(addressed,
			`"hostnames":["relay.example.org"]`, `"hostnames":["relay.example.org","`+hostname+`"]`, 1)),
			"-out", filepath.Join(t.TempDir(), "out")}, trouble},
		{"a backup's target refused", []string{"-instance", instanceFile(t, strings.Replace(addressed,
			`"modules":[`, `"backup":{"target":"https://`+credentials+`@backups.zanzibar.org/relay",`+
				`"key":"#secret:backup-key"},"secrets":{"backup-key":"/etc/mini/backup.key"},"modules":[`, 1)),
			"-out", filepath.Join(t.TempDir(), "out")}, trouble},
		{"a profile that holds a key refused", []string{"-instance", instanceWith(t, addressed,
			`{"v":1,"notes":["`+key+`"],"rules":[{"rule":"kinds","options":{"accept":[1]}}]}`),
			"-out", filepath.Join(t.TempDir(), "out")}, trouble},
	} {
		got := runRender(t, run.args...)
		if got.status != run.status {
			t.Errorf("%s: status %d, errors %q; want %d", run.name, got.status, got.stderr, run.status)
		}
		stderr.WriteString(got.stderr)
		stdout.WriteString(got.stdout)
	}
	if !strings.Contains(stdout.String(), "host/etc/stray.conf") {
		t.Errorf("the diff doesn't name the file only the folder holds, so the session didn't run as the test "+
			"means:\n%s", stdout.String())
	}
	for _, want := range []string{"$.hostnames[1]", "$.backup.target", "$.notes[0]"} {
		if !strings.Contains(stderr.String(), want) {
			t.Errorf("standard error doesn't name %s, so the session didn't run as the test means:\n%s", want,
				stderr.String())
		}
	}

	never := &testkit.Never{}
	never.Address("the host's address", netip.MustParseAddr(address))
	never.Key("the key the profile holds", key)
	never.Text("the backup's credentials", credentials)
	never.Text("the hostname refused", hostname)
	never.Text("what the file only the folder holds says", stray)
	never.Check(t, stderr.String())
	strays := &testkit.Never{}
	strays.Text("what the file only the folder holds says", stray)
	strays.Key("the key the file only the folder holds", key)
	strays.Check(t, stdout.String())
}
