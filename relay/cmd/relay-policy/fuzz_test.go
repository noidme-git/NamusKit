package main

import (
	"bytes"
	"encoding/json"
	"io/fs"
	"maps"
	"os"
	"path/filepath"
	"reflect"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"
	"testing/fstest"
	"time"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/plugin"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/policy/rules"
	"github.com/noidme-git/NamusKit/relay/spool"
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

// hookProfile checks that the seeds of FuzzBuildProfile hold profile.
func hookProfile(t testing.TB, profile []byte) {
	t.Helper()
	testkit.CheckSeeds(t, "FuzzBuildProfile", profile)
}

// FuzzBuildProfile builds any profile, with the keys testkit.PlantKeys plants in it, as the program builds its own:
// read strictly, from a folder with the lists the public listings' template names, and from one with the tests' own
// screen; then built with every rule package's rules, the program's registry, both with no catalogue in force and no
// drafts, and with each. It holds profile.Load and profile.Build, and each rule's reading of its options, to what they
// promise: a refusal within strict's bounds that repeats no key (testkit.CheckRefusal), and no chain with it, nor
// without one; and a profile that builds without a catalogue and drafts builds with them. Its seeds hold the kit's two
// templates and the unit tests' profiles, those the program doesn't start with among them.
func FuzzBuildProfile(f *testing.F) {
	for _, path := range []string{privateMailboxTemplate, publicListingsTemplate} {
		template, err := os.ReadFile(path)
		if err != nil {
			f.Fatal(err)
		}
		hookProfile(f, template)
	}
	testkit.CheckSeeds(f, f.Name(),
		[]byte(profileJSON("", kindsRule, datesRule, holdRule, bansRule)),
		[]byte(profileJSON(`"otherTypes": "silent",`, kindsRule)),
		[]byte(profileJSON("", `{"rule": "nonesuch", "options": {}}`, `{"rule": "nonesuch", "options": {}}`)),
	)
	lists := templateLists(f)
	inForce, err := catalogue.Parse([]byte(listingsCatalogue), 0)
	if err != nil {
		f.Fatal(err)
	}
	f.Fuzz(func(t *testing.T, doc []byte) {
		planted := &fstest.MapFile{Data: testkit.PlantKeys(doc)}
		for _, folder := range []fstest.MapFS{lists, {"lists/screen.json": {Data: []byte(watchScreen)}}} {
			folder = maps.Clone(folder)
			folder["profile.json"] = planted
			loaded, err := profile.Load(folder, "profile.json")
			testkit.CheckRefusal(t, err)
			if err != nil {
				continue
			}
			// With no catalogue and no drafts, a profile with a catalogue rule, or a content rule that flags, is refused.
			var builds []bool
			for _, registry := range []*profile.Registry{rules.Registry(nil, nil), rules.Registry(inForce,
				(&draftTray{}).open)} {
				built, err := profile.Build(loaded, profile.Deps{Rules: registry})
				testkit.CheckRefusal(t, err)
				if (err == nil) != (built != nil) {
					t.Errorf("built %v, refused %v", built, err)
				}
				builds = append(builds, err == nil)
			}
			if builds[0] && !builds[1] {
				t.Error("built with no catalogue and no drafts, and refused with them")
			}
		}
	})
}

// templateLists are the lists the kit's policy templates name, by their paths beside the profile.
func templateLists(t testing.TB) fstest.MapFS {
	t.Helper()
	lists := fstest.MapFS{}
	folder := os.DirFS(filepath.Dir(publicListingsTemplate))
	names, err := fs.Glob(folder, "lists/*")
	if err != nil || len(names) == 0 {
		t.Fatalf("the templates' lists are %q, %v", names, err)
	}
	for _, name := range names {
		data, err := fs.ReadFile(folder, name)
		if err != nil {
			t.Fatal(err)
		}
		lists[name] = &fstest.MapFile{Data: data}
	}
	return lists
}

// longRun is what a seed of FuzzPublicListings gives in place of each thousand letters "s" in a row, so a text as long as
// the template takes doesn't fill the seed.
const longRun = "$THOUSAND"

// hookListing checks that the seeds of FuzzPublicListings hold raw, an event's JSON, its long runs as longRun.
func hookListing(t testing.TB, raw []byte) {
	t.Helper()
	testkit.CheckSeeds(t, "FuzzPublicListings", bytes.ReplaceAll(raw, bytes.Repeat([]byte("s"), 1000), []byte(longRun)))
}

// FuzzPublicListings decides any event a relay may hand the public listings' template, from a key the relay has never
// seen and from one whose first listing it has taken, and holds the template to its notes, apart from its rules
// (checkListed), and the plugin to its drafts' doc: only an event it accepts opens any, and each one the rules open is
// written to the spool of --drafts, whole, with nothing logged, and once, so the moderation worker reads the same. An
// event held for review is accepted once a moderator approves it. Its seeds hold every event the template's unit
// tests decide.
func FuzzPublicListings(f *testing.F) {
	testkit.CheckSeeds(f, f.Name())
	f.Fuzz(func(t *testing.T, seed []byte) {
		raw := bytes.ReplaceAll(seed, []byte(longRun), bytes.Repeat([]byte("s"), 1000))
		event, err := nostr.ParseEvent(raw)
		if err != nil {
			return
		}
		in := policy.Input{Event: event, Raw: raw, Source: policytest.NewSender("bob").Source, Received: listingsNow,
			Now: listingsNow}
		for _, listings := range []int{0, 1} {
			facts := &policytest.Facts{Now: func() time.Time { return listingsNow }}
			facts.SetTally("hold:first:"+event.PubKey, policy.Tally{N: listings}) // as the hold rule counts them
			tray := &draftTray{}
			c := listingsChain(t, tray)
			d := c.Decide(in, facts)
			c.Commit(in, d, facts)
			opened := slices.Clone(tray.drafts)
			checkDrafts(t, tray, opened)
			if d.Action != policy.Accept && len(opened) > 0 {
				t.Errorf("answered %q and opened the drafts %+v", d.Verdict, opened)
			}
			if d.Action == policy.Accept || d.Action == policy.Hold {
				checkListed(t, in)
			}
			if d.Action != policy.Hold {
				continue
			}
			held := facts.Holds[event.ID]
			held.Approved = true
			facts.Holds[event.ID] = held
			if imported := c.Decide(in, facts); imported.Action != policy.Accept {
				t.Errorf("held as %q, then approved, it got %q", d.Verdict, imported.Verdict)
			}
		}
	})
}

// checkDrafts has a plugin whose rules opened the drafts in tray write them, and checks that its spool then holds
// opened, each once, and that it logged nothing.
func checkDrafts(t *testing.T, tray *draftTray, opened []contract.TicketDraft) {
	t.Helper()
	drafts, err := spool.Open(filepath.Join(t.TempDir(), "drafts"))
	if err != nil {
		t.Fatal(err)
	}
	defer drafts.Close()
	p := &policyPlugin{tray: tray, drafts: drafts, log: func(line string) { t.Errorf("logged %q", line) }}
	if failed, kept := p.writeDrafts(), tray.take(); failed != 0 || len(kept) != 0 {
		t.Errorf("couldn't write %d of %d drafts, and kept %d for the next event", failed, len(opened), len(kept))
	}
	entries, err := drafts.List()
	if err != nil || len(entries) != len(opened) {
		t.Fatalf("the spool holds %d drafts, %v; want %d", len(entries), err, len(opened))
	}
	for _, entry := range entries {
		if !slices.ContainsFunc(opened, func(draft contract.TicketDraft) bool {
			return entry.Err == nil && reflect.DeepEqual(entry.Draft, draft)
		}) {
			t.Errorf("the spool holds %+v, which no rule opened: %+v", entry, opened)
		}
	}
}

// checkListed checks an event the public listings' template accepts, or holds for review, against its notes, apart
// from the rules it names: a kind it takes that isn't its moderators' or its operators', whose lists are empty; dated
// three days back to fifteen minutes ahead; a listing of 32 KiB of content at most, with a d, a title and an
// expiration one to thirty days on, photos on its blob server alone, prices in its currency alone, and no run of
// eight digits in its text, a space or a hyphen at most between two; and a profile whose names, as encoding/json reads
// them, are none of the reserved.
func checkListed(t *testing.T, in policy.Input) {
	t.Helper()
	event, now := in.Event, in.Now.Unix()
	isListed := slices.Contains([]nostr.Kind{0, 5, 62, 10000, 30402}, event.Kind) &&
		event.CreatedAt >= now-3*24*60*60 && event.CreatedAt <= now+15*60
	switch event.Kind {
	case 0:
		var names map[string]any
		isListed = isListed && json.Unmarshal([]byte(event.Content), &names) == nil
		for key, name := range names {
			text, _ := name.(string)
			reserved := []string{"admin", "administrator", "moderator", "support", "help desk", "official", "staff"}
			if slices.Contains([]string{"name", "display_name", "displayname", "username"}, strings.ToLower(key)) {
				isListed = isListed && !slices.Contains(reserved, strings.ToLower(strings.TrimSpace(text)))
			}
		}
	case 30402:
		one := func(name string) string {
			values := event.TagValues(name)
			isListed = isListed && len(values) == 1
			return strings.Join(values, "")
		}
		expires, err := strconv.ParseInt(one("expiration"), 10, 64)
		isListed = isListed && err == nil && expires > now+24*60*60 && expires <= now+30*24*60*60 &&
			len(event.Content) <= 32<<10 && regexp.MustCompile(`^[A-Za-z0-9_-]{1,57}$`).MatchString(one("d"))
		one("title")
		for _, photo := range event.TagValues("image") {
			isListed = isListed && strings.HasPrefix(photo, "https://blobs.example.org/")
		}
		for _, tag := range event.Tags {
			isListed = isListed && (tag[0] != "price" || len(tag) > 2 && tag[2] == "XTS")
		}
		text := slices.Concat([]string{event.Content}, event.TagValues("title"), event.TagValues("summary"),
			event.TagValues("location"))
		isListed = isListed && !slices.ContainsFunc(text, regexp.MustCompile(`[0-9](?:[ -]?[0-9]){7}`).MatchString)
	}
	if !isListed {
		t.Errorf("took %s, which the template's notes refuse", in.Raw)
	}
}
