package main

import (
	"bufio"
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"net"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"
	"unicode"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/staff"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// hookSettings checks that the seeds of FuzzReadConfig and FuzzReadProfile hold the configuration and the profile
// writeSetting wrote in dir, as a test then changed them, each with dir as "/srv/worker", so a run in another folder
// gives the same seeds.
func hookSettings(t *testing.T, dir string) {
	t.Helper()
	for file, fuzz := range map[string]string{"mod-worker.json": "FuzzReadConfig", "moderation.json": "FuzzReadProfile"} {
		data, err := os.ReadFile(filepath.Join(dir, file))
		if err != nil {
			t.Fatal(err)
		}
		testkit.CheckSeeds(t, fuzz, bytes.ReplaceAll(data, []byte(dir), []byte("/srv/worker")))
	}
}

// configServing is a configuration the worker reads, with section, such as the export's, as its JSON gives it.
func configServing(section string) []byte {
	return []byte(`{"v":1,"instance":"instance.json",` +
		`"relay":{"url":"ws://[::1]:7777/","maxMessage":131072,"socketOnly":true},` +
		`"store":["/usr/local/bin/relay-store"],"drafts":"/srv/drafts","bans":"/srv/bans",` + section + `}`)
}

// staffIdentity is a member of staff's identity, as the case journal's rule and the staff channel's docs give it:
// ASCII letters, digits, and - _ . or :, at most 128 bytes with "staff:" before it.
const staffIdentity = `[A-Za-z0-9._:-]{1,122}`

// FuzzReadConfig reads any file as the worker's configuration, and holds readConfig to what every loader promises
// (testkit.CheckLoad), and a configuration it takes to the worker's rules: its version; the instance file as a path
// the worker opens from any folder; the drafts' folder and the ban list named; a store command and a relay's scan
// whose binaries are at absolute paths; a search relay's control socket, if any, at one too; an export route on a
// loopback address and port alone, as package net reads it, under an https origin, at no pace below zero; and a staff
// channel at an absolute socket, for one member or more, each by an identity the case journal takes and with a key no
// other member has. Its seeds hold every configuration a unit table reads.
func FuzzReadConfig(f *testing.F) {
	path := filepath.Join(f.TempDir(), "mod-worker.json")
	testkit.CheckSeeds(f, f.Name(), configServing(`"control":{"socket":"/run/mw/s.sock","members":{"$KEY":"$NSEC"}}`))
	identity := regexp.MustCompile(`^staff:` + staffIdentity + `$`)
	f.Fuzz(func(t *testing.T, given []byte) {
		c, isTaken := testkit.CheckLoad(t, path, given, readConfig)
		if !isTaken {
			return
		}
		var relay strict.Collector
		c.Relay.Check("$.relay", &relay)
		if c.V != 1 || !filepath.IsAbs(c.Instance) || c.Drafts == "" || c.Bans == "" || len(c.Store) == 0 ||
			!filepath.IsAbs(c.Store[0]) || c.Search != "" && !filepath.IsAbs(c.Search) || relay.Err() != nil {
			t.Errorf("took the configuration %+v, whose relay is refused with %v", c, relay.Err())
		}
		if export := c.Export; export != nil && (!isLoopbackPort(export.Listen) || !config.IsOrigin(export.Origin) ||
			export.Burst < 0 || export.Every < 0) {
			t.Errorf("took the export route %+v", *export)
		}
		if c.Control == nil {
			return
		}
		keys := map[string]bool{}
		for member, key := range c.Control.keys() {
			if !identity.MatchString(member) || len(key) != 64 || keys[key] {
				t.Errorf("took the members %q", c.Control.Members)
			}
			keys[key] = true
		}
		if len(keys) == 0 || !filepath.IsAbs(c.Control.Socket) {
			t.Errorf("took the staff channel %+v", *c.Control)
		}
	})
}

// isLoopbackPort reports whether address is a loopback IP address and a port a server can listen on, as package net
// reads them.
func isLoopbackPort(address string) bool {
	host, port, err := net.SplitHostPort(address)
	if err != nil {
		return false
	}
	host, _, _ = strings.Cut(host, "%") // an IPv6 address's zone
	number, err := strconv.ParseUint(port, 10, 16)
	return err == nil && number > 0 && net.ParseIP(host).IsLoopback()
}

// FuzzReadProfile reads any file as the worker's moderation profile, and holds readProfile to what every loader
// promises (testkit.CheckLoad), and a profile it takes to the worker's rules: its version; the catalogue, the
// notices' templates, the rota, and the standing list when it names one, each as a path the worker opens from any
// folder; a webhook for the clocks' alerts; and a time zone that is one. Its seeds hold every profile a unit table
// reads.
func FuzzReadProfile(f *testing.F) {
	path := filepath.Join(f.TempDir(), "moderation.json")
	testkit.CheckSeeds(f, f.Name(), []byte(`{"v":1,"catalogue":"$KEY"}`))
	f.Fuzz(func(t *testing.T, given []byte) {
		p, isTaken := testkit.CheckLoad(t, path, given, readProfile)
		if !isTaken {
			return
		}
		for _, named := range []string{p.Catalogue, p.Notices.Templates, p.Alerts.Rota} {
			if !filepath.IsAbs(named) {
				t.Errorf("took a profile whose file %q the worker would open by the folder it runs in", named)
			}
		}
		if p.V != 1 || p.Standing != "" && !filepath.IsAbs(p.Standing) || p.Alerts.Webhook.URL == (config.Secret{}) {
			t.Errorf("took the profile %+v", p)
		}
		if zone, err := time.LoadLocation(p.Notices.Zone); err != nil || zone == time.Local {
			t.Errorf("took the time zone %q (%v)", p.Notices.Zone, err)
		}
	})
}

// FuzzReadStanding reads any file as the list of the keys a profile gives standing, and holds readStanding to the
// list's doc, line by line, apart from the code: a line is one key, 64 lowercase hex digits, or blank, or a comment,
// whatever space is around it; a list of such lines gives its keys, each once, in the order they first come; and any
// other list is refused with no keys, by the number of its first line that is none of the three, in words that repeat
// nothing of it. Its seeds hold every list a unit test reads.
func FuzzReadStanding(f *testing.F) {
	path := filepath.Join(f.TempDir(), "standing")
	a, b := strings.Repeat("7f", 32), strings.Repeat("3a", 32)
	testkit.CheckSeeds(f, f.Name(), nil, []byte(a+"\r\n\t"+b+" \n#"+a+"\n"+b+"\n\n"+a), []byte(a+" "+b),
		[]byte(strings.ToUpper(a)), []byte("\n\n"+a[1:]+"\n"+a+"0"))
	aKey := regexp.MustCompile(`^[0-9a-f]{64}$`)
	f.Fuzz(func(t *testing.T, list []byte) {
		if err := os.WriteFile(path, list, 0o600); err != nil {
			t.Fatal(err)
		}
		var want []string
		wantErr := ""
		for index, line := range strings.Split(string(list), "\n") {
			line = strings.TrimFunc(line, unicode.IsSpace)
			switch {
			case line == "" || line[0] == '#':
				continue
			case !aKey.MatchString(line):
				want, wantErr = nil, "line "+strconv.Itoa(index+1)+": "+string(errNotAKey)
			case !slices.Contains(want, line):
				want = append(want, line)
			}
			if wantErr != "" {
				break
			}
		}
		keys, err := readStanding(path)
		if !slices.Equal(keys, want) || (err == nil) != (wantErr == "") || err != nil && err.Error() != wantErr {
			t.Errorf("read %q as %q, %v; want %q, %q", list, keys, err, want, wantErr)
		}
	})
}

// FuzzOpenSession reads any bytes as what a connection to the staff channel sends first, and holds openSession to its
// doc and the protocol's, apart from the code: the first line, of at most 1,024 bytes with its newline, opens a
// session only when it's one JSON object of the protocol's version and one member's identity alone, and gives that
// member as the stores name them, with every byte after the line left for the session; the line a bridge writes opens
// one for any identity the case journal takes; and a refusal gives no member, and is answered in one line of the
// protocol. Its seeds hold every opening a unit table sends.
func FuzzOpenSession(f *testing.F) {
	testkit.CheckSeeds(f, f.Name(), []byte(`{"v":1,"staff":"7f3a"}`+"\n"+`{"v":1,"op":"queue"}`+"\n"),
		[]byte(` { "staff" : "\u0037f3a" , "v" : 1 } `+"\r\n"), []byte(`{"v":1,"staff":"7f3a"}`), []byte("\n\n"), nil,
		[]byte(`{"v":1,"staff":"`+strings.Repeat("a", 122)+`"}`+"\n"),
		[]byte(`{"v":1,"staff":"`+strings.Repeat("a", 123)+`"}`+"\n"),
		[]byte(`{"v":1,"staff":"7f3a"}`+strings.Repeat(" ", mostSessionLine-len(`{"v":1,"staff":"7f3a"}`)-1)+"\nnext"),
		[]byte(strings.Repeat(" ", mostSessionLine)+"\n"), []byte(strings.Repeat(" ", mostSessionLine-1)),
		[]byte(`{"v":1,"staff":"7f3a","staff":"9b2c"}`+"\n"), []byte(`{"v":1,"Staff":"7f3a"}`+"\n"),
		[]byte(`{"v":1.0,"staff":"7f3a"}`+"\n"), []byte(`{"v":1,"staff":"7f3a"}{}`+"\n"))
	aBridges := regexp.MustCompile(`^\{"v":1,"staff":"(` + staffIdentity + `)"\}$`)
	identity := regexp.MustCompile(`^` + staffIdentity + `$`)
	f.Fuzz(func(t *testing.T, stream []byte) {
		line, rest, isWhole := bytes.Cut(stream, []byte("\n"))
		lines := bufio.NewReaderSize(bytes.NewReader(stream), mostSessionLine)
		by, err := openSession(lines)
		bridged := aBridges.FindSubmatch(line)
		switch {
		case !isWhole && len(stream) < mostSessionLine:
			if !errors.Is(err, io.EOF) {
				t.Errorf("a first line that never ends opened %q, %v; want io.EOF", by, err)
			}
		case !isWhole || len(line)+1 > mostSessionLine:
			if !errors.Is(err, staff.TooLong) {
				t.Errorf("a first line of %d bytes opened %q, %v; want %q", len(line), by, err, staff.TooLong)
			}
		case bridged != nil && (err != nil || by != "staff:"+string(bridged[1])):
			t.Errorf("the line a bridge writes, %s, opened %q, %v", line, by, err)
		}
		if err != nil {
			var answer bytes.Buffer
			refuseErr := staff.Refuse(&answer, err)
			refusal, isLine := bytes.CutSuffix(answer.Bytes(), []byte("\n"))
			if refuseErr != nil || by != "" || !isLine || bytes.Contains(refusal, []byte("\n")) ||
				!bytes.HasPrefix(refusal, []byte(`{"v":1,"ok":false,"error":"`)) {
				t.Errorf("refused with %v, for %q, answered as %q (%v)", err, by, answer.Bytes(), refuseErr)
			}
			return
		}
		var fields map[string]json.RawMessage
		var opening struct {
			V     int
			Staff string
		}
		if json.Unmarshal(line, &fields) != nil || json.Unmarshal(line, &opening) != nil || len(fields) != 2 ||
			fields["v"] == nil || fields["staff"] == nil || testkit.ReadJSON(line).HasDuplicateKey || opening.V != 1 ||
			!identity.MatchString(opening.Staff) || by != "staff:"+opening.Staff {
			t.Errorf("the line %s opened a session for %q", line, by)
		}
		if left, err := io.ReadAll(lines); err != nil || !bytes.Equal(left, rest) {
			t.Errorf("left %q for the session (%v), want %q", left, err, rest)
		}
	})
}
