package main

import (
	"bytes"
	"os"
	"testing"
	"testing/fstest"

	"github.com/noidme-git/NamusKit/relay/policy/plugin"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/policy/rules"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// FuzzServe gives the program any input, as a relay writes its requests, and holds it to the line protocol, which
// pairs each reply with the request it answers by their order alone: the program ends with status 0, and answers
// each line of the input in order, with exactly one reply line each, a JSON object ended by its newline that names
// the event plugin.EventID finds in the line, or none for a line longer than the program reads; with a profile that
// leaves requests of other types unanswered, it answers each line but those. Its seeds hold the lines the unit tables
// send, each followed by a request the program accepts.
func FuzzServe(f *testing.F) {
	// Beside the unit tables' lines: no input, lines of nothing but a newline or spaces, a request on a last line
	// with no newline, and a request received at the latest date one may give, before one received at the test's
	// start.
	request := func(received string) string {
		return `{"type":"new","event":{"id":"` + fuzzID + `","pubkey":"` + fuzzID + `","created_at":1798192800,` +
			`"kind":1,"tags":[],"content":"","sig":"` + fuzzID + fuzzID + `"},"receivedAt":` + received +
			`,"sourceType":"IP4","sourceInfo":"192.0.2.9"}`
	}
	testkit.CheckSeeds(f, f.Name(),
		[]byte(""),
		[]byte("\n\n \n"),
		[]byte(request("1798192800")),
		[]byte(request("9007199254740991")+"\n"+request("1798192800")+"\n"),
	)
	f.Fuzz(func(t *testing.T, input []byte) {
		lines := inputLines(input)
		for _, profile := range []struct {
			header   string
			isSilent bool
		}{{"", false}, {`"otherTypes": "silent",`, true}} {
			var replies, log bytes.Buffer
			args := append([]string{"--test-clock", testStart},
				policyFlags(t, profileJSON(profile.header, kindsRule, datesRule))...)
			if status := run(args, bytes.NewReader(input), &replies, &log, func(chan<- os.Signal) {}); status != 0 {
				t.Fatalf("the program ended with status %d and the log %q", status, log.String())
			}
			var answered [][]byte
			for _, line := range lines {
				if _, err := plugin.ParseRequest(line); !profile.isSilent || !isOtherType(err) {
					answered = append(answered, line)
				}
			}
			got := inputLines(replies.Bytes())
			if len(got) != len(answered) {
				t.Fatalf("%d replies to %d lines it answers (otherTypes %q)", len(got), len(answered), profile.header)
			}
			for index, reply := range got {
				checkServed(t, answered[index], reply)
			}
		}
	})
}

// fuzzID is 64 lowercase hex digits, an event's ID, its key and half its signature in FuzzServe's seeds: not the hex
// key testkit.PlantKeys plants.
const fuzzID = "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"

// inputLines are the lines of input as a relay writes them, and as the program reads them: each ended by a newline,
// but perhaps the last.
func inputLines(input []byte) [][]byte {
	lines := bytes.SplitAfter(input, []byte("\n"))
	if len(lines[len(lines)-1]) == 0 {
		lines = lines[:len(lines)-1]
	}
	return lines
}

// checkServed checks the reply to line: one JSON object that strict reads as a reply, ended by its newline, that names
// the event plugin.EventID finds in the line, or none for a line longer than the program reads.
func checkServed(t *testing.T, line, reply []byte) {
	t.Helper()
	var got struct {
		ID     string  `json:"id"`
		Action string  `json:"action"`
		Msg    *string `json:"msg"`
	}
	want := plugin.EventID(line)
	if len(bytes.TrimSuffix(line, []byte("\n"))) > maxLine {
		want = ""
	}
	if !bytes.HasSuffix(reply, []byte("\n")) || strict.Decode(reply, &got) != nil || got.ID != want {
		t.Errorf("answered %.200q with %q, want a reply about %q", line, reply, want)
	}
}

// FuzzBuildProfile builds any profile, with the keys testkit.PlantKeys plants in it, as the program builds its own:
// read strictly, then built with every rule package's rules, the program's registry, with no catalogue in force. It
// holds profile.Load and profile.Build, and each rule's reading of its options, to what they promise: a refusal within
// strict's bounds that repeats no key (testkit.CheckRefusal), and no chain with it, nor without one. Its seeds hold
// the private mailbox's template and the unit tests' profiles.
func FuzzBuildProfile(f *testing.F) {
	template, err := os.ReadFile(privateMailboxTemplate)
	if err != nil {
		f.Fatal(err)
	}
	testkit.CheckSeeds(f, f.Name(), template,
		[]byte(profileJSON("", kindsRule, datesRule, holdRule, bansRule)),
		[]byte(profileJSON(`"otherTypes": "silent",`, kindsRule)),
		[]byte(profileJSON("", `{"rule": "nonesuch", "options": {}}`, `{"rule": "nonesuch", "options": {}}`)),
	)
	f.Fuzz(func(t *testing.T, doc []byte) {
		loaded, err := profile.Load(fstest.MapFS{"profile.json": {Data: testkit.PlantKeys(doc)}}, "profile.json")
		testkit.CheckRefusal(t, err)
		if err != nil {
			return
		}
		// No catalogue and no drafts: a profile with a catalogue rule, or a content rule that flags, is refused.
		built, err := profile.Build(loaded, profile.Deps{Rules: rules.Registry(nil, nil)})
		testkit.CheckRefusal(t, err)
		if (err == nil) != (built != nil) {
			t.Errorf("built %v, refused %v", built, err)
		}
	})
}
