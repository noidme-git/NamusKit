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
)

// maximumDepth is how many arrays and objects strict reads one inside another, as NamusKitWire's JSON reader does. A
// value inside that many is read, and an array or an object there is refused with TooDeep. The walk goes one level of
// the stack deeper for each, and json.Decoder's Token keeps one entry for each with no limit of its own, so this cap
// is all that bounds them.
const maximumDepth = 128

// decoder walks one document's tokens against the Go type it's decoded into, and collects its refusals.
type decoder struct {
	tokens     *json.Decoder
	path       []step
	refusals   *Collector                        // the document's, shared with each walk inside it
	keys       map[reflect.Type]map[string]field // each struct type's keys, found once per document
	options    []Option                          // the caller's rules
	sawVersion bool                              // the top-level object gave "v"
}

// step is one step of a path: an object's key, which may be withheld, or an array's index.
type step struct {
	key        string
	index      int
	isKey      bool
	isWithheld bool
}

// newDecoder walks data from a place in a document, sharing the document's keys, the caller's rules and the
// document's refusals.
func newDecoder(data []byte, path []step, keys map[reflect.Type]map[string]field, options []Option,
	refusals *Collector) *decoder {
	tokens := json.NewDecoder(bytes.NewReader(data))
	tokens.UseNumber()
	return &decoder{tokens: tokens, path: path, keys: keys, options: options, refusals: refusals}
}

// refuse records a problem at the current place, unless the document's refusals are full.
func (d *decoder) refuse(problem Problem) {
	if !d.refusals.IsFull() {
		d.refusals.Refuse(render(d.path), problem)
	}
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

// value reads one value for a field of type t, or for any value when t is nil, where the value decoded into holds
// held, which isn't valid where it holds nothing yet. It returns false when reading stops: the document stops being
// JSON, nests too deep, or has given as many refusals as an Errors holds.
func (d *decoder) value(t reflect.Type, held reflect.Value) bool {
	base, held := into(t, held)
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
			return d.object(base, held)
		}
		return d.array(base, held)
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
	return !d.refusals.IsFull()
}

// into finds what encoding/json decodes a value into at a place of type t that holds held, as its indirect does. It
// follows a pointer to what it points to, and an interface that holds a pointer that isn't nil to that pointer, and
// returns the type it stops at, which is neither, and what is held there. An interface that holds anything else, or
// nothing, is any value, which encoding/json fills anew; so is one that a pointer it holds points back to, as with
// var v any; v = &v. held isn't valid, nor what into finds from it, where nothing is held yet: past a nil pointer, in
// a map's value and past a slice's end, where encoding/json makes a new value.
func into(t reflect.Type, held reflect.Value) (reflect.Type, reflect.Value) {
	for t != nil {
		switch t.Kind() {
		case reflect.Interface:
			if !held.IsValid() || held.IsNil() || held.Elem().Kind() != reflect.Pointer || held.Elem().IsNil() {
				return nil, reflect.Value{}
			}
			held = held.Elem()
			t = held.Type()
		case reflect.Pointer:
			if held.IsValid() && !held.IsNil() {
				if pointed := held.Elem(); pointed.Kind() == reflect.Interface && pointed.Elem().Equal(held) {
					return nil, reflect.Value{}
				}
				held = held.Elem()
			} else {
				held = reflect.Value{}
			}
			t = t.Elem()
		default:
			return t, held
		}
	}
	return nil, reflect.Value{}
}

// fieldOf is the field of held, a struct, at index, as encoding/json finds it, or isn't valid when held isn't or an
// embedded pointer on the way is nil, where encoding/json makes a new struct.
func fieldOf(held reflect.Value, index []int) reflect.Value {
	if !held.IsValid() {
		return reflect.Value{}
	}
	f, err := held.FieldByIndexErr(index)
	if err != nil {
		return reflect.Value{}
	}
	return f
}

