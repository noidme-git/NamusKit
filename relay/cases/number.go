package cases

import (
	"crypto/sha256"
	"encoding/binary"
	"strings"
)

// TicketNumber is the number a person quotes for a case, such as R-7K2M-9QXD-4HTA: "R-", then the first 60 bits of
// SHA-256 over the case's raw ID, in Crockford's base32, in three groups of four. The reporter's device works out
// the same number from the report's ID before it sends the report, so it shows the number at once, and the
// operator's server finds the case by it. Its zero value is the number R-0000-0000-0000. It's written and read as
// text, as JSON is, in the form String gives.
type TicketNumber struct {
	value uint64 // the 60 bits, in the low bits
}

// ticketAlphabet is Crockford's base32, each symbol's value its place: no I, L, O or U.
const ticketAlphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"

// ticketSymbols is how many symbols of five bits a ticket number holds: 60 bits.
const ticketSymbols = 12

// TicketNumberOf is the ticket number of the case whose raw ID is id.
func TicketNumberOf(id string) TicketNumber {
	digest := sha256.Sum256([]byte(id))
	return TicketNumber{value: binary.BigEndian.Uint64(digest[:8]) >> 4}
}

// ParseTicketNumber reads a ticket number as a person may type it: "R" or "r", then 12 symbols of Crockford's
// base32 in either case, with I and L read as 1 and O as 0, and hyphens anywhere after the R passed over. It returns
// NotATicketNumber for any other text, U among the letters and a space anywhere. The reporter's device reads text
// the same way.
func ParseTicketNumber(text string) (TicketNumber, error) {
	if text == "" || text[0] != 'R' && text[0] != 'r' {
		return TicketNumber{}, NotATicketNumber
	}
	var value uint64
	count := 0
	for _, c := range []byte(text[1:]) {
		if c == '-' {
			continue
		}
		symbol, isSymbol := ticketSymbol(c)
		if !isSymbol || count == ticketSymbols {
			return TicketNumber{}, NotATicketNumber
		}
		value = value<<5 | uint64(symbol)
		count++
	}
	if count != ticketSymbols {
		return TicketNumber{}, NotATicketNumber
	}
	return TicketNumber{value: value}, nil
}

// String is the number's text, in capitals and in groups: R-XXXX-XXXX-XXXX.
func (n TicketNumber) String() string {
	text := make([]byte, 0, len("R-XXXX-XXXX-XXXX"))
	text = append(text, 'R')
	for place := range ticketSymbols {
		if place%4 == 0 {
			text = append(text, '-')
		}
		text = append(text, ticketAlphabet[n.value>>(5*(ticketSymbols-1-place))&0x1F])
	}
	return string(text)
}

// MarshalText writes the number as String does, so a value that holds one, such as an Alert a worker keeps or a
// notifier sends, writes it as its text.
func (n TicketNumber) MarshalText() ([]byte, error) {
	return []byte(n.String()), nil
}

// UnmarshalText reads a number only as MarshalText writes it: text a person typed is ParseTicketNumber's to read. It
// returns NotATicketNumber for any other text.
func (n *TicketNumber) UnmarshalText(text []byte) error {
	number, err := ParseTicketNumber(string(text))
	if err != nil || number.String() != string(text) {
		return NotATicketNumber
	}
	*n = number
	return nil
}

// ticketSymbol is the value of one byte of a ticket number as a person may type it, in either case, with I and L
// read as 1 and O as 0; false for a byte outside the alphabet.
func ticketSymbol(c byte) (byte, bool) {
	if c >= 'a' && c <= 'z' {
		c -= 'a' - 'A'
	}
	switch c {
	case 'O':
		return 0, true
	case 'I', 'L':
		return 1, true
	}
	place := strings.IndexByte(ticketAlphabet, c)
	return byte(place), place >= 0
}
