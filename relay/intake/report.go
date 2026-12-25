package intake

import (
	"encoding/base64"
	"fmt"
	"net/url"
	"time"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// KindReport is the kind of a NIP-56 report.
const KindReport nostr.Kind = 1984

// SubjectKind is the kind of thing a report is about, as the operator's catalogue gives its reasons for each.
type SubjectKind string

// The four kinds of subject.
const (
	// Person is a person, by their key.
	Person SubjectKind = "person"
	// Item is something a person posted that newer versions replace, such as a listing, by its address.
	Item SubjectKind = "item"
	// Message is a message, by its event's ID.
	Message SubjectKind = "message"
	// Media is a photo or a video, by the SHA-256 of its bytes.
	Media SubjectKind = "media"
)

// subjectKinds are the four kinds of subject, in the order a reason lists them.
func subjectKinds() []SubjectKind {
	return []SubjectKind{Person, Item, Message, Media}
}

// Subject is what a report is about, as its tags name it (NIP-56): an x tag names media, an a tag an item, an e tag
// a message, and a p tag alone a person; the first of these the report gives, in that order, whatever order its tags
// come in.
type Subject struct {
	// Kind is what the subject is.
	Kind SubjectKind
	// Person is a key, as 64 lowercase hex digits: the person reported, or the one who posted the item, the message
	// or the media, as the report's first p tag names them. The reporter's device names them, and nothing checks that
	// they posted it, except an item's, whose address holds the key.
	Person string
	// Address is an item's address, kind:pubkey:d, whose pubkey is Person; or the address of the item that holds the
	// media, such as a listing whose photo it is, when the report names one and no message; empty otherwise.
	Address string
	// Event is a message's ID, or the ID of the message that holds the media, when the report names one; empty for
	// the other kinds. Both are 64 lowercase hex digits.
	Event string
	// SHA256 is the media's SHA-256, as 64 lowercase hex digits; empty for the other kinds.
	SHA256 string
	// Server is the server that holds the media, when the report names one, as an absolute link; empty otherwise.
	Server string
}

// Case is the subject as a case names it (package cases): an item by its address, a message by its event, media by
// its blob, and a person by their key.
func (s Subject) Case() cases.Subject {
	switch s.Kind {
	case Item:
		return cases.Subject{Type: cases.SubjectAddress, Value: s.Address}
	case Message:
		return cases.Subject{Type: cases.SubjectEvent, Value: s.Event}
	case Media:
		return cases.Subject{Type: cases.SubjectBlob, Value: s.SHA256}
	}
	return cases.Subject{Type: cases.SubjectKey, Value: s.Person}
}

// EvidenceKind is what a piece of evidence is.
type EvidenceKind string

// The three kinds of evidence.
const (
	// EvidenceMessage is a message the reporter received, with its proof.
	EvidenceMessage EvidenceKind = "message"
	// EvidenceMedia is a photo or a video.
	EvidenceMedia EvidenceKind = "media"
	// EvidenceLink is a link to something elsewhere.
	EvidenceLink EvidenceKind = "link"
)

// Evidence is one thing a report brings to show its point, as an evidence tag gives it:
// ["evidence", "message", id, proof], ["evidence", "media", id] or ["evidence", "link", url].
type Evidence struct {
	// Kind is what it is.
	Kind EvidenceKind
	// ID names the message or the media, as the reporter's app names it: 1 to 128 bytes of UTF-8. Empty for a link.
	ID string
	// Proof is a message's proof that it was sent, as the reporter's device sealed it, read from its base64; nil for
	// the other kinds. Nothing here opens it.
	Proof []byte
	// URL is a link's address, an absolute link; empty for the other kinds.
	URL string
}

// Report is a NIP-56 report as ParseReport reads it: what it's about, in which category, and what the reporter
// says, with the tags the kits add to a report for an operator.
type Report struct {
	// ID is the report's ID as the reporter's device made it, from its report tag: 1 to 128 bytes of UTF-8, which
	// the case's ticket number is worked out from. Empty when the report gives none, as one from another app may.
	ID string
	// Reason is the ID of the reason, in the operator's catalogue, from its reason tag; empty when it gives none.
	Reason string
	// Category is NIP-56's report type, from the subject's tag, or else from the p tag: nudity, malware, profanity,
	// illegal, spam, impersonation, or other for any other word, or none.
	Category string
	// Subject is what the report is about.
	Subject Subject
	// Details is what the reporter wrote: the event's content.
	Details string
	// Created is when the reporter's device made the report, as the event says, in UTC.
	Created time.Time
	// OnBehalf says the reporter reports for someone else, as an ["on-behalf", "true"] tag does.
	OnBehalf bool
	// Contact is how the reporter may be reached, from its contact tag; empty when it gives none.
	Contact string
	// Links are the links the reporter gave, from its link tags, in their order: each an absolute link.
	Links []string
	// Evidence is what the report brings to show its point, from its evidence tags, in their order.
	Evidence []Evidence
	// Tags are the report's tags it doesn't read as any of the above, in their order: a second p tag, an e tag
	// beside an a tag, or labels (NIP-32).
	Tags [][]string
	// From is the key that made the report: the event's author. A report made privately is the seal's, which may
	// be a key the reporter's device made for that report alone.
	From string
}

// ParseReport reads event, a NIP-56 report, as an operator does: its subject, its category and the tags the kits
// add to a report. The first p tag names the person, and the first x, a or e tag, in that order, names the subject; a
// photo's subject takes what holds it too, the first e tag, as a message, or else the first a tag, as an item, which
// the person needn't have posted, and the first server tag that holds an absolute link; a server tag that holds none
// stays among Tags. The reason, report, on-behalf and contact tags are each given once at most, on-behalf as "true",
// and links are absolute. A tag holds its value as its second element; elements after the ones it takes are left
// alone, as NIP-01 leaves them.
//
// It returns NotAReport for an event of another kind; BadKey for a first p tag that isn't 64 lowercase hex digits,
// and BadEventID for an e tag it takes that isn't; and Malformed for a report with no p tag, or whose subject's tag,
// or one of the tags it reads, holds no value of its kind. It doesn't check the event's ID or signature, which
// Verify does.
func ParseReport(event nostr.Event) (Report, error) {
	if event.Kind != KindReport {
		return Report{}, NotAReport
	}
	tags := reading{tags: event.Tags, taken: make([]bool, len(event.Tags))}
	personTag := tags.take("p", nil)
	person, isGiven := valueOf(personTag)
	switch {
	case !isGiven:
		return Report{}, Malformed
	case !isHex64(person):
		return Report{}, BadKey
	}
	subject, subjectTag, err := tags.subject(person)
	if err != nil {
		return Report{}, err
	}
	report := Report{
		Category: categoryOf(subjectTag, personTag),
		Subject:  subject,
		Details:  event.Content,
		Created:  time.Unix(event.CreatedAt, 0).UTC(),
		From:     event.PubKey,
	}
	if err := report.readOwnTags(&tags); err != nil {
		return Report{}, err
	}
	return report, nil
}

// keptEvent is a report's event as intake keeps it, as ReportMaterial: its JSON as nostr.Event's MarshalJSON writes
// it, a wrap's rumor with an empty sig.
type keptEvent struct {
	ID        string     `json:"id"`
	PubKey    string     `json:"pubkey"`
	CreatedAt int64      `json:"created_at"`
	Kind      nostr.Kind `json:"kind"`
	Tags      [][]string `json:"tags"`
	Content   string     `json:"content"`
	Sig       string     `json:"sig"`
}

// readKept reads the report a case keeps as its first evidence (ReportMaterial): the event as it came, the rumor a
// wrap held or a public report, in its JSON. It returns an error, which repeats nothing the record holds, for a record
// that isn't such an event, or whose event isn't a report ParseReport reads.
func readKept(kept []byte) (Report, error) {
	var event keptEvent
	if err := strict.Decode(kept, &event); err != nil {
		return Report{}, fmt.Errorf("intake: a kept report that isn't an event's JSON: %v", err)
	}
	report, err := ParseReport(nostr.Event{ID: event.ID, PubKey: event.PubKey, CreatedAt: event.CreatedAt,
		Kind: event.Kind, Tags: event.Tags, Content: event.Content, Sig: event.Sig})
	if err != nil {
		return Report{}, fmt.Errorf("intake: a kept report that doesn't read: %v", err)
	}
	return report, nil
}

// reading is an event's tags as a report reads them: each it takes, once, and the rest.
type reading struct {
	tags  [][]string
	taken []bool
}

// take takes the first tag not yet taken named name whose values keep, when keep isn't nil, and returns it; nil
// when there's none.
func (r *reading) take(name string, keep func(tag []string) bool) []string {
	for index, tag := range r.tags {
		if !r.taken[index] && len(tag) > 0 && tag[0] == name && (keep == nil || keep(tag)) {
			r.taken[index] = true
			return tag
		}
	}
	return nil
}

// subject reads what the report is about, by the person its p tag names, and returns it with the tag that names it,
// nil for a person.
func (r *reading) subject(person string) (Subject, []string, error) {
	if hashTag := r.take("x", nil); hashTag != nil {
		hash, isGiven := valueOf(hashTag)
		if !isGiven || !isHex64(hash) {
			return Subject{}, nil, Malformed
		}
		media := Subject{Kind: Media, Person: person, SHA256: hash}
		if holderTag := r.take("e", nil); holderTag != nil {
			holder, err := eventIDOf(holderTag)
			if err != nil {
				return Subject{}, nil, err
			}
			media.Event = holder
		} else if holderTag := r.take("a", nil); holderTag != nil {
			text, isGiven := valueOf(holderTag)
			if _, err := nostr.ParseAddress(text); !isGiven || err != nil {
				return Subject{}, nil, Malformed
			}
			media.Address = text
		}
		if serverTag := r.take("server", holdsLink); serverTag != nil {
			media.Server = serverTag[1]
		}
		return media, hashTag, nil
	}
	if addressTag := r.take("a", nil); addressTag != nil {
		text, isGiven := valueOf(addressTag)
		address, err := nostr.ParseAddress(text)
		if !isGiven || err != nil || address.PubKey != person {
			return Subject{}, nil, Malformed
		}
		return Subject{Kind: Item, Person: person, Address: text}, addressTag, nil
	}
	if eventTag := r.take("e", nil); eventTag != nil {
		id, err := eventIDOf(eventTag)
		if err != nil {
			return Subject{}, nil, err
		}
		return Subject{Kind: Message, Person: person, Event: id}, eventTag, nil
	}
	return Subject{Kind: Person, Person: person}, nil, nil
}

// readOwnTags reads the tags the kits add to a report, from those the subject left, and keeps the rest in Tags.
func (report *Report) readOwnTags(r *reading) error {
	given := map[string]bool{}
	once := func(name string) bool {
		isFirst := !given[name]
		given[name] = true
		return isFirst
	}
	for index, tag := range r.tags {
		if r.taken[index] {
			continue
		}
		value, isGiven := valueOf(tag)
		name := ""
		if len(tag) > 0 {
			name = tag[0]
		}
		isRead := true
		switch name {
		case "reason":
			isRead = once(name) && isIdentifier(value)
			report.Reason = value
		case "report":
			isRead = once(name) && isIdentifier(value)
			report.ID = value
		case "on-behalf":
			isRead = once(name) && value == "true"
			report.OnBehalf = true
		case "contact":
			isRead = once(name) && value != ""
			report.Contact = value
		case "link":
			isRead = isGiven && isLink(value)
			report.Links = append(report.Links, value)
		case "evidence":
			evidence, isEvidence := evidenceOf(tag)
			isRead = isEvidence
			report.Evidence = append(report.Evidence, evidence)
		default:
			report.Tags = append(report.Tags, tag)
		}
		if !isRead {
			return Malformed
		}
	}
	return nil
}

// evidenceOf reads an evidence tag, and reports whether it is one of a kind it knows, holding what that kind holds.
func evidenceOf(tag []string) (Evidence, bool) {
	kind, _ := valueOf(tag)
	switch EvidenceKind(kind) {
	case EvidenceMessage:
		if len(tag) < 4 || !isIdentifier(tag[2]) {
			return Evidence{}, false
		}
		proof, err := base64.StdEncoding.DecodeString(tag[3])
		return Evidence{Kind: EvidenceMessage, ID: tag[2], Proof: proof}, err == nil
	case EvidenceMedia:
		if len(tag) < 3 || !isIdentifier(tag[2]) {
			return Evidence{}, false
		}
		return Evidence{Kind: EvidenceMedia, ID: tag[2]}, true
	case EvidenceLink:
		if len(tag) < 3 || !isLink(tag[2]) {
			return Evidence{}, false
		}
		return Evidence{Kind: EvidenceLink, URL: tag[2]}, true
	}
	return Evidence{}, false
}

// categoryOf is the report's category: the third element of the subject's tag, or else of the p tag, when it's a
// type NIP-56 names; other for any other word, or none.
func categoryOf(subjectTag, personTag []string) string {
	word := ""
	switch {
	case len(subjectTag) > 2:
		word = subjectTag[2]
	case len(personTag) > 2:
		word = personTag[2]
	}
	switch word {
	case "nudity", "malware", "profanity", "illegal", "spam", "impersonation":
		return word
	}
	return "other"
}

// eventIDOf reads an e tag's event ID: Malformed for a tag with no value, BadEventID for one that isn't 64 lowercase
// hex digits.
func eventIDOf(tag []string) (string, error) {
	id, isGiven := valueOf(tag)
	switch {
	case !isGiven:
		return "", Malformed
	case !isHex64(id):
		return "", BadEventID
	}
	return id, nil
}

// valueOf is a tag's value, its second element, and whether it has one.
func valueOf(tag []string) (string, bool) {
	if len(tag) < 2 {
		return "", false
	}
	return tag[1], true
}

// holdsLink reports whether a tag's value is an absolute link (isLink), as a server tag names the server that holds a
// report's media.
func holdsLink(tag []string) bool {
	value, _ := valueOf(tag)
	return isLink(value)
}

// isLink reports whether text is an absolute link: one with a scheme.
func isLink(text string) bool {
	link, err := url.Parse(text)
	return err == nil && link.Scheme != ""
}

// isIdentifier reports whether text is an identifier as the kits send one: 1 to 128 bytes of UTF-8.
func isIdentifier(text string) bool {
	return len(text) > 0 && len(text) <= 128 && utf8.ValidString(text)
}

// isHex64 reports whether text is 64 lowercase hex digits: a key, an event's ID or a SHA-256.
func isHex64(text string) bool {
	if len(text) != 64 {
		return false
	}
	for _, c := range []byte(text) {
		if (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return false
		}
	}
	return true
}
