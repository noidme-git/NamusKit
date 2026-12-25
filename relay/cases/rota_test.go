package cases_test

import (
	"encoding/binary"
	"errors"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// testZone is the zone the sample rotas name: its clocks follow a POSIX rule with a summer hour, five hours behind
// UTC in winter and four in summer, from the second Sunday in March at 02:00 to the first Sunday in November at
// 02:00. The test makes it, so no test reads the machine's zone database, whose rules may change.
const testZone, testZoneRule = "Test/Eastern", "EST5EDT,M3.2.0,M11.1.0"

// zoneOf is a zone named name whose clocks follow rule, a POSIX TZ string, at every time: a TZif file of version 2
// (RFC 8536) with one local time type, no transitions and rule as its footer, read with time.LoadLocationFromTZData.
func zoneOf(t *testing.T, name, rule string) *time.Location {
	t.Helper()
	header := func(typeCount, charCount uint32) []byte {
		h := append([]byte("TZif2"), make([]byte, 15)...)
		// The UT and standard indicators, leap seconds, transitions, local time types and designation bytes.
		for _, count := range []uint32{0, 0, 0, 0, typeCount, charCount} {
			h = binary.BigEndian.AppendUint32(h, count)
		}
		return h
	}
	data := header(0, 0)                          // the 32-bit block, which a reader of version 2 passes over
	data = append(data, header(1, 4)...)          // the 64-bit block
	data = binary.BigEndian.AppendUint32(data, 0) // the one type's offset, which the footer's rule overrides
	data = append(data, 0, 0)                     // not summer time, its designation at byte 0
	data = append(data, "STD\x00"...)             // the designation
	data = append(data, "\n"+rule+"\n"...)        // the footer
	zone, err := time.LoadLocationFromTZData(name, data)
	if err != nil {
		t.Fatalf("LoadLocationFromTZData: %v", err)
	}
	return zone
}

// zones is a zone database that holds only the test zone.
func zones(t *testing.T) func(name string) (*time.Location, error) {
	zone := zoneOf(t, testZone, testZoneRule)
	return func(name string) (*time.Location, error) {
		if name != testZone {
			return nil, errors.New("no such zone")
		}
		return zone, nil
	}
}

// sampleRota is a page's rota with made-up recipients, as a test's: on weekdays a day desk from 09:00 to 17:00 and
// a night desk from 17:00 to 09:00 the next morning; at weekends a weekend desk from 09:00 to 09:00 the next
// morning, and a lead with it on Sunday. Warnings go to a queue, pages to the on-call, and missed clocks to the
// on-call, the lead and an officer.
const sampleRota = `{
	"zone": "Test/Eastern",
	"shifts": [
		{"days": ["mon", "tue", "wed", "thu", "fri"], "starts": "09:00", "ends": "17:00", "onCall": ["day-desk"]},
		{"days": ["mon", "tue", "wed", "thu", "fri"], "starts": "17:00", "ends": "09:00", "onCall": ["night-desk"]},
		{"days": ["sat", "sun"], "starts": "09:00", "ends": "09:00", "onCall": ["weekend-desk"]},
		{"days": ["sun"], "starts": "09:00", "ends": "09:00", "onCall": ["lead"]}
	],
	"routes": {
		"warn": {"to": ["queue"]},
		"page": {"toOnCall": true},
		"missed": {"toOnCall": true, "to": ["lead", "officer"]}
	}
}`

// readRota reads a rota as a page's reader does, with the test's zones.
func readRota(t *testing.T, raw string) cases.Rota {
	t.Helper()
	rota, err := cases.ParseRota([]byte(raw), zones(t))
	if err != nil {
		t.Fatalf("ParseRota: %v", err)
	}
	return rota
}

// alertAt is an alert at level, as Scan gives one.
func alertAt(level cases.Level) cases.Alert {
	return cases.Alert{Number: cases.TicketNumberOf("report-1"), Class: "urgent", Promise: cases.Resolution,
		Due: at(1_900_000_000), Level: level}
}

func TestRouteFollowsTheShifts(t *testing.T) {
	rota := readRota(t, sampleRota)
	tests := []struct {
		name  string
		level cases.Level
		now   time.Time
		want  []string
	}{
		{"a warning, to its named recipients", cases.Warn, at(1_804_888_799), []string{"queue"}},
		{"Friday 16:59:59, the day desk", cases.Page, at(1_804_888_799), []string{"day-desk"}},
		{"Friday 17:00, the night desk", cases.Page, at(1_804_888_800), []string{"night-desk"}},
		{"Saturday 08:59:59, Friday's night desk still", cases.Page, at(1_804_946_399), []string{"night-desk"}},
		{"Saturday 09:00, the weekend desk", cases.Page, at(1_804_946_400), []string{"weekend-desk"}},
		{"Sunday 08:59:59, Saturday's weekend desk still", cases.Page, at(1_805_029_199), []string{"weekend-desk"}},
		{"Sunday 09:00, both of Sunday's shifts", cases.Page, at(1_805_029_200), []string{"weekend-desk", "lead"}},
		{"Sunday 09:00, missed: the on-call, then the named, each once", cases.Missed, at(1_805_029_200),
			[]string{"weekend-desk", "lead", "officer"}},
		{"Monday 08:59:59, Sunday's shifts still", cases.Page, at(1_805_115_599), []string{"weekend-desk", "lead"}},
		{"Monday 09:00, the day desk", cases.Page, at(1_805_115_600), []string{"day-desk"}},
		{"a time given in another zone, read in the rota's", cases.Page,
			at(1_805_115_600).In(time.FixedZone("", 19800)), []string{"day-desk"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := rota.Route(alertAt(test.level), test.now); !reflect.DeepEqual(got, test.want) {
				t.Errorf("Route = %q, want %q", got, test.want)
			}
		})
	}
}

func TestRouteFollowsTheZonesClocks(t *testing.T) {
	// twoShifts is a rota of two shifts every day, changing at change and at 14:00.
	twoShifts := func(change string) cases.Rota {
		return readRota(t, `{"zone": "Test/Eastern", "shifts": [
			{"starts": "`+change+`", "ends": "14:00", "onCall": ["early"]},
			{"starts": "14:00", "ends": "`+change+`", "onCall": ["late"]}
		], "routes": {"page": {"toOnCall": true}}}`)
	}
	weekdays := readRota(t, sampleRota)
	tests := []struct {
		name string
		rota cases.Rota
		now  time.Time
		want string
	}{
		// 13:30 UTC on a Tuesday is 08:30 in winter and 09:30 in summer: the shift changes at 09:00 on the zone's
		// clocks, so at that time of day the night desk has the week before the clocks go forward, and the day
		// desk the week after.
		{"13:30 UTC on the Tuesday before the clocks go forward", weekdays, at(1_804_599_000), "night-desk"},
		{"13:30 UTC on the Tuesday after they go forward", weekdays, at(1_805_203_800), "day-desk"},
		{"08:59:59 on the zone's clocks, the Tuesday after", weekdays, at(1_805_201_999), "night-desk"},
		{"09:00 on the zone's clocks, the Tuesday after", weekdays, at(1_805_202_000), "day-desk"},
		{"13:30 UTC on the Tuesday before the clocks go back", weekdays, at(1_825_162_200), "day-desk"},
		{"13:30 UTC on the Tuesday after they go back", weekdays, at(1_825_767_000), "night-desk"},
		// The clocks go from 01:59:59 to 03:00 on 14 March 2027: a shift starting at 02:30 starts as they pass it.
		{"01:59:59 as the clocks go forward", twoShifts("02:30"), at(1_805_007_599), "late"},
		{"03:00, a second later", twoShifts("02:30"), at(1_805_007_600), "early"},
		// The clocks go from 01:59:59 back to 01:00 on 7 November 2027: a shift that ends at 01:30 is on again
		// while the hour repeats.
		{"01:29:59, the first time", twoShifts("01:30"), at(1_825_565_399), "late"},
		{"01:30, the first time", twoShifts("01:30"), at(1_825_565_400), "early"},
		{"01:00, the second time", twoShifts("01:30"), at(1_825_567_200), "late"},
		{"01:29:59, the second time", twoShifts("01:30"), at(1_825_568_999), "late"},
		{"01:30, the second time", twoShifts("01:30"), at(1_825_569_000), "early"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got := test.rota.Route(alertAt(cases.Page), test.now)
			if want := []string{test.want}; !reflect.DeepEqual(got, want) {
				t.Errorf("Route = %q, want %q", got, want)
			}
		})
	}
}

