package detect_test

import (
	"errors"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/policy/detect"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// The text screen format article's example document, and its default screen, load.
func TestReadLoadsTheFormat(t *testing.T) {
	tests := []struct {
		name     string
		document string
	}{
		{"the article's example", `{
  "v": 1,
  "detectors": [
    {"id": "number", "type": "digits", "class": "contact", "minRun": 8},
    {"id": "links", "type": "links", "class": "contact", "schemes": ["https"], "tlds": ["tlds"],
     "allowedHosts": ["example.org"]},
    {"id": "email", "type": "email", "class": "contact", "spelledForms": ["ats.en"]},
    {"id": "offers", "type": "words", "class": "scam", "lists": ["offers.en"]}
  ],
  "limits": {"maxLength": 20000, "maxFindings": 100},
  "lists": {
    "tlds": ["com", "org"],
    "ats.en": ["at", "(at)"],
    "offers.en": ["lottery", {"text": "easy money", "mode": "phrase"}]
  }
}`},
		{"the default screen", `{"detectors":[{"class":"contact","id":"number","maxGap":1,"minRun":8,"type":"digits"},
{"class":"contact","id":"links","schemes":["http","https"],"tlds":["tlds"],"type":"links"},
{"class":"contact","id":"email","type":"email"}],"limits":{"maxFindings":100,"maxLength":20000},
"lists":{"tlds":["com","net","org"]},"v":1}`},
		{"every detector and every key", `{"v": 1, "detectors": [
  {"id": "number", "type": "digits", "class": "contact", "minRun": 10, "maxGap": 2, "numberWords": ["numbers.en"],
   "multipliers": ["times.en"], "prefixes": ["990", "0"], "leading": [5, 6]},
  {"id": "card", "type": "checkedNumber", "class": "payment-card", "length": 16, "checksum": "luhn", "maxGap": 1},
  {"id": "identity", "type": "checkedNumber", "class": "identity-number", "length": 12, "checksum": "verhoeff"},
  {"id": "links", "type": "links", "class": "contact", "schemes": ["https", "x2"], "tlds": ["tlds"],
   "spelledForms": ["dots.en"], "hosts": ["hosts"], "allowedHosts": ["example.org", "go.example.com"]},
  {"id": "email", "type": "email", "class": "contact"},
  {"id": "words", "type": "words", "class": "listed", "lists": ["words.en"]},
  {"id": "reserved", "type": "reservedNames", "class": "reserved-name", "lists": ["names"]}
], "lists": {
  "numbers.en": [{"text": "nine", "value": 9}, {"text": "zero", "value": 0}],
  "times.en": [{"text": "double", "value": 2}, {"text": "Triple", "value": 3.0}],
  "tlds": ["com", "co.uk"],
  "dots.en": ["dot com", "[dot] org"],
  "hosts": ["go.example.com"],
  "words.en": ["prize", {"text": "easy money", "mode": "phrase", "class": "scam"}, {"text": "win", "mode": "prefix"},
    {"text": "sweet", "mode": "skeleton"}, {"text": "token", "mode": "token"}],
  "names": ["help desk", "support"]
}, "limits": {"maxLength": 1, "maxFindings": 10000}}`},
		{"one detector, no lists and no limits", `{"v": 1, "detectors": [{"id": "a", "type": "email", "class": "b"}]}`},
		{"no detectors", `{"v": 1, "detectors": []}`},
		{"a whole number written with a fraction or an exponent", `{"v": 1.0, "detectors": [
  {"id": "n", "type": "digits", "class": "c", "minRun": 1e1, "maxGap": 0}]}`},
		{"the longest name", `{"v": 1, "detectors": [{"id": "` + strings.Repeat("a", 64) + `", "type": "email",
  "class": "a.b-c"}]}`},
		{"every escape JSON has, and a character past the first plane as a surrogate pair", `{"v": 1,
  "detectors": [], "lists": {"a": ["\"\\\/\b\f\n\r\t \u00e9\ud83d\ude00 x"]}}`},
		{"numbers with a signed exponent, a capital E, and a negative zero", `{"v": 0.1e+1, "detectors": [
  {"id": "n", "type": "digits", "class": "c", "minRun": 80E-1, "maxGap": -0}]}`},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzRead", []byte(test.document))
			screen, err := detect.Read([]byte(test.document))
			if err != nil || screen == nil {
				t.Fatalf("Read = %v, %v, want a screen", screen, err)
			}
		})
	}
}

