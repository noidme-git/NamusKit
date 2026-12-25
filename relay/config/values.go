package config

import (
	"math"
	"strconv"
	"time"
)

// Duration is a span of time, written as a whole number and one unit: s for seconds, m for minutes, h for hours or
// d for days of 24 hours ("15m", "30d", "0s"). It takes one unit, in lower case, so an M can't be read as months,
// and no sign, space, fraction or leading zero: "90m" rather than "1h30m". Convert it with time.Duration.
type Duration time.Duration

// UnmarshalText reads a Duration, and refuses any other text with BadDuration.
func (d *Duration) UnmarshalText(text []byte) error {
	if len(text) < 2 {
		return BadDuration
	}
	var unit time.Duration
	switch text[len(text)-1] {
	case 's':
		unit = time.Second
	case 'm':
		unit = time.Minute
	case 'h':
		unit = time.Hour
	case 'd':
		unit = 24 * time.Hour
	default:
		return BadDuration
	}
	count, isWhole := wholeNumber(string(text[:len(text)-1]))
	if !isWhole || count > math.MaxInt64/int64(unit) {
		return BadDuration
	}
	*d = Duration(time.Duration(count) * unit)
	return nil
}

// Size is a size in bytes, written as a whole number (16384): never as text such as "16KB", a fraction, an
// exponent or a number below zero.
type Size int64

// UnmarshalJSON reads a Size, and refuses any other value, null included, with BadSize.
func (s *Size) UnmarshalJSON(data []byte) error {
	count, isWhole := wholeNumber(string(data))
	if !isWhole {
		return BadSize
	}
	*s = Size(count)
	return nil
}

// wholeNumber reads ASCII digits, with no sign and no leading zero, as a number an int64 holds.
func wholeNumber(text string) (int64, bool) {
	if text == "" || len(text) > 1 && text[0] == '0' {
		return 0, false
	}
	for _, c := range []byte(text) {
		if c < '0' || c > '9' {
			return 0, false
		}
	}
	count, err := strconv.ParseInt(text, 10, 64)
	return count, err == nil
}
