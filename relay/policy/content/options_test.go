package content_test

import (
	"errors"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/policy/access"
	"github.com/noidme-git/NamusKit/relay/policy/content"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// at is a path under the options of the profile's first rule.
func at(path string) string {
	return "$.rules[0].options" + path
}

// optionFiles are files, and beside them a screen its reader refuses, lists/broken.json.
func optionFiles() map[string]string {
	lists := files()
	lists["lists/broken.json"] = `{"v": 1, "detectors": [{"id": "number", "type": "digits", "class": "contact",
	  "minrun": 8}]}`
	return lists
}

// TestTheOptionsAreRefusedAtTheirPaths: options the rule can't run by are refused, each fault at its path, all at
// once, and the profile doesn't build.
func TestTheOptionsAreRefusedAtTheirPaths(t *testing.T) {
	const fields, on = `"fields": [{"kinds": [1], "content": true}]`, `"on": [{"classes": ["contact"], "action": "reject"}]`
	const screen = `"screen": "@lists/screen.json"`
	tests := []struct {
		name    string
		options string
		want    strict.Errors
	}{
		{"no screen", `{` + fields + `, ` + on + `}`, strict.Errors{{Path: at(".screen"), Problem: content.NoScreen}}},
		{"a screen no file holds", `{"screen": "@lists/none.json", ` + fields + `, ` + on + `}`,
			strict.Errors{{Path: at(".screen"), Problem: profile.UnknownReference}}},
		{"a screen that names a set", `{"screen": "@words", ` + fields + `, ` + on + `}`,
			strict.Errors{{Path: at(".screen"), Problem: content.ScreenNotAFile}}},
		{"a screen its reader refuses", `{"screen": "@lists/broken.json", ` + fields + `, ` + on + `}`,
			strict.Errors{{Path: at(".screen"), Problem: "text screen document: unexpectedKey at /detectors/0/minrun"}}},
		{"no fields", `{` + screen + `, ` + on + `}`, strict.Errors{{Path: at(".fields"), Problem: content.NoFields}}},
		{"an entry of fields with no kinds, and one that reads nothing", `{` + screen + `, "fields": [
		    {"content": true}, {"kinds": [2]}], ` + on + `}`, strict.Errors{
			{Path: at(".fields[0].kinds"), Problem: content.NoKinds},
			{Path: at(".fields[1]"), Problem: content.NothingRead},
		}},
		{"a kind out of range, and one read twice", `{` + screen + `, "fields": [
		    {"kinds": [1, 70000], "content": true}, {"kinds": [3, 1], "content": true}], ` + on + `}`, strict.Errors{
			{Path: at(".fields[0].kinds[1]"), Problem: content.BadKind},
			{Path: at(".fields[1].kinds[1]"), Problem: content.RepeatedKind},
		}},
		{"content and metadata both", `{` + screen + `, "fields": [{"kinds": [0], "content": true,
		    "metadata": ["name"]}], ` + on + `}`, strict.Errors{{Path: at(".fields[0]"), Problem: content.ContentAndMetadata}}},
		{"fields a reason can't name", `{` + screen + `, "fields": [{"kinds": [1], "tags": ["Title", ""]},
		    {"kinds": [0], "metadata": ["displayName"]}], ` + on + `}`, strict.Errors{
			{Path: at(".fields[0].tags[0]"), Problem: content.BadField},
			{Path: at(".fields[0].tags[1]"), Problem: content.BadField},
			{Path: at(".fields[1].metadata[0]"), Problem: content.BadField},
		}},
		{"a field an entry reads twice", `{` + screen + `, "fields": [
		    {"kinds": [1], "content": true, "tags": ["title", "content", "title"]}], ` + on + `}`, strict.Errors{
			{Path: at(".fields[0].tags[1]"), Problem: content.RepeatedField},
			{Path: at(".fields[0].tags[2]"), Problem: content.RepeatedField},
		}},
		{"no actions", `{` + screen + `, ` + fields + `}`, strict.Errors{{Path: at(".on"), Problem: content.NoActions}}},
		{"an action with no classes, one with a class no reason names, and one mapping a class again", `{` + screen +
			`, ` + fields + `, "on": [{"action": "hold"}, {"classes": ["Contact", "contact"], "action": "reject"},
		    {"classes": ["contact"], "action": "hold"}]}`, strict.Errors{
			{Path: at(".on[0].classes"), Problem: content.NoClasses},
			{Path: at(".on[1].classes[0]"), Problem: content.BadClass},
			{Path: at(".on[2].classes[0]"), Problem: content.RepeatedClass},
		}},
		{"classes named as the rule's own answers", `{` + screen + `, ` + fields + `, "on": [
		    {"classes": ["contact", "metadata"], "action": "reject"}, {"classes": ["unscreened"], "action": "hold"}]}`,
			strict.Errors{
				{Path: at(".on[0].classes[1]"), Problem: content.ReservedClass},
				{Path: at(".on[1].classes[0]"), Problem: content.ReservedClass},
			}},
		{"an action that isn't one", `{` + screen + `, ` + fields + `, "on": [{"classes": ["contact"], "action": "ban"}]}`,
			strict.Errors{{Path: at(".on[0].action"), Problem: content.UnknownAction}}},
		{"no action", `{` + screen + `, ` + fields + `, "on": [{"classes": ["contact"]}]}`,
			strict.Errors{{Path: at(".on[0].action"), Problem: content.UnknownAction}}},
		{"words on a hold, and words on two lines", `{` + screen + `, ` + fields + `, "on": [
		    {"classes": ["listed"], "action": "hold", "words": "held"},
		    {"classes": ["contact"], "action": "reject", "words": "two\nlines"}]}`, strict.Errors{
			{Path: at(".on[0].words"), Problem: content.WordsOnlyOnReject},
			{Path: at(".on[1].words"), Problem: profile.BadWords},
		}},
		{"a flag with no clock, a clock on a reject, and a clock no ticket names", `{` + screen + `, ` + fields +
			`, "on": [{"classes": ["watched"], "action": "flag"},
		    {"classes": ["contact"], "action": "reject", "clock": "standard"},
		    {"classes": ["link"], "action": "flag", "clock": "Soon"}]}`, strict.Errors{
			{Path: at(".on[0].clock"), Problem: content.NoClock},
			{Path: at(".on[1].clock"), Problem: content.ClockOnlyOnFlag},
			{Path: at(".on[2].clock"), Problem: content.BadClock},
		}},
		{"an action's field no entry reads", `{` + screen + `, ` + fields + `, "on": [
		    {"classes": ["contact"], "action": "reject", "fields": ["content", "title"]}]}`,
			strict.Errors{{Path: at(".on[0].fields[1]"), Problem: content.UnknownField}}},
		{"an exemption no file holds, and one with a value that isn't a key", `{` + screen + `, ` + fields + `, "on": [
		    {"classes": ["contact"], "action": "reject", "exempt": "@lists/nobody"},
		    {"classes": ["link"], "action": "reject", "exempt": "@lists/screen.json"}]}`, strict.Errors{
			{Path: at(".on[0].exempt"), Problem: profile.UnknownReference},
			{Path: at(".on[1].exempt"), Problem: access.BadKey},
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzOptions", []byte(test.options))
			var box inbox
			_, err := build(optionFiles(), box.open, rule(test.options))
			got, _ := errors.AsType[strict.Errors](err)
			if !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}

// TestAFlagNeedsAProgramThatTakesDrafts: a program that gives Register nowhere to open drafts builds no rule that
// flags, and refuses its action at its path; the same options build when it gives one.
func TestAFlagNeedsAProgramThatTakesDrafts(t *testing.T) {
	_, err := build(files(), nil, rule(standard))
	want := strict.Errors{{Path: at(".on[4].action"), Problem: content.NoDrafts}}
	if got, _ := errors.AsType[strict.Errors](err); !slices.Equal(got, want) {
		t.Errorf("got %v, want %v", err, want)
	}
	var box inbox
	if _, err := build(files(), box.open, rule(standard)); err != nil {
		t.Errorf("with somewhere to open drafts: %v", err)
	}
}
