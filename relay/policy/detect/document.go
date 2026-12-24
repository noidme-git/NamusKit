package detect

import (
	"math"
	"slices"
	"strconv"
	"strings"
)

// formatVersion is the version of the text screen format this package reads.
const formatVersion = 1

// The detector types of the format.
const (
	typeDigits        = "digits"
	typeCheckedNumber = "checkedNumber"
	typeLinks         = "links"
	typeEmail         = "email"
	typeWords         = "words"
	typeReservedNames = "reservedNames"
)

// detectorKeys gives each detector type's keys besides id, type and class.
func detectorKeys(detectorType string) ([]string, bool) {
	switch detectorType {
	case typeDigits:
		return []string{"minRun", "maxGap", "numberWords", "multipliers", "prefixes", "leading"}, true
	case typeCheckedNumber:
		return []string{"length", "checksum", "maxGap"}, true
	case typeLinks:
		return []string{"schemes", "tlds", "spelledForms", "hosts", "allowedHosts"}, true
	case typeEmail:
		return []string{"spelledForms"}, true
	case typeWords, typeReservedNames:
		return []string{"lists"}, true
	}
	return nil, false
}

// document is a text screen's document as it's read: each value of the kind its key needs, every key one the format
// has. What the values may be is checked once it's read (see check).
type document struct {
	detectors              []detectorSettings
	lists                  []list
	maxLength, maxFindings int
}

// detectorSettings are one detector's keys, as its document gives them, and its path in the document.
type detectorSettings struct {
	path                                                    string
	id, class, detectorType                                 string
	minRun, maxGap, length                                  int
	numberWords, multipliers, prefixes                      []string
	leading                                                 []int
	checksum                                                string
	schemes, tlds, spelledForms, hosts, allowedHosts, lists []string
}

// list is a named list and its entries, in the document's order.
type list struct {
	name    string
	entries []entry
}

// entry is one entry of a list, and its path in the document.
type entry struct {
	path               string
	text               string
	value              int
	class, mode        string
	hasValue, hasClass bool
	hasMode            bool
}

// readDocument reads a document's JSON as the kit's reader does, refusing the first value of the wrong kind or key
// the format doesn't have, in the kit's order: the version, the document's keys, the detectors, the lists in their
// names' order, then the limits.
func readDocument(data []byte) (document, *DocumentError) {
	root, ok := parseJSON(data)
	if !ok {
		return document{}, refuse("", Malformed)
	}
	object, refusal := objectAt(root, "")
	if refusal != nil {
		return document{}, refusal
	}
	version, refusal := required(object, "", "v")
	if refusal != nil {
		return document{}, refusal
	}
	v, refusal := integerAt(version, "/v")
	switch {
	case refusal != nil:
		return document{}, refusal
	case v > formatVersion:
		return document{}, refuse("/v", NewerVersion)
	case v < 1:
		return document{}, refuse("/v", OutOfRange)
	}
	if refusal := expectOnly(object, "", "v", "detectors", "lists", "limits"); refusal != nil {
		return document{}, refusal
	}

	var doc document
	detectors, refusal := required(object, "", "detectors")
	if refusal != nil {
		return document{}, refusal
	}
	values, refusal := arrayAt(detectors, "/detectors")
	if refusal != nil {
		return document{}, refusal
	}
	for index, value := range values {
		settings, refusal := readDetector(value, appendIndex("/detectors", index))
		if refusal != nil {
			return document{}, refusal
		}
		doc.detectors = append(doc.detectors, settings)
	}

	if value, ok := object["lists"]; ok {
		lists, refusal := objectAt(value, "/lists")
		if refusal != nil {
			return document{}, refusal
		}
		for _, name := range sortedKeys(lists) {
			path := appendKey("/lists", name)
			values, refusal := arrayAt(lists[name], path)
			if refusal != nil {
				return document{}, refusal
			}
			l := list{name: name}
			for index, value := range values {
				e, refusal := readEntry(value, appendIndex(path, index))
				if refusal != nil {
					return document{}, refusal
				}
				l.entries = append(l.entries, e)
			}
			doc.lists = append(doc.lists, l)
		}
	}

	doc.maxLength, doc.maxFindings = defaultMaxLength, defaultMaxFindings
	if value, ok := object["limits"]; ok {
		limits, refusal := objectAt(value, "/limits")
		if refusal != nil {
			return document{}, refusal
		}
		if refusal := expectOnly(limits, "/limits", "maxLength", "maxFindings"); refusal != nil {
			return document{}, refusal
		}
		f := fields{object: limits, path: "/limits"}
		if doc.maxLength, refusal = f.number("maxLength", defaultMaxLength, true); refusal != nil {
			return document{}, refusal
		}
		if doc.maxFindings, refusal = f.number("maxFindings", defaultMaxFindings, true); refusal != nil {
			return document{}, refusal
		}
	}
	return doc, nil
}

