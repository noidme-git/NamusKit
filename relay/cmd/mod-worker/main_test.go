package main

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// TestTheCommandTakesOneConfiguration: the command takes -config and a file, and nothing else: none, an unknown flag,
// or more arguments is a usage error, exit 2, which says how it's run; a configuration it can't read stops it before
// it starts, exit 1, saying why.
func TestTheCommandTakesOneConfiguration(t *testing.T) {
	for _, args := range [][]string{nil, {"-config"}, {"-config", ""}, {"-x"}, {"-config", "a.json", "more"}} {
		var out strings.Builder
		if code := run(context.Background(), args, &out); code != 2 ||
			!strings.Contains(out.String(), "usage: mod-worker -config <file>") {
			t.Errorf("run(%q) = %d, %q; want 2 and the usage", args, code, out.String())
		}
	}
	var out strings.Builder
	missing := filepath.Join(t.TempDir(), "none.json")
	if code := run(context.Background(), []string{"-config", missing}, &out); code != 1 ||
		!strings.HasPrefix(out.String(), "mod-worker: ") {
		t.Errorf("run with no configuration file = %d, %q; want 1 and why", code, out.String())
	}
}

// TestTheSettingIsReadStrictly: the configuration, the instance file it names and the moderation profile the
// instance names are each refused when they break their rules, saying where: a version the worker doesn't read, a
// file the configuration doesn't name, a store command on a relative path, an instance with no moderation module, a
// profile with no catalogue, and a time zone that isn't one.
func TestTheSettingIsReadStrictly(t *testing.T) {
	tests := []struct {
		name    string
		file    string
		edits   []string // each text to replace, then what replaces it
		path    string
		problem strict.Problem
	}{
		{"a configuration's version", "mod-worker.json", []string{`"v": 1`, `"v": 2`}, "$.v", unknownVersion},
		{"no drafts folder", "mod-worker.json", []string{`"drafts": "`, `"draft": "`}, "", ""},
		{"a store command on a relative path", "mod-worker.json",
			[]string{`"/usr/local/bin/relay-store"`, `"relay-store"`}, "$.store[0]", notAbsolute},
		{"an instance with no moderation module", "instance.json", []string{`"module": "moderation"`,
			`"module": "policy"`, `, "retention": {"cases": "30d", "evidence": "180d"}`, ``}, "$.modules",
			noModeration},
		{"a profile's version", "moderation.json", []string{`"v": 1`, `"v": 3`}, "$.v", unknownVersion},
		{"a profile with no catalogue", "moderation.json", []string{`"catalogue": "catalogue.json",`, ``},
			"$.catalogue", noPath},
		{"a time zone that isn't one", "moderation.json",
			[]string{`"fallback": ["en"]`, `"fallback": ["en"], "zone": "Mars/Olympus"`}, "$.notices.zone", noZone},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			dir := testkit.TempDir(t, nil)
			path := writeSetting(t, dir)
			changed := filepath.Join(dir, tc.file)
			data, err := os.ReadFile(changed)
			if err != nil {
				t.Fatal(err)
			}
			text := string(data)
			for index := 0; index < len(tc.edits); index += 2 {
				if !strings.Contains(text, tc.edits[index]) {
					t.Fatalf("%s holds no %s", tc.file, tc.edits[index])
				}
				text = strings.Replace(text, tc.edits[index], tc.edits[index+1], 1)
			}
			writeFile(t, changed, text)
			_, err = readSetting(path)
			if tc.path == "" {
				if err == nil {
					t.Fatal("readSetting took it")
				}
				return
			}
			var refusals strict.Errors
			if !errors.As(err, &refusals) || len(refusals) != 1 || refusals[0].Path != tc.path ||
				refusals[0].Problem != tc.problem {
				t.Fatalf("readSetting = %v, want %q at %s", err, tc.problem, tc.path)
			}
		})
	}
}
