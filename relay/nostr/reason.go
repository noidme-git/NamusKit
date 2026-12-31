package nostr

import (
	"strconv"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

// Code is the word a relay starts a refusal's text with, before a colon, so that a client knows what to do without
// reading the rest: the machine-readable prefix NIP-01 gives the text of OK and CLOSED messages, with NIP-42's
// auth-required, and the two that relays commonly write beside them for an event they'll never take, replaced and
// deleted.
type Code string

// The codes NIP-01 and NIP-42 give, then the two relays commonly write beside them.
const (
	// CodeDuplicate is an event the relay already has. It comes with an acceptance: the event is there, and its
	// sender is done.
	CodeDuplicate Code = "duplicate"
	// CodeProofOfWork is an event with less proof of work (NIP-13) than the relay asks for.
	CodeProofOfWork Code = "pow"
	// CodeBlocked is an author or a client the relay refuses.
	CodeBlocked Code = "blocked"
	// CodeRateLimited is too many events or requests too fast: the sender tries again later, after the reason's
	// Retry when it gives one.
	CodeRateLimited Code = "rate-limited"
	// CodeInvalid is an event or a request that breaks the protocol, or the relay's rules for its shape.
	CodeInvalid Code = "invalid"
	// CodeRestricted is what the relay's policy doesn't allow, whoever asks; and an event it holds for review.
	CodeRestricted Code = "restricted"
	// CodeMuted is an ephemeral event no one was listening to, which the relay ignored: NIP-01 gives it with OK
	// false, so the relay neither keeps the event nor passes it on.
	CodeMuted Code = "mute"
	// CodeError is a relay that failed.
	CodeError Code = "error"
	// CodeCredentialRequired is a relay that wants a credential on the connection first (NIP-42's AUTH).
	CodeCredentialRequired Code = "auth-required"
	// CodeUnsupported is a request for what the relay doesn't support, such as a filter with a key it doesn't know.
	CodeUnsupported Code = "unsupported"
	// CodeReplaced is an event of a replaceable or addressable kind (NIP-01) whose newer version the relay keeps, so
	// it never takes this one.
	CodeReplaced Code = "replaced"
	// CodeDeleted is an event its author asked relays to delete (NIP-09), so the relay never takes it again.
	CodeDeleted Code = "deleted"
)

// isKnown reports whether the code is one Code names, as it's written.
func (c Code) isKnown() bool {
	switch c {
	case CodeDuplicate, CodeProofOfWork, CodeBlocked, CodeRateLimited, CodeInvalid, CodeRestricted, CodeMuted,
		CodeError, CodeCredentialRequired, CodeUnsupported, CodeReplaced, CodeDeleted:
		return true
	}
	return false
}

// Reason is why a relay refuses an event or closes a request, as the text of its OK or CLOSED message: a code, the
// words a person reads, and after them, in brackets, the rule that refused, the field that rule read, and how long
// to wait before trying again. Its text is
//
//	code ": " words [ " [" rule [ "@" field ] [ " retry=" seconds ] "]" ]
//
// where a rule is lowercase letters, digits, "." and "-"; a field, a tag's name or "content", is lowercase letters,
// digits, "_" and "-"; and seconds are a whole number from 1 to 2^31 − 1, with no leading zero. A field and a retry
// come only after a rule, the one place a client reads them. A reason with no rule has no brackets: its text is the
// code and the words alone, as relays have always written them.
//
// The words come from the relay's configuration, and never repeat what the event holds. A client maps the rule to
// words of its own, in its user's language, and the field to the part of its form, and shows the relay's words only
// for a rule it doesn't know. An event the relay holds for review, neither accepting nor refusing it yet, has the
// code restricted and a rule in the hold family, as in "restricted: held for review [hold.new-key]"; its sender
// doesn't send it again.
type Reason struct {
	// Code is what kind of refusal it is.
	Code Code
	// Words are what a person reads: one line, with no control characters.
	Words string
	// Rule names the rule that refused, such as "content.phone"; empty for none.
	Rule string
	// Field names what the rule read: a tag's name, or "content". It's empty for none, and always when Rule is.
	Field string
	// Retry is how long the relay asks the sender to wait before it tries again; 0 for no word on it, and always when
	// Rule is empty. The text gives it in whole seconds, rounded up, so a wait under a second never reads as none.
	Retry time.Duration
}

// mostRetrySeconds is the longest retry a reason gives, 2^31 − 1 seconds: the largest number every client's integer
// holds.
const mostRetrySeconds = 1<<31 - 1

// ParseReason reads text as a reason: a code Code names, exactly as it's written; a colon and one space; the words,
// which aren't empty, and are valid UTF-8 with no control character and no line or paragraph separator; and, when the
// text ends with one, a space and the brackets with a rule, and its field and retry if it has them, as Reason writes
// them. Brackets that don't hold those, such as "[0]" in "tag [0] is empty", are words. It returns NotAReason for any
// other text.
func ParseReason(text string) (Reason, error) {
	codeText, rest, found := strings.Cut(text, ": ")
	code := Code(codeText)
	if !found || !code.isKnown() || !isLine(rest) {
		return Reason{}, NotAReason
	}
	reason := Reason{Code: code, Words: rest}
	if at := strings.LastIndex(rest, " ["); at >= 0 && strings.HasSuffix(rest, "]") {
		if parsed, isReference := parseReference(rest[at+2 : len(rest)-1]); isReference {
			parsed.Code, parsed.Words = code, rest[:at]
			reason = parsed
		}
	}
	if reason.Words == "" {
		return Reason{}, NotAReason
	}
	return reason, nil
}

// String is the reason's text, as Reason writes it. A field or a retry with no rule, and a retry below 0, aren't
// written: Validate refuses them.
func (r Reason) String() string {
	text := string(r.Code) + ": " + r.Words
	if r.Rule == "" {
		return text
	}
	text += " [" + r.Rule
	if r.Field != "" {
		text += "@" + r.Field
	}
	if seconds := retrySeconds(r.Retry); seconds > 0 {
		text += " retry=" + strconv.FormatInt(seconds, 10)
	}
	return text + "]"
}

// Validate returns NotAReason unless ParseReason reads the reason's text back as the reason, its Retry rounded up to
// whole seconds: so its code is one Code names; its words aren't empty, are one line, and don't end as brackets with a
// rule do when it has no rule; its rule and field are written as Reason says; it has no field and no retry without a
// rule; and its Retry is from 0 to 2^31 − 1 seconds. A relay validates the words and rules its configuration gives
// when it loads it, so a refusal it sends is always one a client reads.
func (r Reason) Validate() error {
	if r.Retry < 0 {
		return NotAReason
	}
	want := r
	want.Retry = time.Duration(retrySeconds(r.Retry)) * time.Second
	if parsed, err := ParseReason(r.String()); err != nil || parsed != want {
		return NotAReason
	}
	return nil
}

// parseReference reads what a reason's brackets hold: a rule with an optional field and retry. It returns false for
// anything else, a retry with no rule included.
func parseReference(text string) (Reason, bool) {
	rule, retryText, hasRetry := strings.Cut(text, " retry=")
	rule, field, hasField := strings.Cut(rule, "@")
	reference := Reason{Rule: rule, Field: field}
	if !isRuleName(rule) || hasField && !isFieldName(field) {
		return Reason{}, false
	}
	if hasRetry {
		retry, valid := parseRetry(retryText)
		if !valid {
			return Reason{}, false
		}
		reference.Retry = retry
	}
	return reference, true
}

// parseRetry reads a retry's seconds: a whole number from 1 to 2^31 − 1, in decimal with no sign and no leading zero.
func parseRetry(text string) (time.Duration, bool) {
	seconds, valid := parseDecimal(text, mostRetrySeconds)
	return time.Duration(seconds) * time.Second, valid && seconds > 0
}

// retrySeconds is a retry in whole seconds, rounded up; 0 for none.
func retrySeconds(retry time.Duration) int64 {
	if retry <= 0 {
		return 0
	}
	seconds := int64(retry / time.Second)
	if retry%time.Second != 0 {
		seconds++
	}
	return seconds
}

// isRuleName reports whether text names a rule: one or more lowercase letters, digits, "." and "-".
func isRuleName(text string) bool {
	return text != "" && strings.Trim(text, "abcdefghijklmnopqrstuvwxyz0123456789.-") == ""
}

// isFieldName reports whether text names a field: one or more lowercase letters, digits, "_" and "-".
func isFieldName(text string) bool {
	return text != "" && strings.Trim(text, "abcdefghijklmnopqrstuvwxyz0123456789_-") == ""
}

// isLine reports whether text is one line a person reads: valid UTF-8, with no control character and no line or
// paragraph separator.
func isLine(text string) bool {
	return utf8.ValidString(text) && !strings.ContainsFunc(text, func(r rune) bool {
		return unicode.IsControl(r) || r == '\u2028' || r == '\u2029'
	})
}
