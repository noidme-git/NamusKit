package strict

import (
	"bytes"
	"encoding"
	"encoding/base64"
	"encoding/json"
	"errors"
	"reflect"
	"strconv"
	"strings"
	"unicode/utf8"
)

// The longest key, in characters, a path gives whole; a longer one is shortened, so a refusal stays short.
const longestKeyInPath = 64

// maximumDepth is how many arrays and objects strict reads one inside another, as NamusKitWire's JSON reader does. A
// value inside that many is read, and an array or an object there is refused with TooDeep. The walk goes one level of
// the stack deeper for each, and json.Decoder's Token keeps one entry for each with no limit of its own, so this cap
// is all that bounds them.
const maximumDepth = 128

// decoder walks one document's tokens against the Go type it's decoded into, and collects every refusal.
type decoder struct {
	tokens     *json.Decoder
	path       []step
	refusals   Errors
	keys       map[reflect.Type]map[string]reflect.Type // each struct type's keys, found once per document
	options    []Option                                 // the caller's rules
	sawVersion bool                                     // the top-level object gave "v"
}

// step is one step of a path: an object's key, which may be withheld, or an array's index.
type step struct {
	key        string
	index      int
	isKey      bool
	isWithheld bool
}

// newDecoder walks data from a place in a document, sharing the document's keys and the caller's rules.
func newDecoder(data []byte, path []step, keys map[reflect.Type]map[string]reflect.Type,
	options []Option) *decoder {
	tokens := json.NewDecoder(bytes.NewReader(data))
	tokens.UseNumber()
	return &decoder{tokens: tokens, path: path, keys: keys, options: options}
}

// refuse records a problem at the current place.
func (d *decoder) refuse(problem Problem) {
	d.refusals = append(d.refusals, Error{Path: render(d.path), Problem: problem})
}

// matching lists the problems of the caller's rules that refuse text.
func (d *decoder) matching(text string) []Problem {
	var problems []Problem
	for _, option := range d.options {
		if option.match != nil && option.match(text) {
			problems = append(problems, option.problem)
		}
	}
	return problems
}

// refuseEach records each problem at the current place.
func (d *decoder) refuseEach(problems []Problem) {
	for _, problem := range problems {
		d.refuse(problem)
	}
}

// token reads the next token, refusing the document when it stops being JSON.
func (d *decoder) token() (json.Token, bool) {
	token, err := d.tokens.Token()
	if err != nil {
		d.refuse(Syntax)
		return nil, false
	}
	return token, true
}

// value reads one value for a field of type t, or for any value when t is nil. It returns false when the document
// stops being JSON, and nothing more can be read.
func (d *decoder) value(t reflect.Type) bool {
	if t != nil && t.Kind() == reflect.Interface {
		t = nil
	}
	base := t
	for base != nil && base.Kind() == reflect.Pointer {
		base = base.Elem()
	}
	if base != nil && decodesItself(base) {
		return d.selfDecoding(t, base)
	}
	token, ok := d.token()
	if !ok {
		return false
	}
	switch token := token.(type) {
	case json.Delim:
		if len(d.path) >= maximumDepth {
			d.refuse(TooDeep)
			return false
		}
		if token == '{' {
			return d.object(base)
		}
		return d.array(base)
	case nil:
		if t != nil && !canBeNull(t) {
			d.refuse(WrongType)
		}
	case bool:
		if base != nil && base.Kind() != reflect.Bool {
			d.refuse(WrongType)
		}
	case string:
		d.refuseEach(d.matching(token))
		d.text(token, base)
	case json.Number:
		d.refuseEach(d.matching(string(token)))
		d.number(token, base)
	}
	return true
}

