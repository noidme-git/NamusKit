// Package counts keeps a program's counts and writes them as one log line an hour: how many events it took, refused
// or held, how many queries it answered, and so on. A line holds the program's label, its length in seconds, at
// least an hour, and each counter's name and number, and nothing else. The names are fixed when the counts are
// made, each a word of lower-case letters and digits, so no key, address, query or event's text can reach a line; and
// an hour is the shortest window, so a line can't tell when one person acted.
//
//	c, err := counts.New("policy", []string{"accepted", "refused.kinds", "held"}, nil,
//		func(line string) { logger.Print(line) })
//	go c.Run(ctx)
//	c.Add("accepted", 1)
//
// writes, each hour, a line such as "policy seconds=3600 accepted=12 refused.kinds=3 held=0".
//
// Level: organism.
package counts

import (
	"context"
	"strconv"
	"strings"
	"sync/atomic"
	"time"
)

// Error is a refusal of New's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrName is a label or name that isn't a word: lower-case ASCII letters and digits, starting with a letter,
	// joined by single dots, hyphens or underscores, at most MaxName characters, and not "seconds", which the line
	// gives its length by.
	ErrName Error = "counts: a label or name that isn't a word"
	// ErrTwice is a name given twice.
	ErrTwice Error = "counts: a name given twice"
	// ErrNames is no names, or more than MaxNames.
	ErrNames Error = "counts: no names, or too many"
	// ErrWriter is counts with nowhere to write their lines.
	ErrWriter Error = "counts: no writer"
)

const (
	// MaxName is the longest label or name, in characters: short of a key's 64 hex digits and an npub's 63.
	MaxName = 48
	// MaxNames is the most counters one Counts keeps, so its line stays one line.
	MaxNames = 64
)

// hour is the shortest window a line covers.
const hour = time.Hour

// lengthName is the name the line gives its length in seconds by; no counter takes it.
const lengthName = "seconds"

// Clock is the time the counts' hours are measured on.
type Clock interface {
	// Now is the clock's time.
	Now() time.Time
	// After returns a channel that receives the clock's time once d has passed.
	After(d time.Duration) <-chan time.Time
}

// systemClock is the computer's own clock.
type systemClock struct{}

func (systemClock) Now() time.Time                         { return time.Now() }
func (systemClock) After(d time.Duration) <-chan time.Time { return time.After(d) }

// Counts are a program's named counters, written as one line an hour. Several goroutines may add to them at once.
//
// Bound: fixed, the names New is given.
type Counts struct {
	label  string
	names  []string
	index  map[string]int
	values []atomic.Int64
	clock  Clock
	write  func(line string)
}

// New makes counts with a label, the line's first word, such as the program's name, and the names of its counters,
// in the order the line gives them. A nil clock is the system's. write takes each line; it may be a logger's Print.
// New refuses a label or name that isn't a word (ErrName), a name given twice (ErrTwice), no names or more than
// MaxNames (ErrNames), and no writer (ErrWriter).
func New(label string, names []string, clock Clock, write func(line string)) (*Counts, error) {
	if !isWord(label) {
		return nil, ErrName
	}
	if len(names) == 0 || len(names) > MaxNames {
		return nil, ErrNames
	}
	index := make(map[string]int, len(names))
	for position, name := range names {
		if !IsName(name) {
			return nil, ErrName
		}
		if _, given := index[name]; given {
			return nil, ErrTwice
		}
		index[name] = position
	}
	if write == nil {
		return nil, ErrWriter
	}
	if clock == nil {
		clock = systemClock{}
	}
	return &Counts{
		label:  label,
		names:  append([]string(nil), names...),
		index:  index,
		values: make([]atomic.Int64, len(names)),
		clock:  clock,
		write:  write,
	}, nil
}

// Add adds n to the counter of that name, for the hour's line. It panics on a name New wasn't given and on n below
// zero: those are the program's own mistakes, and counting under a name made as the program runs would let text into
// the line.
func (c *Counts) Add(name string, n int) {
	position, given := c.index[name]
	if !given {
		panic("counts: Add of a name New wasn't given")
	}
	if n < 0 {
		panic("counts: Add of a count below zero")
	}
	c.values[position].Add(int64(n))
}

// Run writes a line an hour after it starts, and then an hour after each line it takes, with each counter's count
// since the last line, and starts each counter again from zero; until ctx ends. Each line starts where the last one
// was taken and gives its real length, so when the counts wake late, as after a stopped process, the line covers
// all the time they missed, and a write that blocks folds into the next line: no line covers less than an hour, so
// none can tell when one person acted. The part hour it ends in isn't written, for the same reason. Run once for
// each Counts.
func (c *Counts) Run(ctx context.Context) {
	last := c.clock.Now()
	next := last.Add(hour)
	for {
		select {
		case <-ctx.Done():
			return
		case <-c.clock.After(next.Sub(c.clock.Now())):
			now := c.clock.Now()
			line := c.take(now.Sub(last))
			last, next = now, now.Add(hour)
			c.write(line)
		}
	}
}

// take renders the line for the time since the last one, elapsed, and starts each counter again from zero.
func (c *Counts) take(elapsed time.Duration) string {
	var line strings.Builder
	line.WriteString(c.label)
	line.WriteString(" " + lengthName + "=" + strconv.FormatInt(int64(elapsed/time.Second), 10))
	for position, name := range c.names {
		line.WriteString(" " + name + "=" + strconv.FormatInt(c.values[position].Swap(0), 10))
	}
	return line.String()
}

// IsName reports whether New takes text as a counter's name: a word, as ErrName says, and not "seconds". A program
// that makes its names, such as one for each of its rules, checks each with it, so it counts under another name those
// New would refuse.
func IsName(text string) bool {
	return isWord(text) && text != lengthName
}

// isWord reports whether text is a word a line may hold: lower-case ASCII letters and digits, starting with a letter,
// joined by single dots, hyphens or underscores, at most MaxName characters.
func isWord(text string) bool {
	if text == "" || len(text) > MaxName || text[0] < 'a' || text[0] > 'z' {
		return false
	}
	joined := false
	for index := range len(text) {
		switch b := text[index]; {
		case b >= 'a' && b <= 'z', b >= '0' && b <= '9':
			joined = false
		case (b == '.' || b == '-' || b == '_') && !joined && index < len(text)-1:
			joined = true
		default:
			return false
		}
	}
	return true
}
