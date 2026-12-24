package instance

import (
	"io/fs"
	"strconv"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

// ApprovalProblem says why a deploy step may not run.
type ApprovalProblem string

// Error renders the problem.
func (p ApprovalProblem) Error() string {
	return string(p)
}

// Why a deploy step refuses to run.
const (
	// NotApproved is a deploy, not a dry run, with no approval reference.
	NotApproved ApprovalProblem = "not approved: give --approved and where the OK is written, or run with --dry-run"
	// BadApproval is a reference that doesn't say where an OK is written.
	BadApproval ApprovalProblem = `not an approval reference: a note's path and line ("notes/deploys.md:12"), ` +
		`or a date and the words ("2026-12-23 deploy the gate")`
)

// The layout of an approval's date.
const approvalDate = "2006-01-02"

// Approval says where the OK for a deploy is written: a note and its line, or the date and the words of the OK. It
// records the OK, which a deploy log and the operator's history then keep; it doesn't replace it. The zero Approval
// is a dry run's, given none.
type Approval struct {
	// Note is the path of the note the OK is written in, relative to the operator's repository, with slashes.
	Note string
	// Line is the note's line the OK is on, from 1.
	Line int
	// Date is the day the OK was given, as YYYY-MM-DD.
	Date string
	// Words are the words of the OK, on one line.
	Words string
}

// Authorize decides whether a deploy step may run, given the reference its --approved names, or "", and whether
// it's a dry run. A deploy needs a reference, and is refused with NotApproved without one; a dry run needs none. A
// reference that is given must be one, a note's path and line ("notes/deploys.md:12") or a date and the words
// ("2026-12-23 deploy the gate"), or either run is refused with BadApproval.
func Authorize(approved string, dryRun bool) (Approval, error) {
	if approved == "" {
		if dryRun {
			return Approval{}, nil
		}
		return Approval{}, NotApproved
	}
	if approval, ok := parseApproval(approved); ok {
		return approval, nil
	}
	return Approval{}, BadApproval
}

// String renders the reference as Authorize reads it, for a deploy log.
func (a Approval) String() string {
	if a.Note != "" {
		return a.Note + ":" + strconv.Itoa(a.Line)
	}
	if a.Date != "" {
		return a.Date + " " + a.Words
	}
	return ""
}

// parseApproval reads a reference: a date and the words, or else a note's path and line.
func parseApproval(text string) (Approval, bool) {
	if !utf8.ValidString(text) || strings.ContainsFunc(text, breaksALine) {
		return Approval{}, false
	}
	if date, words, found := strings.Cut(text, " "); found {
		if _, err := time.Parse(approvalDate, date); err == nil && strings.TrimSpace(words) != "" {
			return Approval{Date: date, Words: words}, true
		}
	}
	colon := strings.LastIndexByte(text, ':')
	if colon < 0 {
		return Approval{}, false
	}
	note, line := text[:colon], text[colon+1:]
	number, isWhole := wholeLine(line)
	if !isWhole || !isNotePath(note) {
		return Approval{}, false
	}
	return Approval{Note: note, Line: number}, true
}

// isNotePath reports whether text is a note's path in the operator's repository: a relative path, with slashes, that
// stays inside it. A deploy log records it and the relay never opens it, so it takes any name the repository's notes
// have, spaces, colons and any script included, unlike the paths config.IsRelativePath takes for files the relay
// reads. Control characters are refused before, with the rest of the reference.
func isNotePath(text string) bool {
	return text != "." && fs.ValidPath(text) && !strings.Contains(text, `\`)
}

// wholeLine reads a line number: digits, with no sign and no leading zero, from 1.
func wholeLine(text string) (int, bool) {
	if text == "" || text[0] < '1' || text[0] > '9' || strings.ContainsFunc(text, func(r rune) bool { return r < '0' || r > '9' }) {
		return 0, false
	}
	number, err := strconv.Atoi(text)
	return number, err == nil
}

// breaksALine reports whether a character could break a log's line or turn its text around: a control character,
// a line or paragraph separator, or a bidirectional control.
func breaksALine(r rune) bool {
	return unicode.IsControl(r) || unicode.In(r, unicode.Zl, unicode.Zp, unicode.Bidi_Control)
}
