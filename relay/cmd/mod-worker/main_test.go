package main

import (
	"context"
	"errors"
	"io"
	"path/filepath"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/relaylink"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// TestTheCommandTakesOneConfiguration: the command takes -config and a file, and nothing else: none, an unknown flag,
// or more arguments is a usage error, exit 2, which says how it's run; a configuration it can't read stops it before
// it starts, exit 1, saying why.
func TestTheCommandTakesOneConfiguration(t *testing.T) {
	for _, args := range [][]string{nil, {"-config"}, {"-config", ""}, {"-x"}, {"-config", "a.json", "more"}} {
		var out strings.Builder
		if code := run(context.Background(), args, strings.NewReader(""), io.Discard, &out); code != 2 ||
			!strings.Contains(out.String(), "usage: mod-worker -config <file>") {
			t.Errorf("run(%q) = %d, %q; want 2 and the usage", args, code, out.String())
		}
	}
	var out strings.Builder
	missing := filepath.Join(t.TempDir(), "none.json")
	if code := run(context.Background(), []string{"-config", missing}, strings.NewReader(""), io.Discard,
		&out); code != 1 ||
		!strings.HasPrefix(out.String(), "mod-worker: ") {
		t.Errorf("run with no configuration file = %d, %q; want 1 and why", code, out.String())
	}
}

// TestTheSettingIsReadStrictly: the configuration, the instance file it names and the moderation profile the
// instance names are each refused when they break their rules, saying where: a version the worker doesn't read, a
// file the configuration doesn't name, a store command on a relative path, an instance with no moderation module, a
// profile with no catalogue, a time zone that isn't one, alerts that name no webhook or no rota, so no clock is
// missed with no one told, a relay with no way to read its stored events, a search relay's control socket on a
// relative path, a staff channel's socket on a relative path, which its bridge wouldn't find, and a staff channel that
// lists no member, a member by an identity the case journal's rule doesn't take, a member's key that isn't an npub, or
// one key for two members, who could each sign as the other, each refused without naming the member.
func TestTheSettingIsReadStrictly(t *testing.T) {
	npub := npubOf(t, staffSeed)
	tests := []struct {
		name    string
		edit    edit
		path    string
		problem strict.Problem
	}{
		{"a configuration's version", edit{"mod-worker.json", []string{`"v": 1`, `"v": 2`}}, "$.v", unknownVersion},
		{"no drafts folder", edit{"mod-worker.json", []string{`"drafts": "`, `"draft": "`}}, "", ""},
		{"a store command on a relative path", edit{"mod-worker.json",
			[]string{`"/usr/local/bin/relay-store"`, `"relay-store"`}}, "$.store[0]", notAbsolute},
		{"an instance with no moderation module", edit{"instance.json", []string{`"module": "moderation"`,
			`"module": "policy"`, `, "retention": {"cases": "30d", "evidence": "180d"}`, ``}}, "$.modules",
			noModeration},
		{"a profile's version", edit{"moderation.json", []string{`"v": 1`, `"v": 3`}}, "$.v", unknownVersion},
		{"a profile with no catalogue", edit{"moderation.json", []string{`"catalogue": "catalogue.json",`, ``}},
			"$.catalogue", noPath},
		{"a time zone that isn't one", edit{"moderation.json",
			[]string{`"fallback": ["en"]`, `"fallback": ["en"], "zone": "Mars/Olympus"`}}, "$.notices.zone", noZone},
		{"alerts with no webhook", edit{"moderation.json", []string{`, "webhook": {"url": "#secret:alert-webhook"}`,
			``}}, "$.alerts.webhook.url", noWebhook},
		{"alerts with no rota", edit{"moderation.json", []string{`"rota": "rota.json", `, ``}}, "$.alerts.rota",
			noPath},
		{"a relay with no way to read its stored events", edit{"mod-worker.json",
			[]string{`, "socketOnly": true}`, `}`}}, "$.relay.scan", relaylink.NoScan},
		{"a search relay's control socket on a relative path", searchAt("control.sock"), "$.search",
			searchRelative},
		{"a staff channel's socket on a relative path", controlWith(`"staff.sock"`, `{"7f3a": "`+npub+`"}`),
			"$.control.socket", socketNotAbsolute},
		{"a staff channel with no member", controlWith(`"/run/mw/s.sock"`, `{}`), "$.control.members", noMembers},
		{"a member by an identity that isn't one", controlWith(`"/run/mw/s.sock"`, `{"7f 3a": "`+npub+`"}`),
			"$.control.members", notAMember},
		{"a member's key that isn't an npub", controlWith(`"/run/mw/s.sock"`, `{"7f3a": "npub1x"}`),
			"$.control.members", notAnNPub},
		{"two members with one key", controlWith(`"/run/mw/s.sock"`, `{"7f3a": "`+npub+`", "9b2c": "`+npub+`"}`),
			"$.control.members", sharedKey},
		{"two members with one key, written in another case", controlWith(`"/run/mw/s.sock"`,
			`{"7f3a": "`+npub+`", "9b2c": "`+strings.ToUpper(npub)+`"}`), "$.control.members", sharedKey},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			dir := testkit.TempDir(t, nil)
			path := writeSetting(t, dir)
			tc.edit.apply(t, dir)
			hookSettings(t, dir)
			_, err := readSetting(path)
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

// controlWith is the edit that serves a staff channel on socket, to members, each as the configuration's JSON gives
// them.
func controlWith(socket, members string) edit {
	return edit{"mod-worker.json", []string{`"drafts": `, `"control": {"socket": ` + socket + `, "members": ` +
		members + `}, "drafts": `}}
}

// TestTheProfileGivesStandingToTheKeysItsListNames: a profile holds no key, as every profile the relay reads, so it
// names the keys whose reports have standing by a list file beside it, one key a line, as the relay's other key lists
// are written; the worker gives those keys standing, and no other. A line that isn't a key refuses the list, by its
// number alone.
func TestTheProfileGivesStandingToTheKeysItsListNames(t *testing.T) {
	trusted, other := strings.Repeat("7f", 32), strings.Repeat("3a", 32)
	dir := testkit.TempDir(t, nil)
	path := writeSetting(t, dir)
	edit{"moderation.json", []string{`"catalogue": "catalogue.json",`,
		`"catalogue": "catalogue.json", "standing": "lists/standing",`}}.apply(t, dir)
	hookSettings(t, dir)
	list := func(text string) {
		t.Helper()
		testkit.CheckSeeds(t, "FuzzReadStanding", []byte(text))
		writeFile(t, filepath.Join(dir, "lists", "standing"), text)
	}
	list("# The reporters the desk trusts.\n\n" + trusted + "\n")
	s, err := readSetting(path)
	if err != nil {
		t.Fatalf("readSetting: %v", err)
	}
	for key, want := range map[string]bool{trusted: true, other: false} {
		if has, err := (records{standing: s.standing}).HasStanding(t.Context(), key); err != nil || has != want {
			t.Errorf("HasStanding of a key the list names %t = %t, %v; want %t", want, has, err, want)
		}
	}

	list(trusted + "\n" + "not a key\n")
	if _, err := readSetting(path); err == nil || !strings.Contains(err.Error(), "line 2") ||
		strings.Contains(err.Error(), "not a key\n") {
		t.Errorf("readSetting of a list with a line that isn't a key = %v, want it refused at line 2", err)
	}
}
