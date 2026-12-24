package query

import (
	"fmt"
	"strconv"
	"strings"
)

// String gives the query's shape as counts, all a log may hold of a query: its sort, how many words, phrases, specs,
// statuses, cells, kinds, authors, IDs and tag values it holds, and whether it gives a price, a centre and a cursor,
// as in "query(sort=relevance words=2 phrases=1 ...)". It never holds a word, a value, a cell or an author: a sort
// that isn't one sort: names is "other".
func (q Query) String() string {
	cells := 0
	if q.Area != nil {
		cells = len(q.Area.Cells)
	}
	tags := 0
	for _, values := range q.Filter.Tags {
		tags += len(values)
	}
	sort := "other"
	if q.Sort.isKnown() {
		sort = string(q.Sort)
	}
	return counted("query", "sort="+sort,
		count{"words", len(q.Words)}, count{"phrases", len(q.Phrases)}, count{"specs", len(q.Specs)},
		count{"includes", len(q.Include)}, count{"cells", cells}, count{"kinds", len(q.Filter.Kinds)},
		count{"authors", len(q.Filter.Authors)}, count{"ids", len(q.Filter.IDs)}, count{"tags", tags},
		count{"price", given(q.Price != nil)}, count{"near", given(q.Near != nil)},
		count{"after", given(q.After != nil)})
}

// Format writes String's counts for every verb and flag, so fmt, and the logs that print with it, never show a
// query's words, cells or authors, except where fmt can't call it: in an unexported struct field, which fmt writes
// field by field. Log q.String() there instead, or hold the query in an exported field.
func (q Query) Format(state fmt.State, _ rune) {
	_, _ = state.Write([]byte(q.String()))
}

// MarshalText gives String's counts, so an encoder or a structured log that writes a query as text writes its counts
// alone. A query is never encoded to be read back: its filter is.
func (q Query) MarshalText() ([]byte, error) {
	return []byte(q.String()), nil
}

// String gives the area's shape as counts, as in "area(length=6 cells=9)": never its centre, radius or cells.
func (a Area) String() string {
	length := 0
	if len(a.Cells) > 0 {
		length = len(a.Cells[0])
	}
	return counted("area", "length="+strconv.Itoa(length), count{"cells", len(a.Cells)})
}

// Format writes String's counts for every verb and flag, with the query's limit: fmt can't call it on an area in an
// unexported struct field.
func (a Area) Format(state fmt.State, _ rune) {
	_, _ = state.Write([]byte(a.String()))
}

// MarshalText gives String's counts.
func (a Area) MarshalText() ([]byte, error) {
	return []byte(a.String()), nil
}

// count is one part's name and how many of it a value holds.
type count struct {
	name  string
	value int
}

// counted writes a name, then in brackets its first part and each count, as name=value.
func counted(name, first string, counts ...count) string {
	var text strings.Builder
	text.WriteString(name + "(" + first)
	for _, part := range counts {
		text.WriteString(" " + part.name + "=" + strconv.Itoa(part.value))
	}
	text.WriteString(")")
	return text.String()
}

// given counts whether a part is given: 1 or 0.
func given(isGiven bool) int {
	if isGiven {
		return 1
	}
	return 0
}
