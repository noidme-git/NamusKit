package detect

import (
	"cmp"
	"slices"
	"strings"

	"github.com/noidme-git/NamusKit/relay/fold"
)

// Screen is a text screen read from its document: its detectors and the lists they read, checked and made ready. It
// holds no state that a screening changes, so goroutines may share one.
type Screen struct {
	detectors              []detector
	maxLength, maxFindings int
}

// detector is one of a screen's detectors made ready: its ID, and what finds its spans.
type detector struct {
	id      string
	matcher matcher
}

// matcher finds a detector's spans in a text, each with its class, reading the text from left to right.
type matcher interface {
	spans(t *text) []span
}

// Field is one text a screen reads, such as an event's title or its description, with the name its findings carry.
type Field struct {
	// Name names the field, such as "title"; the screen only gives it back in each finding.
	Name string
	// Text is the field's text, as it was written.
	Text string
}

// Finding is something a detector found: which detector, its class, and where it is.
type Finding struct {
	// Detector is the ID of the detector that found it.
	Detector string
	// Class is what it is, as its detector or the list entry that found it names it, such as "contact".
	Class string
	// Field is the name of the field it's in.
	Field string
	// Span is where it is in its field's text, in UTF-8 bytes: from the start of the character it starts in to the
	// end of the character it ends in.
	Span fold.Range
}

// Keep says which findings a screening keeps: those of a class in a field it reports true for, such as only the classes
// a caller acts on in each field. A finding it doesn't keep is neither given nor counted toward maxFindings, so those a
// caller passes over don't crowd out those it acts on. A nil Keep keeps every finding.
type Keep func(class, field string) bool

// Screening is what a screen found in some fields: the findings it keeps, and whether it read the fields whole.
type Screening struct {
	// Findings are the findings it keeps, in the order Find or FindJoined gives them: at most maxFindings.
	Findings []Finding
	// Whole reports that it read every character of the fields and gives every finding it keeps in them: no field went
	// on past maxLength characters, and there were no more than maxFindings to keep. What a screening that isn't whole
	// left unread or out may be anything, so a caller that acts on what a screen finds can't take it for clean.
	Whole bool
}

// Read reads a screen from its document, in the kit's text screen format: one strict JSON document, every key checked
// and every value the format's. A document that breaks the format is refused with a *DocumentError: the first problem
// the kit's own reader finds, at its JSON Pointer.
func Read(document []byte) (*Screen, error) {
	doc, refusal := readDocument(document)
	if refusal != nil {
		return nil, refusal
	}
	screen, refusal := check(doc)
	if refusal != nil {
		return nil, refusal
	}
	return screen, nil
}

// Find gives what the screen's detectors find in fields, each field read alone, up to its first maxLength
// characters: the findings keep keeps, field by field, and in a field in the order they start; those that start at one
// place come in the order of their detectors, then the shorter first, then by class. A detector gives one finding for
// each class and place, however many of its entries match there, and different detectors may find the same text. At
// most maxFindings are given in all, the first in that order. The screening is whole when no field went on past
// maxLength characters and there were no more than maxFindings findings to keep; it reads on past the cap only to
// learn that.
//
// Its work grows linearly with the characters it reads, which maxLength bounds for each field, however a text is
// made: no detector backtracks.
func (s *Screen) Find(keep Keep, fields ...Field) Screening {
	screened, _ := s.find(keep, fields)
	return screened
}

// find is Find, and the steps it took (see text's steps).
func (s *Screen) find(keep Keep, fields []Field) (Screening, int) {
	screened := Screening{Whole: true}
	steps := 0
	for _, field := range fields {
		t := readText(field.Text, s.maxLength)
		if t.cut {
			screened.Whole = false
		}
		for _, f := range s.found(t) {
			if !keep.keeps(f.class, field.Name) {
				continue
			}
			if len(screened.Findings) == s.maxFindings {
				screened.Whole = false
				break
			}
			screened.Findings = append(screened.Findings, Finding{
				Detector: s.detectors[f.detector].id, Class: f.class, Field: field.Name, Span: t.source(f.start, f.end),
			})
		}
		steps += t.steps
		if !screened.Whole && len(screened.Findings) == s.maxFindings {
			break // it gives no more, and has left something out already
		}
	}
	return screened, steps
}

