package detect

import (
	"math"
	"math/bits"
	"strconv"
	"unicode/utf16"
	"unicode/utf8"
)

// The text screen format reads its document as NamusKitWire's JSONValue(parsing:) reads JSON, so a relay and an app
// see the same values in the same bytes, or both refuse them. Beyond RFC 8259's grammar, it refuses a key repeated in
// one object, a byte order mark, an escape that names half of a surrogate pair, strings that aren't UTF-8, a number a
// double can't carry, and arrays and objects nested more than 128 deep. Keys are compared byte for byte: the kit also
// refuses one key in two Unicode normalization forms, which here reads as two keys, and as the format's keys are ASCII
// and its list names must be, such a document is refused anyway, as an unexpected key or a name that isn't one.

// jsonKind is the kind of a JSON value.
type jsonKind uint8

// The kinds.
const (
	jsonNull jsonKind = iota
	jsonBool
	jsonNumber
	jsonString
	jsonArray
	jsonObject
)

// jsonValue is one JSON value.
type jsonValue struct {
	kind   jsonKind
	number float64
	text   string
	array  []jsonValue
	object map[string]jsonValue
}

// The bounds the reader keeps, as NamusKitWire's does.
const (
	// maximumDepth is how many arrays and objects may nest, one inside another.
	maximumDepth = 128
	// exponentLimit is where an exponent's digits stop counting: far past any a double can hold.
	exponentLimit = 1 << 40
)

// parseJSON reads data as one strict JSON document, or reports false.
func parseJSON(data []byte) (jsonValue, bool) {
	p := jsonParser{data: data}
	value, ok := p.value(0)
	if !ok {
		return jsonValue{}, false
	}
	p.skipSpace()
	return value, p.at == len(p.data)
}

// jsonParser reads a document from its start.
type jsonParser struct {
	data []byte
	at   int
}

func (p *jsonParser) skipSpace() {
	for p.at < len(p.data) {
		switch p.data[p.at] {
		case ' ', '\t', '\n', '\r':
			p.at++
		default:
			return
		}
	}
}

// value reads the value at the reader's place, inside depth arrays and objects.
func (p *jsonParser) value(depth int) (jsonValue, bool) {
	p.skipSpace()
	if p.at >= len(p.data) {
		return jsonValue{}, false
	}
	switch c := p.data[p.at]; {
	case c == '{' || c == '[':
		if depth >= maximumDepth {
			return jsonValue{}, false
		}
		if c == '{' {
			return p.object(depth + 1)
		}
		return p.array(depth + 1)
	case c == '"':
		text, ok := p.string()
		return jsonValue{kind: jsonString, text: text}, ok
	case c == '-' || '0' <= c && c <= '9':
		number, ok := p.number()
		return jsonValue{kind: jsonNumber, number: number}, ok
	case c == 't':
		return jsonValue{kind: jsonBool}, p.literal("true")
	case c == 'f':
		return jsonValue{kind: jsonBool}, p.literal("false")
	case c == 'n':
		return jsonValue{kind: jsonNull}, p.literal("null")
	}
	return jsonValue{}, false
}

func (p *jsonParser) literal(word string) bool {
	if len(p.data)-p.at < len(word) || string(p.data[p.at:p.at+len(word)]) != word {
		return false
	}
	p.at += len(word)
	return true
}

func (p *jsonParser) object(depth int) (jsonValue, bool) {
	p.at++
	members := map[string]jsonValue{}
	p.skipSpace()
	if p.at < len(p.data) && p.data[p.at] == '}' {
		p.at++
		return jsonValue{kind: jsonObject, object: members}, true
	}
	for {
		p.skipSpace()
		key, ok := p.string()
		if !ok {
			return jsonValue{}, false
		}
		if _, repeated := members[key]; repeated {
			return jsonValue{}, false
		}
		p.skipSpace()
		if p.at >= len(p.data) || p.data[p.at] != ':' {
			return jsonValue{}, false
		}
		p.at++
		value, ok := p.value(depth)
		if !ok {
			return jsonValue{}, false
		}
		members[key] = value
		more, ok := p.separator('}')
		if !ok {
			return jsonValue{}, false
		}
		if !more {
			return jsonValue{kind: jsonObject, object: members}, true
		}
	}
}