// object reads an object's keys and values, after its opening brace, for a struct, a map with keys encoding/json
// reads, or any value, where the value decoded into holds held. A key is given twice when its text is, or, in a map,
// when the map holds a key equal to it already, as encoding/json makes them: so 1 and 01 are one integer, and two
// cases a key type's decoder reads alike are one key.
func (d *decoder) object(base reflect.Type, held reflect.Value) bool {
	var keys map[string]field
	var element, keyType reflect.Type
	var mapKeys reflect.Value // a map's keys so far, as encoding/json makes them
	switch {
	case base == nil:
	case base.Kind() == reflect.Struct:
		keys = d.keysOf(base)
	case base.Kind() == reflect.Map && isMapKey(base.Key()):
		element, keyType = base.Elem(), base.Key()
		mapKeys = reflect.MakeMap(reflect.MapOf(keyType, reflect.TypeFor[struct{}]()))
	default:
		d.refuse(WrongType)
	}
	if d.refusals.IsFull() {
		return false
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
		isGivenTwice := seen[key]
		seen[key] = true
		if keyType != nil && len(refused) == 0 {
			if made, isRead := d.mapKey(key, keyType); isRead {
				isGivenTwice = isGivenTwice || mapKeys.MapIndex(made).IsValid()
				mapKeys.SetMapIndex(made, reflect.ValueOf(struct{}{}))
			}
		}
		if isGivenTwice {
			d.refuse(DuplicateKey)
		}
		// A map's value holds nothing yet: encoding/json makes each one new.
		valueType, valueHeld := element, reflect.Value{}
		if keys != nil {
			if f, known := keys[key]; known {
				valueType, valueHeld = f.t, fieldOf(held, f.index)
			} else {
				d.refuse(unknown(key, keys))
			}
		}
		if isTop && key == "v" {
			d.sawVersion = true
		}
		if d.refusals.IsFull() || !d.value(valueType, valueHeld) {
			return false
		}
		d.path = d.path[:len(d.path)-1]
	}
	_, ok := d.token()
	return ok
}

// isMapKey reports whether encoding/json reads a map whose keys are of type t: text, an integer, or a type that
// decodes itself from text.
func isMapKey(t reflect.Type) bool {
	return t.Kind() == reflect.String || isSigned(t) || isUnsigned(t) || decodesFromText(t)
}

// mapKey reads a key at the current place for a map whose keys are of type t, as encoding/json reads it: given to t's
// own decoder when t decodes itself from text, and else as an integer of t's size, or as text. It returns the key as
// encoding/json makes it, a value of type t, which the map holds as one with every key equal to it; or false when it
// refuses the key.
func (d *decoder) mapKey(key string, t reflect.Type) (reflect.Value, bool) {
	made := reflect.New(t)
	switch {
	case decodesFromText(t):
		var err error
		if self, isJSON := made.Interface().(json.Unmarshaler); isJSON {
			// encoding/json gives a key type that reads JSON the key as JSON text, quoted.
			quoted, _ := json.Marshal(key)
			err = self.UnmarshalJSON(quoted)
		} else {
			err = made.Interface().(encoding.TextUnmarshaler).UnmarshalText([]byte(key))
		}
		if err != nil {
			d.refuseFrom(err)
			return reflect.Value{}, false
		}
	case isSigned(t):
		n, err := strconv.ParseInt(key, 10, t.Bits())
		if err != nil {
			d.refuse(keyProblem(key, err))
			return reflect.Value{}, false
		}
		made.Elem().SetInt(n)
	case isUnsigned(t):
		n, err := strconv.ParseUint(key, 10, t.Bits())
		if err != nil {
			d.refuse(keyProblem(key, err))
			return reflect.Value{}, false
		}
		made.Elem().SetUint(n)
	default:
		made.Elem().SetString(key)
	}
	return made.Elem(), true
}

// keyProblem says why a key isn't an integer its map holds, as a number value's problem would: BadNumber for a number
// out of the key type's range, or one with a fraction, an exponent or a sign it can't have, and WrongType for text
// that isn't a number.
func keyProblem(key string, err error) Problem {
	if errors.Is(err, strconv.ErrRange) || isNumber(key) {
		return BadNumber
	}
	return WrongType
}

// isNumber reports whether text is a number as JSON writes one.
func isNumber(text string) bool {
	isDigit := func(c byte) bool { return c >= '0' && c <= '9' }
	return text != "" && (text[0] == '-' || isDigit(text[0])) && isDigit(text[len(text)-1]) && json.Valid([]byte(text))
}

// unknown says why a struct has no field for a key: the key names one in another case, or none at all.
func unknown(key string, keys map[string]field) Problem {
	for name := range keys {
		if strings.EqualFold(name, key) {
			return KeyInAnotherCase
		}
	}
	return UnknownKey
}

