package intake

import (
	"crypto/sha256"
	"encoding/hex"
	"strconv"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
)

// Acknowledgement is what the operator tells a reporter as soon as their report has a case (SR6): that it's
// acknowledged, under the case's ticket number, when the operator promises to decide it by, and the digest of the
// report as intake recorded it, which the reporter's device checks against its own copy. The program sends it at
// once, as a ticket update from the operator's key, gift-wrapped to To, and then moves the case to acknowledged,
// before it runs a hold.
type Acknowledgement struct {
	// To is the key the report came from, as 64 lowercase hex digits: the reporter's own, or one their device made
	// for that report alone and follows for the answer.
	To string
	// Number is the case's ticket number.
	Number cases.TicketNumber
	// Due is when the operator promises to decide the case by: its due resolution (cases.Due), as its clock set it
	// when it opened; the zero time for no promise.
	Due time.Time
	// Digest is the report's record digest (Report.RecordDigest).
	Digest string
}

// acknowledgementOf is the acknowledgement of report, whose case is c.
func acknowledgementOf(report Report, c cases.Case) Acknowledgement {
	return Acknowledgement{To: report.From, Number: cases.TicketNumberOf(c.ID), Due: c.Due.Resolve,
		Digest: report.RecordDigest()}
}

// RecordDigest is the digest of the report as the operator recorded it, as the kits work it out from the report the
// reporter's device filed: SHA-256 over the report's canonical record, as 64 lowercase hex digits. The record is one
// JSON object, written as RFC 8785 writes JSON (its keys in order, no space, and a string's quote, backslash and
// control characters escaped, and nothing else):
//
//	{"answers":{"contact":…,"isOnBehalf":true,"links":[…]},"creationDate":…,"details":…,"evidenceCount":…,
//	 "id":…,"reasonID":…,"subjectKind":…,"v":1}
//
// v is the record's format, 1; subjectKind is the kind of the subject, and none of its identifiers; creationDate is
// when the report was made, in whole seconds since 1970, kept from 0 to 2^53 − 1; contact is left out when the report
// gives none, and isOnBehalf unless it's true, and details and links are there even when they're empty; and of the
// evidence, only how many pieces there are. Text is written as the report gives it, never normalised.
//
// The digest stands for the reporter's own words, so it's personal data: never log it.
func (r Report) RecordDigest() string {
	sum := sha256.Sum256(r.record())
	return hex.EncodeToString(sum[:])
}

// record is the report's canonical record, which RecordDigest is worked out over.
func (r Report) record() []byte {
	record := make([]byte, 0, 256+len(r.Details))
	record = append(record, `{"answers":{`...)
	if r.Contact != "" {
		record = appendText(append(record, `"contact":`...), r.Contact)
		record = append(record, ',')
	}
	if r.OnBehalf {
		record = append(record, `"isOnBehalf":true,`...)
	}
	record = append(record, `"links":[`...)
	for index, link := range r.Links {
		if index > 0 {
			record = append(record, ',')
		}
		record = appendText(record, link)
	}
	record = append(record, `]},"creationDate":`...)
	record = strconv.AppendInt(record, wholeSeconds(r.Created), 10)
	record = appendText(append(record, `,"details":`...), r.Details)
	record = append(record, `,"evidenceCount":`...)
	record = strconv.AppendInt(record, int64(len(r.Evidence)), 10)
	record = appendText(append(record, `,"id":`...), r.ID)
	record = appendText(append(record, `,"reasonID":`...), r.Reason)
	record = appendText(append(record, `,"subjectKind":`...), string(r.Subject.Kind))
	return append(record, `,"v":1}`...)
}

// largestExactSecond is 2^53 − 1, the latest second a JSON number holds exactly, as a record's date may give.
const largestExactSecond = 1<<53 - 1

// wholeSeconds is t in whole seconds since 1970, kept from 0 to 2^53 − 1, as a record gives a date.
func wholeSeconds(t time.Time) int64 {
	return min(max(t.Unix(), 0), largestExactSecond)
}

// appendText appends text to written as a JSON string, as RFC 8785 writes one: the quote and the backslash escaped,
// and the control characters, \b, \t, \n, \f and \r as those, the others as \u00 and two lowercase hex digits; every
// other byte as it is, so <, >, &, U+2028 and U+2029 too, which encoding/json would escape.
func appendText(written []byte, text string) []byte {
	const digits = "0123456789abcdef"
	written = append(written, '"')
	for _, c := range []byte(text) {
		switch c {
		case '"', '\\':
			written = append(written, '\\', c)
		case '\b':
			written = append(written, `\b`...)
		case '\t':
			written = append(written, `\t`...)
		case '\n':
			written = append(written, `\n`...)
		case '\f':
			written = append(written, `\f`...)
		case '\r':
			written = append(written, `\r`...)
		default:
			if c < 0x20 {
				written = append(written, '\\', 'u', '0', '0', digits[c>>4], digits[c&0xf])
			} else {
				written = append(written, c)
			}
		}
	}
	return append(written, '"')
}
