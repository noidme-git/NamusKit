package nostr_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// Every code NIP-01 and NIP-42 give a relay's OK and CLOSED messages, as each starts the message.
func TestReasonCodesAreNIP01sAndNIP42s(t *testing.T) {
	tests := []struct {
		code nostr.Code
		text string
	}{
		{nostr.CodeDuplicate, "duplicate: already have this event"},
		{nostr.CodeProofOfWork, "pow: difficulty 25>=24"},
		{nostr.CodeBlocked, "blocked: you are banned from posting here"},
		{nostr.CodeRateLimited, "rate-limited: slow down there"},
		{nostr.CodeInvalid, "invalid: event creation date is too far off from the current time"},
		{nostr.CodeRestricted, "restricted: not allowed to write."},
		{nostr.CodeMuted, "mute: no one was listening to your ephemeral event"},
		{nostr.CodeError, "error: could not connect to the database"},
		{nostr.CodeCredentialRequired, "auth-required: we only accept events from registered users"},
		{nostr.CodeUnsupported, "unsupported: filter contains unknown elements"},
	}
	for _, test := range tests {
		t.Run(string(test.code), func(t *testing.T) {
			reason, err := nostr.ParseReason(test.text)
			if err != nil {
				t.Fatalf("ParseReason: %v", err)
			}
			if reason.Code != test.code {
				t.Errorf("Code: got %q, want %q", reason.Code, test.code)
			}
			if got := reason.String(); got != test.text {
				t.Errorf("String: got %q, want %q", got, test.text)
			}
		})
	}
}

// A reason reads as its parts and renders back byte for byte: one without brackets as relays have always written
// them, and one with a rule, a field and a retry as section 5.1's grammar writes them.
func TestReasonRoundTrips(t *testing.T) {
	tests := []struct {
		name string
		text string
		want nostr.Reason
	}{
		{"no brackets", "invalid: bad created_at",
			nostr.Reason{Code: nostr.CodeInvalid, Words: "bad created_at"}},
		{"words with digits, a comma and an apostrophe", "error: the relay's policy failed, 2 times",
			nostr.Reason{Code: nostr.CodeError, Words: "the relay's policy failed, 2 times"}},
		{"words with a colon", "blocked: kind 4: not accepted here",
			nostr.Reason{Code: nostr.CodeBlocked, Words: "kind 4: not accepted here"}},
		{"words that aren't ASCII", "invalid: यह विज्ञापन मान्य नहीं है",
			nostr.Reason{Code: nostr.CodeInvalid, Words: "यह विज्ञापन मान्य नहीं है"}},
		{"a rule", "invalid: a deletion needs a target [deletion.target]",
			nostr.Reason{Code: nostr.CodeInvalid, Words: "a deletion needs a target", Rule: "deletion.target"}},
		{"a rule and a field", "invalid: a phone number isn't allowed here [content.phone@content]",
			nostr.Reason{Code: nostr.CodeInvalid, Words: "a phone number isn't allowed here", Rule: "content.phone",
				Field: "content"}},
		{"the date window's rule, to make the event again", "invalid: created_at is too old [dates.past@created_at]",
			nostr.Reason{Code: nostr.CodeInvalid, Words: "created_at is too old", Rule: "dates.past",
				Field: "created_at"}},
		{"a rule and a retry", "rate-limited: slow down [rate.network retry=30]",
			nostr.Reason{Code: nostr.CodeRateLimited, Words: "slow down", Rule: "rate.network",
				Retry: 30 * time.Second}},
		{"a rule, a field and a retry", "rate-limited: one edit a day [quota.edits@d retry=86400]",
			nostr.Reason{Code: nostr.CodeRateLimited, Words: "one edit a day", Rule: "quota.edits", Field: "d",
				Retry: 24 * time.Hour}},
		{"held for review", "restricted: held for review [hold.new-key]",
			nostr.Reason{Code: nostr.CodeRestricted, Words: "held for review", Rule: "hold.new-key"}},
		{"brackets inside the words", "invalid: tag [0] is empty",
			nostr.Reason{Code: nostr.CodeInvalid, Words: "tag [0] is empty"}},
		{"a closing bracket that names no rule", "invalid: bad tag [Tag]",
			nostr.Reason{Code: nostr.CodeInvalid, Words: "bad tag [Tag]"}},
		{"a retry of 0, which is no retry", "invalid: x [retry=0]",
			nostr.Reason{Code: nostr.CodeInvalid, Words: "x [retry=0]"}},
		{"a field with no rule", "invalid: x [@content]",
			nostr.Reason{Code: nostr.CodeInvalid, Words: "x [@content]"}},
		{"a retry with no rule, which a client reads as words too", "rate-limited: slow down [retry=5]",
			nostr.Reason{Code: nostr.CodeRateLimited, Words: "slow down [retry=5]"}},
		{"an opening bracket in the words, then a rule", "invalid: see [x [rule.a]",
			nostr.Reason{Code: nostr.CodeInvalid, Words: "see [x", Rule: "rule.a"}},
		{"a bracket with no space before it", "invalid: x[rule.a]",
			nostr.Reason{Code: nostr.CodeInvalid, Words: "x[rule.a]"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseReason", []byte(test.text))
			got, err := nostr.ParseReason(test.text)
			if err != nil {
				t.Fatalf("ParseReason: %v", err)
			}
			if got != test.want {
				t.Errorf("ParseReason: got %+v, want %+v", got, test.want)
			}
			if rendered := got.String(); rendered != test.text {
				t.Errorf("String: got %q, want %q", rendered, test.text)
			}
			if err := got.Validate(); err != nil {
				t.Errorf("Validate: %v", err)
			}
		})
	}
}

