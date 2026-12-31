package testkit_test

import (
	"errors"
	"os"
	"path/filepath"
	"testing"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// setting is a file the tests' loaders read.
type setting struct {
	V    int    `json:"v"`
	Name string `json:"name"`
}

// readSetting reads a setting as a program reads its own file: strictly, with no key in it.
func readSetting(path string) (setting, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return setting{}, err
	}
	var s setting
	if err := strict.DecodeFile(data, &s, config.RefuseInlineKeys()); err != nil {
		return setting{}, err
	}
	return s, nil
}

// TestCheckLoadGivesWhatALoaderTook: a loader that keeps its promises passes, on a file it takes, which CheckLoad
// gives as it was read, and on one it refuses, whether for its form or for a key planted in it.
func TestCheckLoadGivesWhatALoaderTook(t *testing.T) {
	path := filepath.Join(t.TempDir(), "setting.json")
	for _, test := range []struct {
		given string
		want  setting
		taken bool
	}{
		{`{"v":1,"name":"a relay"}`, setting{V: 1, Name: "a relay"}, true},
		{`{"v":1,"name":"a relay","port":1}`, setting{}, false},
		{`{"v":1,"name":"$KEY"}`, setting{}, false},
	} {
		r := &recorder{TB: t}
		got, isTaken := testkit.CheckLoad(r, path, []byte(test.given), readSetting)
		if got != test.want || isTaken != test.taken || len(r.reported) != 0 {
			t.Errorf("CheckLoad of %s = %+v, %t, failing with %q; want %+v, %t", test.given, got, isTaken, r.reported,
				test.want, test.taken)
		}
	}
}

// TestCheckLoadFailsALoaderThatBreaksAPromise: a loader fails that gives a value with its refusal, reads one file two
// ways, takes a file with a key written in it, or refuses one with an error that isn't strict's.
func TestCheckLoadFailsALoaderThatBreaksAPromise(t *testing.T) {
	refusal := strict.Errors{{Path: "$.name", Problem: strict.UnknownKey}}
	readings := 0
	tests := []struct {
		name  string
		given string
		load  func(path string) (setting, error)
	}{
		{"a value with its refusal", "{}", func(string) (setting, error) { return setting{V: 1}, refusal }},
		{"another value on each reading", "{}", func(string) (setting, error) {
			readings++
			return setting{V: readings}, nil
		}},
		{"a refusal on one reading alone", "{}", func(string) (setting, error) {
			if readings++; readings%2 == 0 {
				return setting{}, refusal
			}
			return setting{}, nil
		}},
		{"a key taken", `{"name":"$KEY"}`, func(string) (setting, error) { return setting{}, nil }},
		{"a refusal that isn't strict's", "{}", func(string) (setting, error) {
			return setting{}, errors.New("not read")
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			r := &recorder{TB: t}
			testkit.CheckLoad(r, filepath.Join(t.TempDir(), "setting.json"), []byte(test.given), test.load)
			if len(r.reported) == 0 {
				t.Error("CheckLoad passed")
			}
		})
	}
}