// object reads an object's keys and values, after its opening brace, for a struct, a map or any value.
func (d *decoder) object(base reflect.Type) bool {
	var keys map[string]reflect.Type
	var element reflect.Type
	switch {
	case base == nil:
	case base.Kind() == reflect.Struct:
		keys = d.keysOf(base)
	case base.Kind() == reflect.Map:
		element = base.Elem()
	default:
		d.refuse(WrongType)
	}
	isTop := len(d.path) == 0
	seen := map[string]bool{}
	for d.tokens.More() {
		token, ok := d.token()
		if !ok {
			return false
		}
		key, _ := token.(string)
		refused := d.matching(key)
		d.path = append(d.path, step{key: key, isKey: true, isWithheld: len(refused) > 0})
		d.refuseEach(refused)
		if seen[key] {
			d.refuse(DuplicateKey)
		}
		seen[key] = true
		field := element
		if keys != nil {
			var known bool
			if field, known = keys[key]; !known {
				d.refuse(unknown(key, keys))
			}
		}
		if isTop && key == "v" {
			d.sawVersion = true
		}
		if !d.value(field) {
			return false
		}
		d.path = d.path[:len(d.path)-1]
	}
	_, ok := d.token()
	return ok
}

// unknown says why a struct has no field for a key: the key names one in another case, or none at all.
func unknown(key string, keys map[string]reflect.Type) Problem {
	for name := range keys {
		if strings.EqualFold(name, key) {
			return KeyInAnotherCase
		}
	}
	return UnknownKey
}

// array reads an array's values, after its opening bracket, for a slice, an array of its length or any value.
func (d *decoder) array(base reflect.Type) bool {
	var element reflect.Type
	isList := base != nil && (base.Kind() == reflect.Slice || base.Kind() == reflect.Array) && !isBytes(base)
	switch {
	case base == nil:
	case isList:
		element = base.Elem()
	default:
		d.refuse(WrongType)
	}
	count := 0
	for ; d.tokens.More(); count++ {
		d.path = append(d.path, step{index: count})
		if !d.value(element) {
			return false
		}
		d.path = d.path[:len(d.path)-1]
	}
	if isList && base.Kind() == reflect.Array && count != base.Len() {
		d.refuse(WrongType)
	}
	_, ok := d.token()
	return ok
}

// text checks a string for a field: a string, bytes in base64, or any value.
func (d *decoder) text(s string, base reflect.Type) {
	switch {
	case base == nil, base.Kind() == reflect.String && base != reflect.TypeFor[json.Number]():
	case isBytes(base):
		if _, err := base64.StdEncoding.DecodeString(s); err != nil {
			d.refuse(ValueRefused)
		}
	default:
		d.refuse(WrongType)
	}
}

// number checks a number for a field: an integer that fits its size, a float in its range, or any value.
func (d *decoder) number(n json.Number, base reflect.Type) {
	if base == nil || base == reflect.TypeFor[json.Number]() {
		return
	}
	var err error
	switch base.Kind() {
	case reflect.Int, reflect.Int8, reflect.Int16, reflect.Int32, reflect.Int64:
		_, err = strconv.ParseInt(string(n), 10, base.Bits())
	case reflect.Uint, reflect.Uint8, reflect.Uint16, reflect.Uint32, reflect.Uint64, reflect.Uintptr:
		_, err = strconv.ParseUint(string(n), 10, base.Bits())
	case reflect.Float32, reflect.Float64:
		_, err = strconv.ParseFloat(string(n), base.Bits())
	default:
		d.refuse(WrongType)
		return
	}
	if err != nil {
		d.refuse(BadNumber)
	}
}

