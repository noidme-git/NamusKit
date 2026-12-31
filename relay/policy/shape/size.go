package shape

import (
	"strconv"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
)

// SizeOptions are the size rule's options, as a profile gives them:
//
//	{"limits": [
//	  {"kinds": [21059], "maxContent": {"bytes": 4096}, "maxTags": 2, "maxTagValues": 1},
//	  {"kinds": [30402], "maxBytes": 65536, "maxContent": {"codepoints": 8000}, "maxTags": 64, "maxTagValue": 1024}
//	]}
//
// takes events of kind 21059 with at most 4 KiB of content and two tags of one value each, and events of kind 30402
// of at most 64 KiB as JSON, with at most 8,000 code points of content and 64 tags of at most 1 KiB a value.
type SizeOptions struct {
	// ID names the rule in its chain; "size" when it's empty.
	ID string `json:"id"`
	// Limits are how large the events of each kind may be, one set of limits to a kind.
	Limits []SizeLimits `json:"limits"`
}

// SizeLimits are how large the events of some kinds may be. A limit the options leave out limits nothing, and a set
// gives at least one. Each is measured as its field says, so a relay can publish the limits as they are, and a client
// check an event against them before it signs it.
type SizeLimits struct {
	// Kinds are the kinds the limits apply to.
	Kinds []nostr.Kind `json:"kinds"`
	// MaxBytes is the most bytes the event may take as JSON, as NIP-01 sends it (nostr.Event.MarshalJSON): its seven
	// keys in order with no space, its strings escaped as its ID's hash escapes them, so a quote or a line's end in
	// its content takes two.
	MaxBytes *config.Size `json:"maxBytes"`
	// MaxContent is how long the event's content may be, in one unit.
	MaxContent *ContentLength `json:"maxContent"`
	// MaxTags is the most tags the event may have.
	MaxTags *int `json:"maxTags"`
	// MaxTagValues is the most values each tag may have after its name.
	MaxTagValues *int `json:"maxTagValues"`
	// MaxTagValue is the most bytes each of a tag's strings may take in UTF-8, its name too.
	MaxTagValue *config.Size `json:"maxTagValue"`
	// Words are its refusals' words; each left empty is the rule's own.
	Words SizeWords `json:"words"`
}

// ContentLength is how long an event's content may be, in one unit: {"bytes": 32768} counts its UTF-8 bytes, and
// {"codepoints": 8000} its Unicode code points, the characters NIP-11's max_content_length counts. A code point takes
// one to four bytes, so a limit in code points lets the same count of letters through in any script.
type ContentLength struct {
	// Bytes is the most UTF-8 bytes the content may take.
	Bytes *config.Size `json:"bytes"`
	// CodePoints is the most code points the content may have.
	CodePoints *int `json:"codepoints"`
}

// SizeWords are a set of size limits' refusals' words.
type SizeWords struct {
	// Bytes refuses an event too large as JSON: "event too large" when it's empty.
	Bytes string `json:"bytes"`
	// Content refuses content too long: "content too large" when it's empty.
	Content string `json:"content"`
	// Tags refuses too many tags: "too many tags" when it's empty.
	Tags string `json:"tags"`
	// TagValues refuses a tag with too many values: "a tag has too many values" when it's empty.
	TagValues string `json:"tagValues"`
	// TagValue refuses a tag's string too long: "a tag's value is too long" when it's empty.
	TagValue string `json:"tagValue"`
}

// The words a size refusal gives when its limits' options give none.
const (
	defaultBytesWords     = "event too large"
	defaultContentWords   = "content too large"
	defaultTagsWords      = "too many tags"
	defaultTagValuesWords = "a tag has too many values"
	defaultTagValueWords  = "a tag's value is too long"
)

// size is the rule that takes an event only within its kind's limits. It refuses, as invalid, the first limit the
// event breaks, the most precise first: its content, with the rule "<id>.content" about the field "content"; its
// tags, with "<id>.tags"; then, at the first tag in the event's order at fault, a tag's values, with
// "<id>.tag-values", or one of its strings, with "<id>.tag-value", each about the field that tag is (fieldOf), so a
// client points to the part of its form that's too long; and last its size as JSON, with "<id>.bytes".
type size struct {
	id     string
	limits byKind[*limits]
}

// limits are one of a size rule's sets of limits, as it checks them, each unlimited when the set leaves it out.
type limits struct {
	bytes, content, tags, tagValues, tagValue int64
	codePoints                                bool // whether content counts code points rather than bytes
	words                                     SizeWords
}