func (p *jsonParser) array(depth int) (jsonValue, bool) {
	p.at++
	var elements []jsonValue
	p.skipSpace()
	if p.at < len(p.data) && p.data[p.at] == ']' {
		p.at++
		return jsonValue{kind: jsonArray, array: elements}, true
	}
	for {
		value, ok := p.value(depth)
		if !ok {
			return jsonValue{}, false
		}
		elements = append(elements, value)
		more, ok := p.separator(']')
		if !ok {
			return jsonValue{}, false
		}
		if !more {
			return jsonValue{kind: jsonArray, array: elements}, true
		}
	}
}

// separator reads a comma, reporting that more follows, or the closing bracket.
func (p *jsonParser) separator(closing byte) (more, ok bool) {
	p.skipSpace()
	if p.at >= len(p.data) {
		return false, false
	}
	c := p.data[p.at]
	p.at++
	return c == ',', c == ',' || c == closing
}

func (p *jsonParser) string() (string, bool) {
	if p.at >= len(p.data) || p.data[p.at] != '"' {
		return "", false
	}
	p.at++
	var text []byte
	for {
		start := p.at
		for p.at < len(p.data) && p.data[p.at] >= 0x20 && p.data[p.at] != '"' && p.data[p.at] != '\\' {
			p.at++
		}
		text = append(text, p.data[start:p.at]...)
		if p.at >= len(p.data) {
			return "", false
		}
		if p.data[p.at] == '"' {
			break
		}
		// A control character, which a string must escape.
		if p.data[p.at] != '\\' {
			return "", false
		}
		var ok bool
		if text, ok = p.escape(text); !ok {
			return "", false
		}
	}
	p.at++
	// Escapes add only whole characters, so bytes that aren't UTF-8 came in raw.
	if !utf8.Valid(text) {
		return "", false
	}
	return string(text), true
}

// escape appends the character an escape names to text.
func (p *jsonParser) escape(text []byte) ([]byte, bool) {
	p.at++
	if p.at >= len(p.data) {
		return nil, false
	}
	c := p.data[p.at]
	p.at++
	switch c {
	case '"', '\\', '/':
		return append(text, c), true
	case 'b':
		return append(text, '\b'), true
	case 'f':
		return append(text, '\f'), true
	case 'n':
		return append(text, '\n'), true
	case 'r':
		return append(text, '\r'), true
	case 't':
		return append(text, '\t'), true
	case 'u':
		unit, ok := p.hexUnit()
		switch {
		case !ok, 0xDC00 <= unit && unit <= 0xDFFF:
			return nil, false
		case 0xD800 <= unit && unit <= 0xDBFF:
			if len(p.data)-p.at < 2 || p.data[p.at] != '\\' || p.data[p.at+1] != 'u' {
				return nil, false
			}
			p.at += 2
			low, ok := p.hexUnit()
			if !ok || low < 0xDC00 || low > 0xDFFF {
				return nil, false
			}
			return utf8.AppendRune(text, utf16.DecodeRune(unit, low)), true
		}
		return utf8.AppendRune(text, unit), true
	}
	return nil, false
}

// hexUnit reads the four hex digits of a \u escape.
func (p *jsonParser) hexUnit() (rune, bool) {
	if len(p.data)-p.at < 4 {
		return 0, false
	}
	unit, err := strconv.ParseUint(string(p.data[p.at:p.at+4]), 16, 16)
	if err != nil {
		return 0, false
	}
	p.at += 4
	return rune(unit), true
}