// readDetector reads one detector's keys.
func readDetector(value jsonValue, path string) (detectorSettings, *DocumentError) {
	object, refusal := objectAt(value, path)
	if refusal != nil {
		return detectorSettings{}, refusal
	}
	f := fields{object: object, path: path}
	d := detectorSettings{path: path}
	if d.id, refusal = f.string("id"); refusal != nil {
		return detectorSettings{}, refusal
	}
	if d.class, refusal = f.string("class"); refusal != nil {
		return detectorSettings{}, refusal
	}
	if d.detectorType, refusal = f.string("type"); refusal != nil {
		return detectorSettings{}, refusal
	}
	keys, known := detectorKeys(d.detectorType)
	if !known {
		return detectorSettings{}, refuse(path+"/type", UnknownDetectorType)
	}
	if refusal := expectOnly(object, path, append([]string{"id", "type", "class"}, keys...)...); refusal != nil {
		return detectorSettings{}, refusal
	}
	// Each key is read in the order the kit's reader reads it, so the first refusal is the kit's.
	var steps []func() *DocumentError
	numberStep := func(into *int, key string, fallback int, hasFallback bool) func() *DocumentError {
		return func() (refusal *DocumentError) { *into, refusal = f.number(key, fallback, hasFallback); return }
	}
	namesStep := func(into *[]string, key string, isRequired bool) func() *DocumentError {
		return func() (refusal *DocumentError) { *into, refusal = f.names(key, isRequired); return }
	}
	switch d.detectorType {
	case typeDigits:
		steps = []func() *DocumentError{
			numberStep(&d.minRun, "minRun", 8, true), numberStep(&d.maxGap, "maxGap", 1, true),
			namesStep(&d.numberWords, "numberWords", false), namesStep(&d.multipliers, "multipliers", false),
			namesStep(&d.prefixes, "prefixes", false),
			func() (refusal *DocumentError) { d.leading, refusal = f.numbers("leading"); return },
		}
	case typeCheckedNumber:
		steps = []func() *DocumentError{
			numberStep(&d.length, "length", 0, false),
			func() *DocumentError {
				checksum, refusal := f.string("checksum")
				if refusal != nil {
					return refusal
				}
				if checksum != checksumLuhn && checksum != checksumVerhoeff {
					return refuse(path+"/checksum", InvalidValue)
				}
				d.checksum = checksum
				return nil
			},
			numberStep(&d.maxGap, "maxGap", 1, true),
		}
	case typeLinks:
		steps = []func() *DocumentError{
			namesStep(&d.schemes, "schemes", false), namesStep(&d.tlds, "tlds", false),
			namesStep(&d.spelledForms, "spelledForms", false), namesStep(&d.hosts, "hosts", false),
			namesStep(&d.allowedHosts, "allowedHosts", false),
		}
	case typeEmail:
		steps = []func() *DocumentError{namesStep(&d.spelledForms, "spelledForms", false)}
	case typeWords, typeReservedNames:
		steps = []func() *DocumentError{namesStep(&d.lists, "lists", true)}
	}
	for _, step := range steps {
		if refusal := step(); refusal != nil {
			return detectorSettings{}, refusal
		}
	}
	return d, nil
}

// readEntry reads one entry of a list: a string, its text, or an object.
func readEntry(value jsonValue, path string) (entry, *DocumentError) {
	if value.kind == jsonString {
		return entry{path: path, text: value.text}, nil
	}
	object, refusal := objectAt(value, path)
	if refusal != nil {
		return entry{}, refusal
	}
	if refusal := expectOnly(object, path, "text", "value", "class", "mode"); refusal != nil {
		return entry{}, refusal
	}
	text, refusal := required(object, path, "text")
	if refusal != nil {
		return entry{}, refusal
	}
	e := entry{path: path}
	if e.text, refusal = stringAt(text, path+"/text"); refusal != nil {
		return entry{}, refusal
	}
	if value, ok := object["value"]; ok {
		if e.value, refusal = integerAt(value, path+"/value"); refusal != nil {
			return entry{}, refusal
		}
		e.hasValue = true
	}
	if value, ok := object["class"]; ok {
		if e.class, refusal = stringAt(value, path+"/class"); refusal != nil {
			return entry{}, refusal
		}
		e.hasClass = true
	}
	if value, ok := object["mode"]; ok {
		if e.mode, refusal = stringAt(value, path+"/mode"); refusal != nil {
			return entry{}, refusal
		}
		if !slices.Contains(wordModes(), e.mode) {
			return entry{}, refuse(path+"/mode", InvalidValue)
		}
		e.hasMode = true
	}
	return e, nil
}