// Text that isn't a reason, as section 5.1 writes one, is refused.
func TestParseReasonRefuses(t *testing.T) {
	tests := []struct{ name, text string }{
		{"nothing", ""},
		{"no colon", "invalid"},
		{"no space after the colon", "invalid:bad"},
		{"no words", "invalid: "},
		{"no words before a rule", "invalid:  [rule.a]"},
		{"a code in capitals", "Invalid: bad"},
		{"a code no NIP gives", "denied: bad"},
		{"a space before the colon", "invalid : bad"},
		{"a line break", "invalid: bad\nworse"},
		{"a tab", "invalid: bad\tworse"},
		{"a delete", "invalid: bad\x7f"},
		{"bytes that aren't UTF-8", "invalid: bad \xff"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseReason", []byte(test.text))
			if got, err := nostr.ParseReason(test.text); err != nostr.NotAReason {
				t.Errorf("ParseReason: got %+v, %v; want NotAReason", got, err)
			}
		})
	}
}

// A retry renders in whole seconds, rounded up, so a wait shorter than a second never reads as none; and only after a
// rule, the one place a client reads it.
func TestReasonRendersRetryInWholeSecondsRoundedUp(t *testing.T) {
	noRule := nostr.Reason{Code: nostr.CodeRateLimited, Words: "slow down", Retry: 5 * time.Second}
	if got, want := noRule.String(), "rate-limited: slow down"; got != want {
		t.Errorf("a retry with no rule: got %q, want %q", got, want)
	}
	tests := []struct {
		retry time.Duration
		want  string
	}{
		{0, "rate-limited: slow down [rate.network]"},
		{time.Millisecond, "rate-limited: slow down [rate.network retry=1]"},
		{1500 * time.Millisecond, "rate-limited: slow down [rate.network retry=2]"},
		{2 * time.Second, "rate-limited: slow down [rate.network retry=2]"},
	}
	for _, test := range tests {
		reason := nostr.Reason{Code: nostr.CodeRateLimited, Words: "slow down", Rule: "rate.network",
			Retry: test.retry}
		if got := reason.String(); got != test.want {
			t.Errorf("Retry %v: got %q, want %q", test.retry, got, test.want)
		}
	}
}

// Validate refuses a reason String can't render as section 5.1 writes one, so a profile's words and rules are
// checked when it loads, not when a refusal is sent.
func TestReasonValidate(t *testing.T) {
	valid := nostr.Reason{Code: nostr.CodeInvalid, Words: "bad tag", Rule: "tags.shape", Field: "t",
		Retry: 1500 * time.Millisecond}
	if err := valid.Validate(); err != nil {
		t.Fatalf("Validate: %v", err)
	}
	change := func(edit func(*nostr.Reason)) nostr.Reason {
		reason := valid
		edit(&reason)
		return reason
	}
	tests := []struct {
		name   string
		reason nostr.Reason
	}{
		{"no code", change(func(r *nostr.Reason) { r.Code = "" })},
		{"a code no NIP gives", change(func(r *nostr.Reason) { r.Code = "denied" })},
		{"a code in capitals", change(func(r *nostr.Reason) { r.Code = "Invalid" })},
		{"no words", change(func(r *nostr.Reason) { r.Words = "" })},
		{"words with a line break", change(func(r *nostr.Reason) { r.Words = "bad\ntag" })},
		{"words that aren't UTF-8", change(func(r *nostr.Reason) { r.Words = "bad \xff" })},
		{"words ending as a rule does, with no rule", change(func(r *nostr.Reason) {
			r.Words, r.Rule, r.Field, r.Retry = "bad [tags.shape]", "", "", 0
		})},
		{"a rule in capitals", change(func(r *nostr.Reason) { r.Rule = "Tags.shape" })},
		{"a rule with a space", change(func(r *nostr.Reason) { r.Rule = "tags shape" })},
		{"a rule with an underscore", change(func(r *nostr.Reason) { r.Rule = "tags_shape" })},
		{"a field with a dot", change(func(r *nostr.Reason) { r.Field = "a.b" })},
		{"a field in capitals", change(func(r *nostr.Reason) { r.Field = "T" })},
		{"a field with no rule", change(func(r *nostr.Reason) { r.Rule = "" })},
		{"a retry with no rule", change(func(r *nostr.Reason) { r.Rule, r.Field = "", "" })},
		{"a retry below 0", change(func(r *nostr.Reason) { r.Retry = -time.Second })},
		{"a retry past 2^31 − 1 seconds", change(func(r *nostr.Reason) { r.Retry = (1<<31)*time.Second + 1 })},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseReason", []byte(test.reason.String()))
			if err := test.reason.Validate(); err != nostr.NotAReason {
				t.Errorf("Validate: got %v, want NotAReason", err)
			}
		})
	}
}