// number reads a number, refusing one a double can't carry: one too large, one too close to zero to be anything but
// zero, and a whole number below 2^64 that the double nearest it doesn't hold exactly, unless the text is how a double
// is written (RFC 8785), as a reader of doubles and a reader of integers would take it for two numbers.
func (p *jsonParser) number() (float64, bool) {
	start := p.at
	negative := p.data[p.at] == '-'
	if negative {
		p.at++
	}
	integer, ok := p.integerDigits()
	if !ok {
		return 0, false
	}
	var fraction []byte
	if p.at < len(p.data) && p.data[p.at] == '.' {
		p.at++
		if fraction, ok = p.digits(); !ok {
			return 0, false
		}
	}
	exponent := 0
	if p.at < len(p.data) && (p.data[p.at] == 'e' || p.data[p.at] == 'E') {
		p.at++
		exponentNegative := p.at < len(p.data) && p.data[p.at] == '-'
		if exponentNegative || p.at < len(p.data) && p.data[p.at] == '+' {
			p.at++
		}
		digits, ok := p.digits()
		if !ok {
			return 0, false
		}
		for _, d := range digits {
			exponent = min(exponent*10+int(d-'0'), exponentLimit)
		}
		if exponentNegative {
			exponent = -exponent
		}
	}
	number, err := strconv.ParseFloat(string(p.data[start:p.at]), 64)
	if math.IsInf(number, 0) {
		return 0, false
	}
	if number == 0 {
		// Only zeros may read as zero: any other digit means a number too close to zero for a double.
		return 0, allZeros(integer) && allZeros(fraction)
	}
	if err != nil {
		return 0, false
	}
	if math.Abs(number) >= 1<<53 {
		magnitude, whole := wholeMagnitude(integer, fraction, exponent)
		if whole && (!negative || magnitude <= 1<<63) && !canRead(magnitude, math.Abs(number)) {
			return 0, false
		}
	}
	return number, true
}

// integerDigits reads a number's integer part: a zero, or digits that don't start with one.
func (p *jsonParser) integerDigits() ([]byte, bool) {
	if p.at >= len(p.data) || p.data[p.at] < '0' || p.data[p.at] > '9' {
		return nil, false
	}
	if p.data[p.at] == '0' {
		p.at++
		return p.data[p.at-1 : p.at], true
	}
	return p.digits()
}

// digits reads one digit or more.
func (p *jsonParser) digits() ([]byte, bool) {
	start := p.at
	for p.at < len(p.data) && '0' <= p.data[p.at] && p.data[p.at] <= '9' {
		p.at++
	}
	return p.data[start:p.at], p.at > start
}

func allZeros(digits []byte) bool {
	for _, d := range digits {
		if d != '0' {
			return false
		}
	}
	return true
}

// wholeMagnitude gives the magnitude of the number written with integer and fraction digits times ten to exponent,
// when it's a whole number below 2^64, however it's written.
func wholeMagnitude(integer, fraction []byte, exponent int) (uint64, bool) {
	digits := append(append([]byte(nil), integer...), fraction...)
	scale := exponent - len(fraction)
	for len(digits) > 0 && digits[len(digits)-1] == '0' {
		digits = digits[:len(digits)-1]
		scale++
	}
	for len(digits) > 0 && digits[0] == '0' {
		digits = digits[1:]
	}
	// The largest uint64 has 20 digits.
	if scale < 0 || len(digits)+scale > 20 {
		return 0, false
	}
	var magnitude uint64
	for index := 0; index < len(digits)+scale; index++ {
		digit := uint64(0)
		if index < len(digits) {
			digit = uint64(digits[index] - '0')
		}
		high, shifted := bits.Mul64(magnitude, 10)
		sum, carry := bits.Add64(shifted, digit, 0)
		if high != 0 || carry != 0 {
			return 0, false
		}
		magnitude = sum
	}
	return magnitude, true
}

// canRead reports whether text naming the whole number integer may be read as the double number: the double holds
// it exactly, or the text is how RFC 8785 writes that double, so a double wrote it.
func canRead(integer uint64, number float64) bool {
	exact := bits.Len64(integer)-bits.TrailingZeros64(integer) <= 53
	return exact || strconv.FormatFloat(number, 'f', -1, 64) == strconv.FormatUint(integer, 10)
}