func TestRouteWithNoRoute(t *testing.T) {
	onlyPages := readRota(t, `{"zone": "Test/Eastern", "shifts": [{"starts": "00:00", "ends": "00:00",
		"onCall": ["desk"]}], "routes": {"page": {"toOnCall": true}}}`)
	if got := onlyPages.Route(alertAt(cases.Warn), at(1_805_115_600)); got != nil {
		t.Errorf("Route of a level with no route = %q, want nothing", got)
	}
	if got := onlyPages.Route(alertAt(cases.Page), at(1_805_115_600)); !reflect.DeepEqual(got, []string{"desk"}) {
		t.Errorf("Route of a page = %q, want the desk", got)
	}
	if got := (cases.Rota{}).Route(alertAt(cases.Missed), at(1_805_115_600)); got != nil {
		t.Errorf("Route on no rota = %q, want nothing", got)
	}
}

func TestARotaCoversTheWeek(t *testing.T) {
	rota := func(shifts string) string {
		return `{"zone": "Test/Eastern", "shifts": [` + shifts + `], "routes": {"page": {"toOnCall": true}}}`
	}
	gap := strict.Errors{{Path: "$.shifts", Problem: cases.UncoveredTime}}
	tests := []struct {
		name string
		raw  string
		want error
	}{
		{"every day, noon to noon", rota(`{"starts": "12:00", "ends": "12:00", "onCall": ["desk"]}`), nil},
		{"Saturday's shift running past the week's end", rota(
			`{"days": ["sun", "mon", "tue", "wed", "thu", "fri"], "starts": "12:00", "ends": "12:00", "onCall": ["a"]},
			{"days": ["sat"], "starts": "12:00", "ends": "12:00", "onCall": ["b"]}`), nil},
		{"Saturday noon to Sunday noon left out", rota(
			`{"days": ["sun", "mon", "tue", "wed", "thu", "fri"], "starts": "12:00", "ends": "12:00", "onCall": ["a"]}`),
			gap},
		{"a minute between two shifts", rota(`{"starts": "09:00", "ends": "17:00", "onCall": ["a"]},
			{"starts": "17:01", "ends": "09:00", "onCall": ["b"]}`), gap},
		{"overlapping shifts", rota(`{"starts": "08:00", "ends": "18:00", "onCall": ["a"]},
			{"starts": "17:00", "ends": "09:00", "onCall": ["b"]}`), nil},
		{"no shifts", `{"zone": "Test/Eastern", "routes": {"page": {"toOnCall": true}}}`, gap},
		{"no shifts, and no route to the on-call", `{"zone": "Test/Eastern", "routes": {"warn": {"to": ["queue"]}}}`,
			nil},
		{"a gap, and no route to the on-call", `{"zone": "Test/Eastern", "shifts": [{"starts": "09:00",
			"ends": "17:00", "onCall": ["a"]}], "routes": {"missed": {"to": ["officer"], "toOnCall": false}}}`, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseRota", []byte(test.raw))
			_, err := cases.ParseRota([]byte(test.raw), zones(t))
			if !reflect.DeepEqual(err, test.want) {
				t.Errorf("ParseRota: %v, want %v", err, test.want)
			}
		})
	}
}