// FindJoined gives what the screen's detectors find in fields read as one text, each field after a line break, so
// what a person splits between fields, such as a number half in a title and half in a description, is found: the
// findings keep keeps. Each field is cut to its first maxLength characters first, and a field with no text adds no
// line break. The findings come in the order they start in the joined text, those that start at one place as Find
// orders them. A finding that runs across fields is given as one finding in each field it covers where keep keeps it,
// each with the span of its part there, all its parts in the fields' order before the next finding, so a part in a
// later field can come before a finding in an earlier one. At most maxFindings are given in all, the first in that
// order. The screening is whole when no field went on past maxLength characters and there were no more than
// maxFindings findings to keep.
//
// Its work grows linearly with the characters it reads, as Find's does.
func (s *Screen) FindJoined(keep Keep, fields ...Field) Screening {
	screened, _ := s.findJoined(keep, fields)
	return screened
}

// findJoined is FindJoined, and the steps it took: a step for each character of a field it cuts, and those of
// reading the joined text (see text's steps).
func (s *Screen) findJoined(keep Keep, fields []Field) (Screening, int) {
	// place is where a field's text is in the joined text, in UTF-8 bytes.
	type place struct {
		name       string
		start, end int
	}
	screened := Screening{Whole: true}
	var joined strings.Builder
	var places []place
	steps := 0
	for _, field := range fields {
		pieces := fold.Pieces(field.Text, s.maxLength)
		steps += len(pieces)
		if len(pieces) == 0 {
			continue
		}
		cut := field.Text[:pieces[len(pieces)-1].Source.End]
		if len(cut) < len(field.Text) {
			screened.Whole = false
		}
		if len(places) > 0 {
			joined.WriteByte('\n')
		}
		places = append(places, place{name: field.Name, start: joined.Len(), end: joined.Len() + len(cut)})
		joined.WriteString(cut)
	}
	all := joined.String()
	t := readText(all, len(all))
	for _, f := range s.found(t) {
		source := t.source(f.start, f.end)
		for _, p := range places {
			start, end := max(source.Start, p.start), min(source.End, p.end)
			if start >= end || !keep.keeps(f.class, p.name) {
				continue
			}
			if len(screened.Findings) == s.maxFindings {
				screened.Whole = false
				return screened, steps + t.steps
			}
			screened.Findings = append(screened.Findings, Finding{
				Detector: s.detectors[f.detector].id, Class: f.class, Field: p.name,
				Span: fold.Range{Start: start - p.start, End: end - p.start},
			})
		}
	}
	return screened, steps + t.steps
}

// keeps reports whether k keeps a finding of class in field: every finding when k is nil.
func (k Keep) keeps(class, field string) bool {
	return k == nil || k(class, field)
}

// found is a span and the index of the detector that found it.
type found struct {
	span
	detector int
}

// found gives what the detectors find in t, in the screen's order, each detector's span once.
func (s *Screen) found(t *text) []found {
	var all []found
	for index, d := range s.detectors {
		spans := d.matcher.spans(t)
		t.foundSpans(len(spans))
		for _, sp := range spans {
			all = append(all, found{span: sp, detector: index})
		}
	}
	slices.SortFunc(all, func(a, b found) int {
		return cmp.Or(cmp.Compare(a.start, b.start), cmp.Compare(a.detector, b.detector), cmp.Compare(a.end, b.end),
			strings.Compare(a.class, b.class))
	})
	kept := all[:0]
	for _, f := range all {
		if len(kept) > 0 && kept[len(kept)-1] == f {
			continue
		}
		kept = append(kept, f)
	}
	return kept
}