// Read refuses a document that breaks the format with the problem the kit names and the JSON Pointer of the value
// it's at, the first the kit's own reader finds: the JSON, then the version, the keys and kinds as they're read, the
// limits, the lists in their names' order, and the detectors in theirs.
func TestReadRefusesWithThePath(t *testing.T) {
	// Arrays in the document's object, so the object and the arrays nest one level deeper than the arrays alone.
	deep := strings.Repeat("[", 128) + strings.Repeat("]", 128)
	notDeep := strings.Repeat("[", 127) + strings.Repeat("]", 127)
	tests := []struct {
		name     string
		document string
		path     string
		problem  detect.Problem
	}{
		// The JSON.
		{"not JSON", `{"v": 1,`, "", detect.Malformed},
		{"an empty document", ``, "", detect.Malformed},
		{"a repeated key", `{"v": 1, "v": 1, "detectors": []}`, "", detect.Malformed},
		{"a repeated key deep inside", `{"v": 1, "detectors": [], "lists": {"a": [{"text": "x", "text": "y"}]}}`, "",
			detect.Malformed},
		{"a byte order mark", "\ufeff" + `{"v": 1, "detectors": []}`, "", detect.Malformed},
		{"a lone high surrogate", `{"v": 1, "detectors": [], "lists": {"a": ["\ud800"]}}`, "", detect.Malformed},
		{"a lone low surrogate", `{"v": 1, "detectors": [], "lists": {"a": ["\udc00x"]}}`, "", detect.Malformed},
		{"bytes that aren't UTF-8", "{\"v\": 1, \"detectors\": [], \"lists\": {\"a\": [\"\xff\"]}}", "",
			detect.Malformed},
		{"a control character in a string", "{\"v\": 1, \"detectors\": [], \"lists\": {\"a\": [\"x\ty\"]}}", "",
			detect.Malformed},
		{"a number too large for a double", `{"v": 1e400, "detectors": []}`, "", detect.Malformed},
		{"a number too close to zero for a double", `{"v": 1e-400, "detectors": []}`, "", detect.Malformed},
		{"an integer a double only approximates", `{"v": 9007199254740993, "detectors": []}`, "", detect.Malformed},
		{"an integer a double only approximates, written as a double writes it, is a number",
			`{"v": 1234567890123456800, "detectors": []}`, "/v", detect.NewerVersion},
		{"a zero with an exponent past any double's is a number", `{"v": 1, "detectors": [],
  "x": 0e99999999999999999999}`, "/x", detect.UnexpectedKey},
		{"a leading zero", `{"v": 01, "detectors": []}`, "", detect.Malformed},
		{"an object and arrays nested 129 deep", `{"v": 1, "detectors": [], "x": ` + deep + `}`, "", detect.Malformed},
		{"data after the document", `{"v": 1, "detectors": []} {}`, "", detect.Malformed},
		{"a document that isn't an object", `[]`, "", detect.WrongType},
		{"an object and arrays nested 128 deep are JSON", `{"v": 1, "detectors": [], "x": ` + notDeep + `}`, "/x",
			detect.UnexpectedKey},
		// The version and the document's keys.
		{"no version", `{"detectors": []}`, "/v", detect.MissingKey},
		{"a version that isn't a number", `{"v": "1", "detectors": []}`, "/v", detect.WrongType},
		{"a version with a fraction", `{"v": 1.5, "detectors": []}`, "/v", detect.WrongType},
		{"a newer version", `{"v": 2, "detectors": []}`, "/v", detect.NewerVersion},
		{"version zero", `{"v": 0, "detectors": []}`, "/v", detect.OutOfRange},
		{"a version too large for an integer", `{"v": 1e19, "detectors": []}`, "/v", detect.OutOfRange},
		{"a key the format doesn't have", `{"v": 1, "detectors": [], "rules": []}`, "/rules", detect.UnexpectedKey},
		{"the least of two keys the format doesn't have", `{"v": 1, "zz": 1, "detectors": [], "aa": 1}`, "/aa",
			detect.UnexpectedKey},
		{"a key in another case", `{"v": 1, "Detectors": []}`, "/Detectors", detect.UnexpectedKey},
		{"a newer version before a key the format doesn't have", `{"v": 3, "rules": []}`, "/v",
			detect.NewerVersion},
		{"no detectors", `{"v": 1}`, "/detectors", detect.MissingKey},
		{"detectors that aren't an array", `{"v": 1, "detectors": {}}`, "/detectors", detect.WrongType},
		// A detector's keys.
		{"a detector that isn't an object", `{"v": 1, "detectors": ["digits"]}`, "/detectors/0", detect.WrongType},
		{"a detector with no ID", `{"v": 1, "detectors": [{"type": "email", "class": "c"}]}`, "/detectors/0/id",
			detect.MissingKey},
		{"a detector with no class", `{"v": 1, "detectors": [{"id": "e", "type": "email"}]}`,
			"/detectors/0/class", detect.MissingKey},
		{"a detector with no type", `{"v": 1, "detectors": [{"id": "e", "class": "c"}]}`, "/detectors/0/type",
			detect.MissingKey},
		{"an ID that isn't a string", `{"v": 1, "detectors": [{"id": 1, "type": "email", "class": "c"}]}`,
			"/detectors/0/id", detect.WrongType},
		{"an unknown type", `{"v": 1, "detectors": [{"id": "e", "type": "regex", "class": "c"}]}`,
			"/detectors/0/type", detect.UnknownDetectorType},
		{"a key another type has", `{"v": 1, "detectors": [{"id": "e", "type": "email", "class": "c", "minRun": 8}]}`,
			"/detectors/0/minRun", detect.UnexpectedKey},
		{"a number that isn't a number", `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c",
  "minRun": "8"}]}`, "/detectors/0/minRun", detect.WrongType},
		{"list names that aren't an array", `{"v": 1, "detectors": [{"id": "w", "type": "words", "class": "c",
  "lists": "a"}]}`, "/detectors/0/lists", detect.WrongType},
		{"a list name that isn't a string", `{"v": 1, "detectors": [{"id": "w", "type": "words", "class": "c",
  "lists": [1]}]}`, "/detectors/0/lists/0", detect.WrongType},
		{"a leading digit that isn't a number", `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c",
  "leading": ["6"]}]}`, "/detectors/0/leading/0", detect.WrongType},
		{"words with no lists", `{"v": 1, "detectors": [{"id": "w", "type": "words", "class": "c"}]}`,
			"/detectors/0/lists", detect.MissingKey},
		{"reserved names with no lists", `{"v": 1, "detectors": [{"id": "r", "type": "reservedNames", "class": "c"}]}`,
			"/detectors/0/lists", detect.MissingKey},
		{"a checked number with no length", `{"v": 1, "detectors": [{"id": "k", "type": "checkedNumber", "class": "c",
  "checksum": "luhn"}]}`, "/detectors/0/length", detect.MissingKey},
		{"a checked number with no checksum", `{"v": 1, "detectors": [{"id": "k", "type": "checkedNumber",
  "class": "c", "length": 16}]}`, "/detectors/0/checksum", detect.MissingKey},
		{"an unknown checksum", `{"v": 1, "detectors": [{"id": "k", "type": "checkedNumber", "class": "c",
  "length": 16, "checksum": "md5"}]}`, "/detectors/0/checksum", detect.InvalidValue},
		// The lists' kinds, as they're read.
		{"lists that aren't an object", `{"v": 1, "detectors": [], "lists": []}`, "/lists", detect.WrongType},
		{"a list that isn't an array", `{"v": 1, "detectors": [], "lists": {"a": "x"}}`, "/lists/a",
			detect.WrongType},
		{"an entry that's a number", `{"v": 1, "detectors": [], "lists": {"a": [5]}}`, "/lists/a/0",
			detect.WrongType},
		{"an entry with a key the format doesn't have", `{"v": 1, "detectors": [], "lists": {"a": [{"text": "x",
  "regex": "y"}]}}`, "/lists/a/0/regex", detect.UnexpectedKey},
		{"an entry with no text", `{"v": 1, "detectors": [], "lists": {"n": [{"value": 1}]}}`, "/lists/n/0/text",
			detect.MissingKey},
		{"an entry whose value has a fraction", `{"v": 1, "detectors": [], "lists": {"n": [{"text": "one",
  "value": 1.5}]}}`, "/lists/n/0/value", detect.WrongType},
		{"an unknown mode", `{"v": 1, "detectors": [], "lists": {"w": [{"text": "x", "mode": "regex"}]}}`,
			"/lists/w/0/mode", detect.InvalidValue},
		{"lists read in their names' order", `{"v": 1, "detectors": [], "lists": {"b": [1], "a": [2]}}`,
			"/lists/a/0", detect.WrongType},
		{"lists read before the limits", `{"v": 1, "detectors": [], "lists": {"a": [1]}, "limits": []}`,
			"/lists/a/0", detect.WrongType},
		// The limits.
		{"limits that aren't an object", `{"v": 1, "detectors": [], "limits": []}`, "/limits", detect.WrongType},
		{"a limit the format doesn't have", `{"v": 1, "detectors": [], "limits": {"maxWords": 1}}`,
			"/limits/maxWords", detect.UnexpectedKey},
		{"a length of nothing", `{"v": 1, "detectors": [], "limits": {"maxLength": 0}}`, "/limits/maxLength",
			detect.OutOfRange},
		{"a length past a million", `{"v": 1, "detectors": [], "limits": {"maxLength": 1000001}}`,
			"/limits/maxLength", detect.OutOfRange},
		{"too many findings", `{"v": 1, "detectors": [], "limits": {"maxFindings": 10001}}`,
			"/limits/maxFindings", detect.OutOfRange},
		{"limits checked before the lists' values", `{"v": 1, "detectors": [], "lists": {"Bad": ["x"]},
  "limits": {"maxFindings": 0}}`, "/limits/maxFindings", detect.OutOfRange},
		// The lists' values.
		{"a list's name in capitals", `{"v": 1, "detectors": [], "lists": {"Words": ["x"]}}`, "/lists/Words",
			detect.InvalidName},
		{"a list's name with a slash, written as a pointer", `{"v": 1, "detectors": [], "lists": {"a/b~c": ["x"]}}`,
			"/lists/a~1b~0c", detect.InvalidName},
		{"a list's name of two joiners in a row", `{"v": 1, "detectors": [], "lists": {"a..b": ["x"]}}`,
			"/lists/a..b", detect.InvalidName},
		{"a list's name ending with a joiner", `{"v": 1, "detectors": [], "lists": {"a-": ["x"]}}`, "/lists/a-",
			detect.InvalidName},
		{"a list's name past 64 bytes", `{"v": 1, "detectors": [], "lists": {"` + strings.Repeat("a", 65) +
			`": ["x"]}}`, "/lists/" + strings.Repeat("a", 65), detect.InvalidName},
		{"an entry with no words", `{"v": 1, "detectors": [], "lists": {"a": ["x", "-- !"]}}`, "/lists/a/1",
			detect.InvalidValue},
		{"an entry with no words, written as an object", `{"v": 1, "detectors": [], "lists": {"a": [{"text": "..",
  "mode": "token"}]}}`, "/lists/a/0/text", detect.InvalidValue},
		{"an entry of text alone, written as an object", `{"v": 1, "detectors": [], "lists": {"a": [{"text": ""}]}}`,
			"/lists/a/0", detect.InvalidValue},
		{"an entry's class that isn't a name", `{"v": 1, "detectors": [], "lists": {"a": [{"text": "x",
  "class": "Scam"}]}}`, "/lists/a/0/class", detect.InvalidName},
		{"the lists checked before the detectors", `{"v": 1, "detectors": [{"id": "Bad", "type": "email",
  "class": "c"}], "lists": {"a": [" "]}}`, "/lists/a/0", detect.InvalidValue},
		// The detectors' values.
		{"an ID in capitals", `{"v": 1, "detectors": [{"id": "Number", "type": "email", "class": "c"}]}`,
			"/detectors/0/id", detect.InvalidName},
		{"an ID past 64 bytes", `{"v": 1, "detectors": [{"id": "` + strings.Repeat("a", 65) + `",
  "type": "email", "class": "c"}]}`, "/detectors/0/id", detect.InvalidName},
		{"a repeated ID", `{"v": 1, "detectors": [{"id": "e", "type": "email", "class": "c"},
  {"id": "e", "type": "email", "class": "c"}]}`, "/detectors/1/id", detect.RepeatedID},
		{"a class that isn't a name", `{"v": 1, "detectors": [{"id": "e", "type": "email", "class": "contact details"}]}`,
			"/detectors/0/class", detect.InvalidName},
		{"a run of nothing", `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c", "minRun": 0}]}`,
			"/detectors/0/minRun", detect.OutOfRange},
		{"a run past 64", `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c", "minRun": 65}]}`,
			"/detectors/0/minRun", detect.OutOfRange},
		{"a gap past 16", `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c", "maxGap": 17}]}`,
			"/detectors/0/maxGap", detect.OutOfRange},
		{"a negative gap", `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c", "maxGap": -1}]}`,
			"/detectors/0/maxGap", detect.OutOfRange},
		{"an unknown list", `{"v": 1, "detectors": [{"id": "w", "type": "words", "class": "c", "lists": ["w"]}]}`,
			"/detectors/0/lists/0", detect.UnknownList},
		{"every list named before its entries are checked", `{"v": 1, "detectors": [{"id": "n", "type": "digits",
  "class": "c", "numberWords": ["n", "missing"]}], "lists": {"n": ["one"]}}`, "/detectors/0/numberWords/1",
			detect.UnknownList},
		{"a number word without its value", `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c",
  "numberWords": ["n"]}], "lists": {"n": ["one"]}}`, "/lists/n/0/value", detect.MissingKey},
		{"a number word past nine", `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c",
  "numberWords": ["n"]}], "lists": {"n": [{"text": "ten", "value": 10}]}}`, "/lists/n/0/value",
			detect.OutOfRange},
		{"a multiplier of one", `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c",
  "multipliers": ["m"]}], "lists": {"m": [{"text": "single", "value": 1}]}}`, "/lists/m/0/value",
			detect.OutOfRange},
		{"a number word of two words", `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c",
  "numberWords": ["n"]}], "lists": {"n": [{"text": "twenty one", "value": 1}]}}`, "/lists/n/0/text",
			detect.InvalidValue},
		{"a number word with a mode", `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c",
  "numberWords": ["n"]}], "lists": {"n": [{"text": "one", "value": 1, "mode": "token"}]}}`, "/lists/n/0/mode",
			detect.UnexpectedKey},
		{"a host with a value", `{"v": 1, "detectors": [{"id": "l", "type": "links", "class": "c", "tlds": ["t"]}],
  "lists": {"t": [{"text": "com", "value": 1}]}}`, "/lists/t/0/value", detect.UnexpectedKey},
		{"a host with a class", `{"v": 1, "detectors": [{"id": "l", "type": "links", "class": "c", "tlds": ["t"]}],
  "lists": {"t": [{"text": "com", "class": "c"}]}}`, "/lists/t/0/class", detect.UnexpectedKey},
		{"a word with a value", `{"v": 1, "detectors": [{"id": "w", "type": "words", "class": "c", "lists": ["w"]}],
  "lists": {"w": [{"text": "x", "value": 1}]}}`, "/lists/w/0/value", detect.UnexpectedKey},
		{"a prefix that isn't digits", `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c",
  "prefixes": ["+99"]}]}`, "/detectors/0/prefixes/0", detect.InvalidValue},
		{"a prefix past 8 digits", `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c",
  "prefixes": ["123456789"]}]}`, "/detectors/0/prefixes/0", detect.InvalidValue},
		{"a leading digit past nine", `{"v": 1, "detectors": [{"id": "n", "type": "digits", "class": "c",
  "leading": [5, 10]}]}`, "/detectors/0/leading/1", detect.OutOfRange},
		{"a checked number of one digit", `{"v": 1, "detectors": [{"id": "k", "type": "checkedNumber", "class": "c",
  "length": 1, "checksum": "luhn"}]}`, "/detectors/0/length", detect.OutOfRange},
		{"a scheme that starts with a digit", `{"v": 1, "detectors": [{"id": "l", "type": "links", "class": "c",
  "schemes": ["https", "2go"]}]}`, "/detectors/0/schemes/1", detect.InvalidValue},
		{"a scheme past 32 characters", `{"v": 1, "detectors": [{"id": "l", "type": "links", "class": "c",
  "schemes": ["` + strings.Repeat("s", 33) + `"]}]}`, "/detectors/0/schemes/0", detect.InvalidValue},
		{"a TLD that isn't a host", `{"v": 1, "detectors": [{"id": "l", "type": "links", "class": "c", "tlds": ["t"]}],
  "lists": {"t": ["com", "co..uk"]}}`, "/lists/t/1", detect.InvalidValue},
		{"an allowed host that isn't a host", `{"v": 1, "detectors": [{"id": "l", "type": "links", "class": "c",
  "allowedHosts": ["example.org/page"]}]}`, "/detectors/0/allowedHosts/0", detect.InvalidValue},
		{"a token of two words", `{"v": 1, "detectors": [{"id": "w", "type": "words", "class": "c", "lists": ["w"]}],
  "lists": {"w": ["easy money"]}}`, "/lists/w/0", detect.InvalidValue},
		{"a spelled-out at sign with a class", `{"v": 1, "detectors": [{"id": "e", "type": "email", "class": "c",
  "spelledForms": ["a"]}], "lists": {"a": [{"text": "at", "class": "c"}]}}`, "/lists/a/0/class",
			detect.UnexpectedKey},
		{"a reserved name with a mode", `{"v": 1, "detectors": [{"id": "r", "type": "reservedNames", "class": "c",
  "lists": ["r"]}], "lists": {"r": [{"text": "support", "mode": "phrase"}]}}`, "/lists/r/0/mode",
			detect.UnexpectedKey},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzRead", []byte(test.document))
			screen, err := detect.Read([]byte(test.document))
			var refused *detect.DocumentError
			if !errors.As(err, &refused) {
				t.Fatalf("Read = %v, %v, want a DocumentError", screen, err)
			}
			if screen != nil || refused.Path != test.path || refused.Problem != test.problem {
				t.Errorf("Read = %v, %q %q, want nil, %q %q", screen, refused.Path, refused.Problem, test.path,
					test.problem)
			}
		})
	}
}

// A refusal's words name its problem and where it is, so an operator finds it in the document.
func TestDocumentErrorWords(t *testing.T) {
	tests := []struct {
		err  detect.DocumentError
		want string
	}{
		{detect.DocumentError{Path: "/detectors/0/minRun", Problem: detect.OutOfRange},
			"text screen document: outOfRange at /detectors/0/minRun"},
		{detect.DocumentError{Path: "", Problem: detect.Malformed}, "text screen document: malformed"},
	}
	for _, test := range tests {
		if got := test.err.Error(); got != test.want {
			t.Errorf("Error() = %q, want %q", got, test.want)
		}
	}
}
