package testkit

import (
	"encoding/hex"
	"fmt"
	"net/netip"
	"strings"
	"testing"
	"unicode"
)

// keyPrefix is how many of a key's hex digits Never also looks for alone: eight digits, 32 bits, still tell one key
// from the others a relay sees, so a log line that cuts a key short to as few still names it.
const keyPrefix = 8

// coarsestCell is the fewest characters of a geohash cell Never looks for: a cell of four, about 20 km a side, still
// tells where someone is.
const coarsestCell = 4

// shortestWord is the fewest letters or digits of a word of a text Never looks for alone: a shorter one says little
// of what the text said, and stands in a log's own words.
const shortestWord = 4

// Never is what a log must never hold: the keys, addresses, cells and texts a test's session carried, each by a name
// a failure gives, in the forms a careless log line might give it. A test adds each value its session carries, then
// checks what the code under test logged. Its zero value holds nothing; an empty value adds nothing.
type Never struct {
	values []neverValue
}

// neverValue is one value a log must never hold: its name, and its forms, in lower case.
type neverValue struct {
	name  string
	forms []string
}

// Key adds a key, an event's ID, a signature or a blob's hash, written as hex digits: whole, and its first eight
// digits, in either case.
func (n *Never) Key(name, hexDigits string) {
	forms := []string{hexDigits}
	if len(hexDigits) > keyPrefix {
		forms = append(forms, hexDigits[:keyPrefix])
	}
	n.add(name, forms...)
}

// Address adds a client's address and the networks the relay counts it in, as a log line might write each: an IPv4
// address dotted and in hex, and its /24; an IPv6 address as RFC 5952 writes it and written out, and its /64 and its
// /48, each as RFC 5952 writes the network's first address, as in 2001:db8:: for 2001:db8::1's, which starts the
// network written as a prefix (2001:db8::/64), and as its groups, written out and in hex. An IPv4 address mapped into
// IPv6 counts as the IPv4 address it maps.
func (n *Never) Address(name string, address netip.Addr) {
	address = address.Unmap().WithZone("")
	raw := address.AsSlice()
	if address.Is4() {
		n.add(name, address.String(), hex.EncodeToString(raw), fmt.Sprintf("%d.%d.%d.", raw[0], raw[1], raw[2]))
		return
	}
	forms := []string{address.String(), address.StringExpanded()}
	for _, groups := range []int{4, 3} { // the /64, then the /48
		short, long := make([]string, groups), make([]string, groups)
		for index := range groups {
			group := uint16(raw[2*index])<<8 | uint16(raw[2*index+1])
			short[index], long[index] = fmt.Sprintf("%x", group), fmt.Sprintf("%04x", group)
		}
		network := netip.PrefixFrom(address, 16*groups).Masked().Addr()
		forms = append(forms, network.String(), strings.Join(short, ":"), strings.Join(long, ":"),
			hex.EncodeToString(raw[:2*groups]))
	}
	n.add(name, forms...)
}

// Cell adds a geohash cell, and each coarser cell that holds it down to four characters.
func (n *Never) Cell(name, cell string) {
	var forms []string
	for length := len(cell); length >= coarsestCell; length-- {
		forms = append(forms, cell[:length])
	}
	if len(cell) < coarsestCell {
		forms = append(forms, cell)
	}
	n.add(name, forms...)
}

// Text adds what a person wrote, or asked for: whole, and each of its words of four or more letters or digits, in
// any case. A text of fewer than four characters, such as a reaction's "+", says nothing a log could give away, and
// adds nothing.
func (n *Never) Text(name, text string) {
	var forms []string
	if len([]rune(text)) >= shortestWord {
		forms = append(forms, text)
	}
	isSpace := func(r rune) bool { return !unicode.IsLetter(r) && !unicode.IsDigit(r) }
	for _, word := range strings.FieldsFunc(text, isSpace) {
		if len([]rune(word)) >= shortestWord {
			forms = append(forms, word)
		}
	}
	n.add(name, forms...)
}

// Tags adds the values of an event's tags, as Nostr writes them: each g tag's cell, as Cell does; each value of 64 hex
// digits, the key or the event a tag names, as Key does; a link, a value with "://", whole; and any other value as
// Text does. A tag's name is no value.
func (n *Never) Tags(name string, tags [][]string) {
	for _, tag := range tags {
		if len(tag) < 2 {
			continue
		}
		for index, value := range tag[1:] {
			switch {
			case index == 0 && tag[0] == "g":
				n.Cell(name, value)
			case isHexKey(value):
				n.Key(name, value)
			case strings.Contains(value, "://"):
				n.add(name, value)
			default:
				n.Text(name, value)
			}
		}
	}
}

// Event adds what an event carries: its ID, its signature and its author, as Key does; its tags' values, as Tags
// does; and its content, as Text does. Each is named by name and what it is, such as "the note's author".
func (n *Never) Event(name, id, signature, author string, tags [][]string, content string) {
	n.Key(name+"'s ID", id)
	n.Key(name+"'s signature", signature)
	n.Key(name+"'s author", author)
	n.Tags(name+"'s tags", tags)
	n.Text(name+"'s content", content)
}

// isHexKey reports whether value is 64 hex digits, in either case: a key, an event's ID or a hash.
func isHexKey(value string) bool {
	if len(value) != 64 {
		return false
	}
	_, err := hex.DecodeString(value)
	return err == nil
}

// add keeps the value name names in its forms, leaving out the empty ones.
func (n *Never) add(name string, forms ...string) {
	value := neverValue{name: name}
	for _, form := range forms {
		if form != "" {
			value.forms = append(value.forms, strings.ToLower(form))
		}
	}
	if len(value.forms) > 0 {
		n.values = append(n.values, value)
	}
}

// Check reports on t each line of log that holds one of the values, in any of its forms and in any case: once for
// each value it holds, naming the value and quoting the line.
func (n *Never) Check(t testing.TB, log string) {
	t.Helper()
	for line := range strings.Lines(log) {
		lower := strings.ToLower(line)
		for _, value := range n.values {
			for _, form := range value.forms {
				if strings.Contains(lower, form) {
					t.Errorf("a log line holds %s (%q): %q", value.name, form, strings.TrimSuffix(line, "\n"))
					break
				}
			}
		}
	}
}
