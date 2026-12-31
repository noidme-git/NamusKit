package main

import (
	"os"
	"path/filepath"
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// catalogueJSON is a catalogue of one edition: tools, and saws among them.
func catalogueJSON(edition int) string {
	return `{"v": 1, "version": ` + strconv.Itoa(edition) + `, "namespace": "shop", "attributes": [],
		"categories": [{"id": "tools"}, {"id": "saws", "parent": "tools"}]}`
}

// sawListing is a listing (kind 30402) at the d tag d, made at made, as the key seed names signs it, in the saws,
// with tags after those.
func sawListing(t *testing.T, seed string, made time.Time, d string, tags ...[]string) nostr.Event {
	t.Helper()
	return signedEvent(t, seed, 30402, made, append([][]string{{"d", d}, {"t", "saws"}, {"t", "tools"}}, tags...),
		"for sale")
}

func TestTheRulesReadTheCatalogueInForce(t *testing.T) {
	ownFile := `{"rule": "catalogue", "options": {"kinds": [30402], "file": "@catalogue.json"}}`
	folder := testkit.TempDir(t, map[string]string{
		"catalogue.json": catalogueJSON(3),
		"slots.json":     profileJSON("", kindsRule, oneSlot),
		"checked.json":   profileJSON("", kindsRule, inCatalogue),
		"own-file.json":  profileJSON("", kindsRule, ownFile),
	})
	inForce := filepath.Join(folder, "catalogue.json")
	saw := sawListing(t, "alice", clockAt(10, 0, 0), "saw")
	plane := sawListing(t, "alice", clockAt(10, 0, 0), "plane")
	sold := sawListing(t, "alice", clockAt(10, 0, 0), "file", []string{"status", "sold"})
	tool := signedEvent(t, "alice", 30402, clockAt(10, 0, 0), [][]string{{"d", "tool"}, {"t", "tools"}}, "for sale")

	t.Run("a quota counts a listing in the category its topics name in it", func(t *testing.T) {
		p := startPolicy(t, "--profile", filepath.Join(folder, "slots.json"), "--state", t.TempDir(), "--catalogue",
			inForce)
		talk(t, p, []exchange{
			{"a key's first live listing in the saws", newRequest(t, saw, clockAt(10, 0, 0), homeAddress),
				accepted(saw)},
			{"its second", newRequest(t, plane, clockAt(10, 0, 0), homeAddress),
				refused(plane, "blocked: too many live items in this category")},
			{"a sold one, which takes no slot", newRequest(t, sold, clockAt(10, 0, 0), homeAddress), accepted(sold)},
		})
		endQuietly(t, p)
	})
	t.Run("a catalogue rule checks listings against it", func(t *testing.T) {
		p := startPolicy(t, "--profile", filepath.Join(folder, "checked.json"), "--state", t.TempDir(), "--catalogue",
			inForce)
		talk(t, p, []exchange{
			{"a listing in a leaf and its parent", newRequest(t, saw, clockAt(10, 0, 0), homeAddress), accepted(saw)},
			{"a listing in the parent alone", newRequest(t, tool, clockAt(10, 0, 0), homeAddress),
				refused(tool, "invalid: not one category and its parents")},
		})
		endQuietly(t, p)
	})
	for _, each := range []struct {
		name, profile string
		args          []string // the flags after --profile and --state
		log           string
	}{
		{"without one, a catalogue rule doesn't build", "checked.json", nil,
			"relay-policy: --profile: $.rules[1].options: no catalogue in force\n"},
		{"nor a quota's cap by category, which no listing would meet", "slots.json", nil,
			"relay-policy: --profile: $.rules[1].options.activePerCategory: no categories: this cap binds only " +
				"versions that take a slot in one\n"},
		{"a profile names no catalogue file of its own", "own-file.json", []string{"--catalogue", inForce},
			"relay-policy: --profile: $.rules[1].options.file: unknown key\n"},
	} {
		t.Run(each.name, func(t *testing.T) {
			profile, err := os.ReadFile(filepath.Join(folder, each.profile))
			if err != nil {
				t.Fatal(err)
			}
			hookProfile(t, profile)
			args := append([]string{"--profile", filepath.Join(folder, each.profile), "--state", t.TempDir()},
				each.args...)
			if log, status := startPolicy(t, args...).end(); status != 1 || log != each.log {
				t.Errorf("the program ended with status %d and the log %q, want 1 and %q", status, log, each.log)
			}
		})
	}
}