// selfDecoding reads a value whose type decodes itself: it checks the value's keys for duplicates at any depth, and
// then gives it to the type. A pointer to such a type may be null.
func (d *decoder) selfDecoding(t, base reflect.Type) bool {
	var raw json.RawMessage
	if err := d.tokens.Decode(&raw); err != nil {
		d.refuse(Syntax)
		return false
	}
	inner := newDecoder(raw, d.path, d.keys, d.options)
	inner.value(nil)
	d.refusals = append(d.refusals, inner.refusals...)
	d.sawVersion = d.sawVersion || inner.sawVersion
	if len(inner.refusals) > 0 || (t.Kind() == reflect.Pointer && string(raw) == "null") {
		return true
	}
	target := reflect.New(base).Interface()
	if self, isJSON := target.(json.Unmarshaler); isJSON {
		if err := self.UnmarshalJSON(raw); err != nil {
			d.refuseFrom(err)
		}
		return true
	}
	var text string
	if json.Unmarshal(raw, &text) != nil {
		d.refuse(WrongType)
	} else if err := target.(encoding.TextUnmarshaler).UnmarshalText([]byte(text)); err != nil {
		d.refuseFrom(err)
	}
	return true
}

// refuseFrom records what a type that decodes itself refused: each refusal of an Errors, as a type that reads its
// value with strict returns, at its own path under the value's; or else the Problem the error names, or ValueRefused
// when it names none.
func (d *decoder) refuseFrom(err error) {
	if refusals, isErrors := errors.AsType[Errors](err); isErrors && len(refusals) > 0 {
		at := render(d.path)
		for _, refusal := range refusals {
			d.refusals = append(d.refusals, Error{Path: at + strings.TrimPrefix(refusal.Path, "$"), Problem: refusal.Problem})
		}
		return
	}
	if problem, isProblem := errors.AsType[Problem](err); isProblem {
		d.refuse(problem)
		return
	}
	d.refuse(ValueRefused)
}

// keysOf finds a struct type's keys once per document.
func (d *decoder) keysOf(t reflect.Type) map[string]reflect.Type {
	keys, found := d.keys[t]
	if !found {
		keys = structKeys(t)
		d.keys[t] = keys
	}
	return keys
}

// decodesItself reports whether a type decodes its own JSON or text.
func decodesItself(t reflect.Type) bool {
	pointer := reflect.PointerTo(t)
	return pointer.Implements(reflect.TypeFor[json.Unmarshaler]()) ||
		pointer.Implements(reflect.TypeFor[encoding.TextUnmarshaler]())
}

// isBytes reports whether a type is a byte slice, which encoding/json reads from base64 text.
func isBytes(t reflect.Type) bool {
	return t.Kind() == reflect.Slice && t.Elem().Kind() == reflect.Uint8
}

// canBeNull reports whether null means something for a field of type t: no value, rather than a silent no-op.
func canBeNull(t reflect.Type) bool {
	switch t.Kind() {
	case reflect.Pointer, reflect.Map, reflect.Slice, reflect.Interface:
		return true
	}
	return false
}

// render writes a path as JSONPath: $ for the document, .key for a plain word, ["key"] quoted in ASCII for any
// other key, [?] for a key the caller's rules refused, and [index] for an array's value.
func render(path []step) string {
	var b strings.Builder
	b.WriteString("$")
	for _, s := range path {
		switch {
		case !s.isKey:
			b.WriteString("[" + strconv.Itoa(s.index) + "]")
		case s.isWithheld:
			b.WriteString("[?]")
		case isWord(s.key):
			b.WriteString("." + s.key)
		default:
			b.WriteString("[" + strconv.QuoteToASCII(shortened(s.key)) + "]")
		}
	}
	return b.String()
}

// isWord reports whether a key is a plain word a path can give after a dot: ASCII letters, digits and underscores,
// not starting with a digit, and not long.
func isWord(key string) bool {
	if key == "" || len(key) > longestKeyInPath || key[0] >= '0' && key[0] <= '9' {
		return false
	}
	for _, c := range []byte(key) {
		if !(c == '_' || c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9') {
			return false
		}
	}
	return true
}

// shortened cuts a long key to its first characters and an ellipsis.
func shortened(key string) string {
	if utf8.RuneCountInString(key) <= longestKeyInPath {
		return key
	}
	return string([]rune(key)[:longestKeyInPath]) + "…"
}