// array reads an array's values, after its opening bracket, for a slice, an array of its length or any value, where
// the value decoded into holds held: encoding/json decodes into a slice's elements up to its length, and makes new
// ones past it.
func (d *decoder) array(base reflect.Type, held reflect.Value) bool {
	var element reflect.Type
	isList := base != nil && (base.Kind() == reflect.Slice || base.Kind() == reflect.Array) && !isBytes(base)
	switch {
	case base == nil:
	case isList:
		element = base.Elem()
	default:
		d.refuse(WrongType)
	}
	if d.refusals.IsFull() {
		return false
	}
	count := 0
	for ; d.tokens.More(); count++ {
		d.path = append(d.path, step{index: count})
		var elementHeld reflect.Value
		if isList && held.IsValid() && count < held.Len() {
			elementHeld = held.Index(count)
		}
		if !d.value(element, elementHeld) {
			return false
		}
		d.path = d.path[:len(d.path)-1]
	}
	if isList && base.Kind() == reflect.Array && count != base.Len() {
		d.refuse(WrongType)
	}
	if d.refusals.IsFull() {
		return false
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
	switch {
	case isSigned(base):
		_, err = strconv.ParseInt(string(n), 10, base.Bits())
	case isUnsigned(base):
		_, err = strconv.ParseUint(string(n), 10, base.Bits())
	case base.Kind() == reflect.Float32 || base.Kind() == reflect.Float64:
		_, err = strconv.ParseFloat(string(n), base.Bits())
	default:
		d.refuse(WrongType)
		return
	}
	if err != nil {
		d.refuse(BadNumber)
	}
}

// selfDecoding reads a value whose type, base, decodes itself, at a place of type t: it checks the value's keys for
// duplicates at any depth, and then gives it to the type. A pointer to such a type, or an interface that holds one,
// may be null, which encoding/json stores as nil and gives to no decoder.
func (d *decoder) selfDecoding(t, base reflect.Type) bool {
	var raw json.RawMessage
	if err := d.tokens.Decode(&raw); err != nil {
		d.refuse(Syntax)
		return false
	}
	before := len(d.refusals.refusals)
	inner := newDecoder(raw, d.path, d.keys, d.options, d.refusals)
	inner.value(nil, reflect.Value{})
	d.sawVersion = d.sawVersion || inner.sawVersion
	storesNil := t.Kind() == reflect.Pointer || t.Kind() == reflect.Interface
	if len(d.refusals.refusals) > before || (storesNil && string(raw) == "null") {
		return !d.refusals.IsFull()
	}
	target := reflect.New(base).Interface()
	if self, isJSON := target.(json.Unmarshaler); isJSON {
		if err := self.UnmarshalJSON(raw); err != nil {
			d.refuseFrom(err)
		}
		return !d.refusals.IsFull()
	}
	var text string
	if json.Unmarshal(raw, &text) != nil {
		d.refuse(WrongType)
	} else if err := target.(encoding.TextUnmarshaler).UnmarshalText([]byte(text)); err != nil {
		d.refuseFrom(err)
	}
	return !d.refusals.IsFull()
}

// refuseFrom records what a type that decodes itself refused: each refusal of an Errors, as a type that reads its
// value with strict returns, at its own path under the value's, as many as the document's refusals take; or else the
// Problem the error names, or ValueRefused when it names none.
func (d *decoder) refuseFrom(err error) {
	if refusals, isErrors := errors.AsType[Errors](err); isErrors && len(refusals) > 0 {
		at := render(d.path)
		for _, refusal := range refusals {
			if d.refusals.IsFull() {
				return
			}
			d.refusals.Refuse(at+strings.TrimPrefix(refusal.Path, "$"), refusal.Problem)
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
func (d *decoder) keysOf(t reflect.Type) map[string]field {
	keys, found := d.keys[t]
	if !found {
		keys = structKeys(t)
		d.keys[t] = keys
	}
	return keys
}

// decodesItself reports whether a type decodes its own JSON or text.
func decodesItself(t reflect.Type) bool {
	return reflect.PointerTo(t).Implements(reflect.TypeFor[json.Unmarshaler]()) || decodesFromText(t)
}

// decodesFromText reports whether a type decodes itself from text: an encoding.TextUnmarshaler.
func decodesFromText(t reflect.Type) bool {
	return reflect.PointerTo(t).Implements(reflect.TypeFor[encoding.TextUnmarshaler]())
}

// isSigned reports whether a type is a signed integer.
func isSigned(t reflect.Type) bool {
	switch t.Kind() {
	case reflect.Int, reflect.Int8, reflect.Int16, reflect.Int32, reflect.Int64:
		return true
	}
	return false
}

// isUnsigned reports whether a type is an unsigned integer.
func isUnsigned(t reflect.Type) bool {
	switch t.Kind() {
	case reflect.Uint, reflect.Uint8, reflect.Uint16, reflect.Uint32, reflect.Uint64, reflect.Uintptr:
		return true
	}
	return false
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
