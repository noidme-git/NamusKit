package detect

import (
	"strings"
	"testing"
)

// everything is a screen with a detector of every type, its lists made up so that each detector has something to
// find in the shapes below: number words and multipliers, a prefix and a phrase of one-letter words, spelled-out
// at signs and endings.
const everything = `{"v": 1, "detectors": [
  {"id": "number", "type": "digits", "class": "contact", "maxGap": 16, "numberWords": ["numbers"],
   "multipliers": ["multipliers"]},
  {"id": "mobile", "type": "digits", "class": "phone", "minRun": 10, "prefixes": ["0", "990"], "leading": [5]},
  {"id": "card", "type": "checkedNumber", "class": "payment-card", "length": 16, "checksum": "luhn", "maxGap": 16},
  {"id": "identity", "type": "checkedNumber", "class": "identity-number", "length": 12, "checksum": "verhoeff"},
  {"id": "links", "type": "links", "class": "contact", "schemes": ["http", "https"], "tlds": ["tlds"],
   "spelledForms": ["dots"], "hosts": ["hosts"], "allowedHosts": ["example.org"]},
  {"id": "email", "type": "email", "class": "contact", "spelledForms": ["ats"]},
  {"id": "words", "type": "words", "class": "listed", "lists": ["words"]},
  {"id": "reserved", "type": "reservedNames", "class": "reserved-name", "lists": ["reserved"]}
], "limits": {"maxLength": 1000000, "maxFindings": 10000}, "lists": {
  "numbers": [{"text": "one", "value": 1}, {"text": "nine", "value": 9}],
  "multipliers": [{"text": "double", "value": 2}, {"text": "triple", "value": 3}],
  "tlds": ["com", "co.uk"], "dots": ["dot com", "(dot) org"], "hosts": ["go.example.com"],
  "ats": ["at", "at the rate"],
  "words": ["zorblat", {"text": "a a a a", "mode": "phrase"}, {"text": "easy money", "mode": "phrase"},
    {"text": "a", "mode": "prefix"}, {"text": "aaaa", "mode": "prefix"},
    {"text": "sweet", "class": "sweet", "mode": "skeleton"}],
  "reserved": ["support", "a a"]
}}`

// stepShape is a text made of a part written again and again, between what comes before it and after it once: one
// that a detector which backtracked, or read a stretch again from each place in it, would read again and again.
type stepShape struct {
	name, before, part, after string
}

// text gives the shape with its part written times times.
func (s stepShape) text(times int) string {
	return s.before + strings.Repeat(s.part, times) + s.after
}

// ofLength gives the shape with its part written as many times as fit in length bytes.
func (s stepShape) ofLength(length int) string {
	return s.text((length - len(s.before) - len(s.after)) / len(s.part))
}

// stepShapes gives texts that draw on each detector's reading, and the ways a text can make one read far.
func stepShapes() []stepShape {
	return []stepShape{
		{name: "digits split by separators and emoji", part: "1 \U0001f6422-3.(4)\u200d5\U0001f469\u200d\U0001f467"},
		{name: "number words and multipliers", part: "double nine triple one "},
		{name: "a multiplier before one emoji of many", before: "double ", part: "\U0001f469\u200d"},
		{name: "at signs", part: "a.b@ @c.d "},
		{name: "spaces around at signs", part: "a  @  "},
		{name: "spelled-out at signs", part: "x at at the rate "},
		{name: "spelled-out at signs inside a name", part: "at-at."},
		{name: "schemes", part: "https://a.b.c"},
		{name: "one long host", part: "a."},
		{name: "one long word", part: "a"},
		{name: "one long name before an at sign", part: "a.", after: "@example.com"},
		{name: "one long domain after an at sign", before: "x@", part: "a."},
		{name: "one long name before a spelled-out at sign", part: "a.", after: " at example.com"},
		{name: "one word again and again", part: "a "},
		{name: "spelled-out endings", part: "x dot com (dot) "},
		{name: "a word with its letters repeated", part: "sweeet "},
		{name: "mixed scripts", part: "९८7०5 हिन्दी "},
		{name: "zero-width joiners", part: "l\u200do\u200dt\u200d1\u200d2 "},
	}
}

