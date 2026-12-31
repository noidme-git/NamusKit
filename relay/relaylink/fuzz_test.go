package relaylink

import (
	"encoding/json"
	"errors"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// hook checks that FuzzConfig's seeds hold c as a program's configuration writes it, the fields it doesn't give left
// out, and returns c.
func hook(t *testing.T, c Config) Config {
	t.Helper()
	fields := map[string]any{}
	if c.URL != "" {
		fields["url"] = c.URL
	}
	if c.MaxMessage != 0 {
		fields["maxMessage"] = c.MaxMessage
	}
	if c.Scan != nil {
		fields["scan"] = c.Scan
	}
	if c.SocketOnly {
		fields["socketOnly"] = true
	}
	text, err := json.Marshal(fields)
	if err != nil {
		t.Fatal(err)
	}
	testkit.CheckSeeds(t, "FuzzConfig", text)
	return c
}

// FuzzConfig reads any bytes, with the keys testkit.PlantKeys plants in them, as the relay a program's configuration
// names, as the program does, with package strict and then Check, and holds Check to its doc: it refuses a relay,
// under the path it's given and within strict's bounds, exactly when the relay has no URL or no message limit, or
// other than one way to read its stored events, its scan, with the binary at an absolute path, or its socket alone;
// and Open opens each relay Check takes, its stored events read from the scan it names, or from no source but the
// socket. Its seeds hold every relay a unit table gives.
func FuzzConfig(f *testing.F) {
	testkit.CheckSeeds(f, f.Name(), []byte(`{"url":"$BEARER","maxMessage":1,"scan":["$KEY"]}`),
		[]byte(`{"url":"u","maxMessage":9223372036854775807,"scan":["/scan"],"socketOnly":false}`),
		[]byte(`{"url":"u","maxMessage":1,"scan":[""]}`), []byte(`{"url":"u","maxMessage":-1,"socketOnly":true}`))
	f.Fuzz(func(t *testing.T, given []byte) {
		var c Config
		if strict.Decode(testkit.PlantKeys(given), &c) != nil {
			return // not a relay's section: package strict's own fuzz test holds its refusals to their promises
		}
		var collected strict.Collector
		c.Check("$.relay", &collected)
		err := collected.Err()
		testkit.CheckRefusal(t, err)
		hasScan := len(c.Scan) > 0
		isRelay := c.URL != "" && c.MaxMessage > 0 && hasScan != c.SocketOnly &&
			(!hasScan || strings.HasPrefix(c.Scan[0], "/"))
		if (err == nil) != isRelay {
			t.Errorf("Check of %+v = %v", c, err)
		}
		if refusals, isRefusals := errors.AsType[strict.Errors](err); isRefusals {
			for _, refusal := range refusals {
				if !strings.HasPrefix(refusal.Path, "$.relay.") {
					t.Errorf("refused at %s, outside the relay's section", refusal.Path)
				}
			}
			return
		}
		link, err := c.Open(testkit.NewManualClock(start))
		if err != nil || link.Live == nil || (link.Stored != nil) != hasScan {
			t.Errorf("Open of %+v = %+v, %v", c, link, err)
		}
	})
}