// fields reads an object's keys, such as a detector's, at their paths.
type fields struct {
	object map[string]jsonValue
	path   string
}

func (f fields) string(key string) (string, *DocumentError) {
	value, refusal := required(f.object, f.path, key)
	if refusal != nil {
		return "", refusal
	}
	return stringAt(value, appendKey(f.path, key))
}

// number reads the whole number at key, or gives fallback when it's absent and there is one.
func (f fields) number(key string, fallback int, hasFallback bool) (int, *DocumentError) {
	value, ok := f.object[key]
	if !ok {
		if !hasFallback {
			return 0, refuse(appendKey(f.path, key), MissingKey)
		}
		return fallback, nil
	}
	return integerAt(value, appendKey(f.path, key))
}

// numbers reads the whole numbers at key, none when it's absent.
func (f fields) numbers(key string) ([]int, *DocumentError) {
	value, ok := f.object[key]
	if !ok {
		return nil, nil
	}
	path := appendKey(f.path, key)
	values, refusal := arrayAt(value, path)
	if refusal != nil {
		return nil, refusal
	}
	var numbers []int
	for index, value := range values {
		number, refusal := integerAt(value, appendIndex(path, index))
		if refusal != nil {
			return nil, refusal
		}
		numbers = append(numbers, number)
	}
	return numbers, nil
}

// names reads the strings at key, none when it's absent and it isn't required.
func (f fields) names(key string, isRequired bool) ([]string, *DocumentError) {
	value, ok := f.object[key]
	if !ok {
		if isRequired {
			return nil, refuse(appendKey(f.path, key), MissingKey)
		}
		return nil, nil
	}
	path := appendKey(f.path, key)
	values, refusal := arrayAt(value, path)
	if refusal != nil {
		return nil, refusal
	}
	var names []string
	for index, value := range values {
		name, refusal := stringAt(value, appendIndex(path, index))
		if refusal != nil {
			return nil, refusal
		}
		names = append(names, name)
	}
	return names, nil
}

// refuse gives the refusal of a document for problem at path.
func refuse(path string, problem Problem) *DocumentError {
	return &DocumentError{Path: path, Problem: problem}
}

func required(object map[string]jsonValue, path, key string) (jsonValue, *DocumentError) {
	value, ok := object[key]
	if !ok {
		return jsonValue{}, refuse(appendKey(path, key), MissingKey)
	}
	return value, nil
}

// expectOnly refuses the least key of object that isn't one of keys.
func expectOnly(object map[string]jsonValue, path string, keys ...string) *DocumentError {
	unexpected, found := "", false
	for key := range object {
		if !slices.Contains(keys, key) && (!found || key < unexpected) {
			unexpected, found = key, true
		}
	}
	if found {
		return refuse(appendKey(path, unexpected), UnexpectedKey)
	}
	return nil
}

func objectAt(value jsonValue, path string) (map[string]jsonValue, *DocumentError) {
	if value.kind != jsonObject {
		return nil, refuse(path, WrongType)
	}
	return value.object, nil
}

func arrayAt(value jsonValue, path string) ([]jsonValue, *DocumentError) {
	if value.kind != jsonArray {
		return nil, refuse(path, WrongType)
	}
	return value.array, nil
}

func stringAt(value jsonValue, path string) (string, *DocumentError) {
	if value.kind != jsonString {
		return "", refuse(path, WrongType)
	}
	return value.text, nil
}

// integerAt reads a whole number: a fraction is the wrong type, and a whole number past a 64-bit integer out of range.
func integerAt(value jsonValue, path string) (int, *DocumentError) {
	if value.kind != jsonNumber || value.number != math.Trunc(value.number) {
		return 0, refuse(path, WrongType)
	}
	if value.number < math.MinInt64 || value.number >= math.MaxInt64 {
		return 0, refuse(path, OutOfRange)
	}
	return int(value.number), nil
}

func sortedKeys(object map[string]jsonValue) []string {
	keys := make([]string, 0, len(object))
	for key := range object {
		keys = append(keys, key)
	}
	slices.Sort(keys)
	return keys
}

// appendKey adds an object's key to a JSON Pointer, as its reference token: "~" written "~0" and "/" written "~1".
func appendKey(path, key string) string {
	return path + "/" + strings.ReplaceAll(strings.ReplaceAll(key, "~", "~0"), "/", "~1")
}

// appendIndex adds an array's index to a JSON Pointer.
func appendIndex(path string, index int) string {
	return path + "/" + strconv.Itoa(index)
}