// newSize makes a size rule from its options, refusing at its path each that is wrong.
func newSize(o *profile.Options) policy.Rule {
	var options SizeOptions
	if !o.Decode(&options) {
		return nil
	}
	if len(options.Limits) == 0 {
		o.Refuse("$.limits", NoLimits)
	}
	r := &size{id: or(options.ID, "size"), limits: byKind[*limits]{}}
	for index, given := range options.Limits {
		at := "$.limits[" + strconv.Itoa(index) + "]"
		l := &limits{}
		r.limits.list(o, at+".kinds", given.Kinds, l)
		if given.MaxBytes == nil && given.MaxContent == nil && given.MaxTags == nil && given.MaxTagValues == nil &&
			given.MaxTagValue == nil {
			o.Refuse(at, NoLimits)
		}
		l.bytes = sizeLimit(given.MaxBytes)
		l.content, l.codePoints = contentLimit(o, at+".maxContent", given.MaxContent)
		l.tags = countLimit(o, at+".maxTags", given.MaxTags)
		l.tagValues = countLimit(o, at+".maxTagValues", given.MaxTagValues)
		l.tagValue = sizeLimit(given.MaxTagValue)
		l.words = SizeWords{
			Bytes:     wordsOr(o, at+".words.bytes", given.Words.Bytes, defaultBytesWords),
			Content:   wordsOr(o, at+".words.content", given.Words.Content, defaultContentWords),
			Tags:      wordsOr(o, at+".words.tags", given.Words.Tags, defaultTagsWords),
			TagValues: wordsOr(o, at+".words.tagValues", given.Words.TagValues, defaultTagValuesWords),
			TagValue:  wordsOr(o, at+".words.tagValue", given.Words.TagValue, defaultTagValueWords),
		}
	}
	return r
}

// sizeLimit is a limit in bytes, or unlimited when it's left out.
func sizeLimit(given *config.Size) int64 {
	if given == nil {
		return unlimited
	}
	return int64(*given)
}

// countLimit is a limit that counts, at path under the rule's options, or unlimited when it's left out. It refuses a
// count below 0 with BadCount.
func countLimit(o *profile.Options, path string, given *int) int64 {
	switch {
	case given == nil:
		return unlimited
	case *given < 0:
		o.Refuse(path, BadCount)
		return unlimited
	}
	return int64(*given)
}

// contentLimit is a limit on content, at path under the rule's options, and whether it counts code points; unlimited
// when it's left out. It refuses a length in no unit, or in both, with OneUnit.
func contentLimit(o *profile.Options, path string, given *ContentLength) (int64, bool) {
	switch {
	case given == nil:
		return unlimited, false
	case (given.Bytes == nil) == (given.CodePoints == nil):
		o.Refuse(path, OneUnit)
		return unlimited, false
	case given.CodePoints != nil:
		return countLimit(o, path+".codepoints", given.CodePoints), true
	}
	return int64(*given.Bytes), false
}

// ID names the rule in its chain.
func (r *size) ID() string {
	return r.id
}

// Check refuses an event of a kind a set of limits lists that breaks one of them, and has no opinion on any other
// event.
func (r *size) Check(in policy.Input, _ policy.Facts) (policy.Verdict, bool) {
	l, reads := r.limits[in.Event.Kind]
	if !reads {
		return policy.Verdict{}, false
	}
	ev := in.Event
	if l.content != unlimited && l.contentLength(ev.Content) > l.content {
		return refusal(nostr.CodeInvalid, l.words.Content, r.id+".content", "content")
	}
	if l.tags != unlimited && int64(len(ev.Tags)) > l.tags {
		return refusal(nostr.CodeInvalid, l.words.Tags, r.id+".tags", "")
	}
	for _, tag := range ev.Tags {
		if l.tagValues != unlimited && int64(len(tag)-1) > l.tagValues {
			return refusal(nostr.CodeInvalid, l.words.TagValues, r.id+".tag-values", l.fieldOf(tag))
		}
		if l.tagValue != unlimited && longest(tag) > l.tagValue {
			return refusal(nostr.CodeInvalid, l.words.TagValue, r.id+".tag-value", l.fieldOf(tag))
		}
	}
	if l.bytes != unlimited {
		if written, _ := ev.MarshalJSON(); int64(len(written)) > l.bytes {
			return refusal(nostr.CodeInvalid, l.words.Bytes, r.id+".bytes", "")
		}
	}
	return policy.Verdict{}, false
}

// contentLength is how long content is in the limits' unit.
func (l *limits) contentLength(content string) int64 {
	if l.codePoints {
		return int64(utf8.RuneCountInString(content))
	}
	return int64(len(content))
}

// fieldOf is the field a refusal about tag is about: the tag's name, as a reason gives a field (isFieldName), when it
// isn't itself longer than the limits let a tag's string be, so a refusal never repeats a string it refuses; and no
// field for any other tag.
func (l *limits) fieldOf(tag []string) string {
	if len(tag) == 0 || !isFieldName(tag[0]) || l.tagValue != unlimited && int64(len(tag[0])) > l.tagValue {
		return ""
	}
	return tag[0]
}

// longest is how many bytes the longest of a tag's strings takes, its name included.
func longest(tag []string) int64 {
	var most int
	for _, text := range tag {
		most = max(most, len(text))
	}
	return int64(most)
}