func TestARotaIsReadStrictly(t *testing.T) {
	refused := func(path string, problem strict.Problem) strict.Errors {
		return strict.Errors{{Path: path, Problem: problem}}
	}
	// withShift is a rota whose one shift, given as JSON, covers the week.
	withShift := func(fields string) string {
		return `{"zone": "Test/Eastern", "shifts": [{"starts": "00:00", "ends": "00:00", ` + fields + `}],
			"routes": {"page": {"toOnCall": true}}}`
	}
	withRoutes := func(routes string) string {
		return `{"zone": "Test/Eastern", "routes": ` + routes + `}`
	}
	tests := []struct {
		name string
		raw  string
		want strict.Errors
	}{
		{"no zone", `{"routes": {"warn": {"to": ["queue"]}}}`, refused("$.zone", cases.NoValue)},
		{"the machine's zone", `{"zone": "Local", "routes": {"warn": {"to": ["queue"]}}}`,
			refused("$.zone", cases.BadZone)},
		{"a zone that climbs out of the database", `{"zone": "../Test/Eastern", "routes": {"warn": {"to": ["q"]}}}`,
			refused("$.zone", cases.BadZone)},
		{"a zone the database doesn't have", `{"zone": "Test/Western", "routes": {"warn": {"to": ["q"]}}}`,
			refused("$.zone", cases.BadZone)},
		{"an unknown key", withShift(`"onCall": ["a"], "until": "09:00"`), refused("$.shifts[0].until",
			strict.UnknownKey)},
		{"a shift with no recipients", withShift(`"onCall": []`), refused("$.shifts[0].onCall", cases.NoValue)},
		{"a shift with no recipients' key, the week not judged on it", withShift(`"days": ["mon"]`),
			refused("$.shifts[0].onCall", cases.NoValue)},
		{"a shift with no times", `{"zone": "Test/Eastern", "shifts": [{"onCall": ["a"]}], "routes": {"warn": {"to":
			["queue"]}}}`, strict.Errors{{Path: "$.shifts[0].starts", Problem: cases.NoValue},
			{Path: "$.shifts[0].ends", Problem: cases.NoValue}}},
		{"a recipient with an address", withShift(`"onCall": ["desk@example.org"]`),
			refused("$.shifts[0].onCall[0]", cases.BadRecipient)},
		{"a recipient with a space", withShift(`"onCall": ["night desk"]`),
			refused("$.shifts[0].onCall[0]", cases.BadRecipient)},
		{"a shift's days given as none", withShift(`"onCall": ["a"], "days": []`),
			refused("$.shifts[0].days", cases.NoValue)},
		{"a day that isn't one", withShift(`"onCall": ["a"], "days": ["mon", "Tue"]`),
			refused("$.shifts[0].days[1]", cases.BadDay)},
		{"no shifts given", `{"zone": "Test/Eastern", "shifts": [], "routes": {"warn": {"to": ["queue"]}}}`,
			refused("$.shifts", cases.NoValue)},
		{"no routes", `{"zone": "Test/Eastern"}`, refused("$.routes", cases.NoValue)},
		{"no routes given", withRoutes(`{}`), refused("$.routes", cases.NoValue)},
		{"a route for a level there isn't", withRoutes(`{"due": {"to": ["queue"]}}`),
			refused("$.routes", cases.BadLevel)},
		{"a route to no one", withRoutes(`{"warn": {}}`), refused("$.routes.warn", cases.NoRecipient)},
		{"a route to no one, its on-call turned off", withRoutes(`{"warn": {"toOnCall": false}}`),
			refused("$.routes.warn", cases.NoRecipient)},
		{"a route's recipients given as none", withRoutes(`{"warn": {"to": []}}`),
			refused("$.routes.warn.to", cases.NoValue)},
		{"a route's recipient that isn't one", withRoutes(`{"warn": {"to": ["queue", ""]}}`),
			refused("$.routes.warn.to[1]", cases.BadRecipient)},
		{"a recipient over 128 bytes", withRoutes(`{"warn": {"to": ["` + strings.Repeat("q", 129) + `"]}}`),
			refused("$.routes.warn.to[0]", cases.BadRecipient)},
		{"a level given twice", withRoutes(`{"warn": {"to": ["a"]}, "warn": {"to": ["b"]}}`),
			refused("$.routes.warn", strict.DuplicateKey)},
	}
	for _, field := range []string{"starts", "ends"} {
		for _, text := range []string{"9:00", "09:0", "24:00", "23:60", "09.00", "-1:00", "0900", "09:00 "} {
			other := map[string]string{"starts": "ends", "ends": "starts"}[field]
			tests = append(tests, struct {
				name string
				raw  string
				want strict.Errors
			}{field + " " + text, `{"zone": "Test/Eastern", "shifts": [{"` + field + `": "` + text + `", "` + other +
				`": "09:00", "onCall": ["a"]}], "routes": {"warn": {"to": ["queue"]}}}`,
				refused("$.shifts[0]."+field, cases.BadTimeOfDay)})
		}
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseRota", []byte(test.raw))
			rota, err := cases.ParseRota([]byte(test.raw), zones(t))
			var refusals strict.Errors
			if !errors.As(err, &refusals) || !reflect.DeepEqual(refusals, test.want) {
				t.Errorf("ParseRota: %v, want %v", err, test.want)
			}
			if !reflect.DeepEqual(rota, cases.Rota{}) {
				t.Errorf("ParseRota gave a rota with its refusals, want none")
			}
		})
	}
}