// screening is a way a screen reads a text: Find reads it as one field, and FindJoined as a title and a description
// that are both the text, each keeping every finding, or none, so no cap stops it. Each gives the steps it took and
// the folded characters it read.
type screening struct {
	name   string
	screen func(s *Screen, text string) (steps, characters int)
}

func screenings() []screening {
	var all []screening
	for _, keep := range []struct {
		name string
		keep Keep
	}{{"", nil}, {", keeping none", func(string, string) bool { return false }}} {
		all = append(all, screening{"Find" + keep.name, func(s *Screen, text string) (int, int) {
			_, steps := s.find(keep.keep, []Field{{Name: "description", Text: text}})
			return steps, readText(text, s.maxLength).count()
		}}, screening{"FindJoined" + keep.name, func(s *Screen, text string) (int, int) {
			_, steps := s.findJoined(keep.keep, []Field{{Name: "title", Text: text}, {Name: "description", Text: text}})
			return steps, 2*readText(text, s.maxLength).count() + 1
		}})
	}
	return all
}

// Screening takes steps that grow linearly with the text, whatever its shape: eight more blocks of a shape's parts add
// at most eight times the steps its second block added, which holds exactly for a count that grows linearly. A block
// is 120 parts, a multiple of 30, so the fold's stream-safe split of a long run of marks falls alike in each. The
// fold's own work inside a character is counted by its own tests.
func TestStepsGrowLinearly(t *testing.T) {
	screen, err := Read([]byte(everything))
	if err != nil {
		t.Fatal(err)
	}
	const block = 120
	for _, call := range screenings() {
		for _, shape := range stepShapes() {
			t.Run(call.name+"/"+shape.name, func(t *testing.T) {
				one, _ := call.screen(screen, shape.text(block))
				two, _ := call.screen(screen, shape.text(2*block))
				ten, _ := call.screen(screen, shape.text(10*block))
				second, lastEight := two-one, ten-two
				if second <= 0 {
					t.Fatalf("the second block added %d steps; want a step at least for each character", second)
				}
				if lastEight > 8*second {
					t.Errorf("the second block added %d steps, and the eight blocks after it %d, %.2f times as many; "+
						"want at most 8", second, lastEight, float64(lastEight)/float64(second))
				}
			})
		}
	}
}

// One long text of 10 KB, of each shape, takes at least a step for each folded character it reads, and at most 4 for
// each detector: the bound the text screen format's Bounded work part gives. Reading a stretch again from each
// character, as backtracking does, would take thousands a character.
func TestStepsOfOneLongText(t *testing.T) {
	screen, err := Read([]byte(everything))
	if err != nil {
		t.Fatal(err)
	}
	const length = 10_240
	for _, call := range screenings() {
		for _, shape := range stepShapes() {
			t.Run(call.name+"/"+shape.name, func(t *testing.T) {
				steps, characters := call.screen(screen, shape.ofLength(length))
				if most := 4 * len(screen.detectors) * characters; steps < characters || steps > most {
					t.Errorf("%d steps for %d folded characters; want from %d to %d", steps, characters, characters,
						most)
				}
			})
		}
	}
}

// A screen's maxLength bounds its steps, however long the text: only a field's first maxLength characters are read.
func TestMaxLengthBoundsTheSteps(t *testing.T) {
	screen, err := Read([]byte(strings.Replace(everything, `"maxLength": 1000000`, `"maxLength": 1000`, 1)))
	if err != nil {
		t.Fatal(err)
	}
	for _, call := range screenings() {
		t.Run(call.name, func(t *testing.T) {
			long, _ := call.screen(screen, strings.Repeat("1 a.b@c.d ", 100_000))
			short, _ := call.screen(screen, strings.Repeat("1 a.b@c.d ", 100))
			if long != short {
				t.Errorf("a text of 100,000 parts took %d steps, and its first 1,000 characters alone %d; want the "+
					"same", long, short)
			}
		})
	}
}