func TestARotaAsksTheZoneDatabaseOnlyForAZoneName(t *testing.T) {
	for _, name := range []string{"Local", "", "/Test/Eastern", "Test//Eastern", "Test/Eastern/", "Test/../Eastern",
		"Test/East ern", strings.Repeat("Z", 65)} {
		t.Run(name, func(t *testing.T) {
			asked := false
			raw := `{"zone": "` + name + `", "routes": {"warn": {"to": ["queue"]}}}`
			testkit.CheckSeeds(t, "FuzzParseRota", []byte(raw))
			_, err := cases.ParseRota([]byte(raw),
				func(string) (*time.Location, error) {
					asked = true
					return time.UTC, nil
				})
			if want := (strict.Errors{{Path: "$.zone", Problem: cases.BadZone}}); !reflect.DeepEqual(err, want) {
				t.Errorf("ParseRota: %v, want %v", err, want)
			}
			if asked {
				t.Errorf("ParseRota asked the zone database for a name that isn't a zone's")
			}
		})
	}
	var given string
	_, err := cases.ParseRota([]byte(`{"zone": "Etc/GMT+5", "routes": {"warn": {"to": ["queue"]}}}`),
		func(name string) (*time.Location, error) {
			given = name
			return time.FixedZone("", -18000), nil
		})
	if err != nil || given != "Etc/GMT+5" {
		t.Errorf("ParseRota asked for %q and gave %v, want Etc/GMT+5 asked for and no refusal", given, err)
	}
}
