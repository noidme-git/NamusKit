package intake

import (
	"maps"
	"math"
	"slices"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/intake/internal/grapheme"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// CatalogueVersion is the version of the catalogue's format ParseCatalogue reads, its document's "v".
const CatalogueVersion = 1

// The kits' limits on a catalogue, which CatalogueLimits takes for those it leaves at zero.
const (
	// DefaultMostReasons is how many reasons a catalogue holds at most.
	DefaultMostReasons = 64
	// DefaultMostClocks is how many clocks a catalogue holds at most.
	DefaultMostClocks = 16
	// DefaultLongestTitle is how many characters a title, a group's title or a contact's title holds at most.
	DefaultLongestTitle = 120
	// DefaultLongestSummary is how many characters a summary holds at most.
	DefaultLongestSummary = 400
	// DefaultLongestContact is how many characters a contact's name, email, phone or address holds at most.
	DefaultLongestContact = 254
)

// largestWhole is 2^53 − 1, the largest whole number every JSON reader holds exactly.
const largestWhole = 1<<53 - 1

// CatalogueLimits are how much a catalogue may hold. Characters are counted as a person sees them, and as the kits
// count them: extended grapheme clusters, so a letter and its accents, or a family emoji, is one. A limit left at
// zero is the kits' default.
type CatalogueLimits struct {
	// Reasons and Clocks are how many of each it holds at most.
	Reasons, Clocks int
	// Title is how many characters a title, a group's title or a contact's title holds at most; Summary, a
	// summary; and Contact, a contact's name, email, phone or address.
	Title, Summary, Contact int
}

// withDefaults is the limits, each left at zero made the kits' default.
func (l CatalogueLimits) withDefaults() CatalogueLimits {
	orDefault := func(limit, byDefault int) int {
		if limit == 0 {
			return byDefault
		}
		return limit
	}
	return CatalogueLimits{
		Reasons: orDefault(l.Reasons, DefaultMostReasons),
		Clocks:  orDefault(l.Clocks, DefaultMostClocks),
		Title:   orDefault(l.Title, DefaultLongestTitle),
		Summary: orDefault(l.Summary, DefaultLongestSummary),
		Contact: orDefault(l.Contact, DefaultLongestContact),
	}
}

// CatalogueOptions are how ParseCatalogue reads a document.
type CatalogueOptions struct {
	// Languages are the languages to read its words in, as language tags, the one preferred first; none for the
	// document's first. An intake, which shows no words, gives none.
	Languages []string
	// Required are the IDs of the reasons the catalogue must give; none for none.
	Required []string
	// Limits are how much it may hold; the kits' defaults for those left at zero.
	Limits CatalogueLimits
}

// ParseCatalogue reads a catalogue's document, its one written form, as the kits read it, so a relay takes the
// catalogues people's devices take, and no other. The operator signs the document for both (NIP-78, kind 30078, its
// d tag "report-catalogue" by the kits' default), and the caller gives the content of the copy it trusts:
//
//	{"v": 1, "version": 3, "issuedDate": 1800000000, "languages": ["en", "hi"],
//	 "reasons": [{"id": "scam", "title": {"en": "Scam or fraud", "hi": "…"}, "subjects": ["item", "message"],
//	              "clockID": "standard", "asks": ["links"]}],
//	 "clocks": [{"id": "standard", "acknowledgeWithin": 86400, "resolveWithin": 1296000}],
//	 "contact": {"title": {"en": "Complaints officer"}, "email": "…"}, "appealRoute": "https://…"}
//
// The document is one JSON object, in UTF-8, read as package strict reads a file: no key twice in one object, at any
// depth, nothing after it, and a "v" of CatalogueVersion. Each field the format knows holds a value of its kind, and
// none holds null; fields it doesn't know are ignored, at every level, and so are words in a language it doesn't
// offer. A value it doesn't know in a set it knows, a kind of subject or an ask, is refused, so a new one takes a new
// format.
//
//   - "version" is the catalogue's own, and "issuedDate" is in seconds since 1970: whole numbers, as JSON carries
//     them exactly, from 2^53 − 1 below zero to as far above, written as 3 or 3.0.
//   - "languages" are the languages its words are in, each once, ignoring the case of ASCII letters: tags of parts of
//     1 to 8 ASCII letters or digits, joined by hyphens. A title, a summary and a group are objects of words by
//     language, each of which gives the first language's words. The catalogue holds those of the language picked
//     from options.Languages, as the kits pick it (Catalogue.Language), or else the first's.
//   - A reason gives its "id", "title" and "subjects", the kinds of subject it's for; and it may give a "summary",
//     a "clockID", "requiresDetails", "isAnonymous", "isPinned", "asks", a "group" and "extras", an object of text.
//     A clock gives its "id", and may give "acknowledgeWithin" and "resolveWithin", in whole seconds. A "contact"
//     gives its "title", and may give a "name", an "email", a "phone", an "address" and a "url". An ID is 1 to 128
//     bytes, and a link is absolute.
//
// Then the catalogue's own rules: no more reasons and clocks than options.Limits allow, and none with another's ID;
// every reason options.Required names; a clock's times above zero; a reason's clock one the catalogue gives; no
// pinned reason in a group, nor an anonymous one that asks for a contact; and titles, summaries and a contact's
// fields not blank and within the limits, in the words of the language picked.
//
// A refusal is a strict.Errors, each refusal at its JSON path, within strict's bounds, and the same on every reading,
// a reason's extras in the order of their keys: strict's own problems for a document that isn't one JSON object with a
// "v"; this package's, and strict.WrongType and strict.BadNumber, for the format's values; and cases.BadIdentifier,
// cases.BadTime and cases.NoTime for IDs, the date and a clock's times, as package cases names them. It refuses a few
// documents the kits take: one with a number JSON's readers round, as 1e400 or 1e-400; one with a clock of more
// seconds than a time.Duration holds, about 292 years; and one that gives a key twice in Unicode's two ways of writing
// an accented letter, which it reads as two keys.
func ParseCatalogue(document []byte, options CatalogueOptions) (Catalogue, error) {
	if !utf8.Valid(document) {
		return Catalogue{}, strict.Errors{{Path: "$", Problem: NotUTF8}}
	}
	var top map[string]any
	if err := strict.DecodeFile(document, &top); err != nil {
		return Catalogue{}, err
	}
	r := &documentReader{limits: options.Limits.withDefaults()}
	if format, isGiven := r.whole("$", top, "v", true); isGiven && format != CatalogueVersion {
		r.refusals.Refuse("$.v", UnsupportedVersion)
	}
	if err := r.refusals.Err(); err != nil {
		return Catalogue{}, err
	}
	r.offered = r.languages(top)
	if err := r.refusals.Err(); err != nil {
		return Catalogue{}, err
	}
	r.language = pickLanguage(r.offered, options.Languages)
	catalogue := r.catalogue(top)
	r.checkRules(catalogue, options.Required)
	if err := r.refusals.Err(); err != nil {
		return Catalogue{}, err
	}
	return catalogue, nil
}

// documentReader reads a catalogue's document, gathering its refusals.
type documentReader struct {
	refusals strict.Collector
	limits   CatalogueLimits
	offered  []string // the languages the document offers, in its order
	language string   // the one picked
}

// field is the field key of object, the value at path, and whether the document gives it: NoValue at its path for
// one it must give and doesn't, and WrongType for null, which no field of the format holds.
func (r *documentReader) field(path string, object map[string]any, key string, isRequired bool) (any, bool) {
	value, isGiven := object[key]
	switch {
	case !isGiven && isRequired:
		r.refusals.Refuse(fieldPath(path, key), NoValue)
		return nil, false
	case !isGiven:
		return nil, false
	case value == nil:
		r.refusals.Refuse(fieldPath(path, key), strict.WrongType)
		return nil, false
	}
	return value, true
}

// object reads a field that holds an object.
func (r *documentReader) object(path string, object map[string]any, key string, isRequired bool) (map[string]any,
	bool) {
	value, isGiven := r.field(path, object, key, isRequired)
	if !isGiven {
		return nil, false
	}
	fields, isObject := value.(map[string]any)
	if !isObject {
		r.refusals.Refuse(fieldPath(path, key), strict.WrongType)
	}
	return fields, isObject
}

// array reads a field that holds an array: TooMany for one of more than most values, when most isn't zero.
func (r *documentReader) array(path string, object map[string]any, key string, isRequired bool, most int) ([]any,
	bool) {
	value, isGiven := r.field(path, object, key, isRequired)
	if !isGiven {
		return nil, false
	}
	values, isArray := value.([]any)
	switch {
	case !isArray:
		r.refusals.Refuse(fieldPath(path, key), strict.WrongType)
		return nil, false
	case most > 0 && len(values) > most:
		r.refusals.Refuse(fieldPath(path, key), TooMany)
		return nil, false
	}
	return values, true
}

// text reads a field that holds text.
func (r *documentReader) text(path string, object map[string]any, key string, isRequired bool) (string, bool) {
	value, isGiven := r.field(path, object, key, isRequired)
	if !isGiven {
		return "", false
	}
	text, isText := value.(string)
	if !isText {
		r.refusals.Refuse(fieldPath(path, key), strict.WrongType)
	}
	return text, isText
}

// identifier reads a field that holds an ID: cases.BadIdentifier for text that isn't 1 to 128 bytes.
func (r *documentReader) identifier(path string, object map[string]any, key string, isRequired bool) string {
	id, isGiven := r.text(path, object, key, isRequired)
	if isGiven && !isIdentifier(id) {
		r.refusals.Refuse(fieldPath(path, key), cases.BadIdentifier)
		return ""
	}
	return id
}

// flag reads a field that holds true or false; false when the document leaves it out.
func (r *documentReader) flag(path string, object map[string]any, key string) bool {
	value, isGiven := r.field(path, object, key, false)
	if !isGiven {
		return false
	}
	flag, isFlag := value.(bool)
	if !isFlag {
		r.refusals.Refuse(fieldPath(path, key), strict.WrongType)
	}
	return flag
}

// whole reads a field that holds a whole number JSON carries exactly: strict.BadNumber for a fraction, or for one
// further than 2^53 − 1 from zero.
func (r *documentReader) whole(path string, object map[string]any, key string, isRequired bool) (int64, bool) {
	value, isGiven := r.field(path, object, key, isRequired)
	if !isGiven {
		return 0, false
	}
	number, isNumber := value.(float64)
	switch {
	case !isNumber:
		r.refusals.Refuse(fieldPath(path, key), strict.WrongType)
		return 0, false
	case math.Trunc(number) != number || math.Abs(number) > largestWhole:
		r.refusals.Refuse(fieldPath(path, key), strict.BadNumber)
		return 0, false
	}
	return int64(number), true
}

// duration reads a field that holds a clock's time, in whole seconds above zero: cases.NoTime for none or fewer, and
// strict.BadNumber for more than a time.Duration holds. Zero when the document leaves it out.
func (r *documentReader) duration(path string, object map[string]any, key string) time.Duration {
	seconds, isGiven := r.whole(path, object, key, false)
	switch {
	case !isGiven:
		return 0
	case seconds <= 0:
		r.refusals.Refuse(fieldPath(path, key), cases.NoTime)
		return 0
	case seconds > math.MaxInt64/int64(time.Second):
		r.refusals.Refuse(fieldPath(path, key), strict.BadNumber)
		return 0
	}
	return time.Duration(seconds) * time.Second
}

// link reads a field that holds an absolute link: NotALink for other text.
func (r *documentReader) link(path string, object map[string]any, key string) string {
	text, isGiven := r.text(path, object, key, false)
	if isGiven && !isLink(text) {
		r.refusals.Refuse(fieldPath(path, key), NotALink)
		return ""
	}
	return text
}

// words reads a field that holds words by language, and admits them, when the document gives them, within limit
// characters: the words of the language picked, or else of the first offered. WrongType for an offered language's
// words that aren't text, and NoFirstLanguage for words without the first's.
func (r *documentReader) words(path string, object map[string]any, key string, isRequired bool, limit int) (string,
	bool) {
	byLanguage, isGiven := r.object(path, object, key, isRequired)
	if !isGiven {
		return "", false
	}
	path = fieldPath(path, key)
	given := map[string]string{}
	for _, tag := range r.offered {
		value, isGiven := byLanguage[tag]
		if !isGiven {
			continue
		}
		text, isText := value.(string)
		if !isText {
			r.refusals.Refuse(fieldPath(path, tag), strict.WrongType)
			return "", false
		}
		given[tag] = text
	}
	text, hasFirst := given[r.offered[0]]
	if !hasFirst {
		r.refusals.Refuse(path, NoFirstLanguage)
		return "", false
	}
	if picked, hasPicked := given[r.language]; hasPicked {
		text = picked
	}
	r.admit(path, text, limit)
	return text, true
}

// admit refuses text at path, which the document gives, if it's blank, or longer than limit characters: Blank or
// TooLong. Blank is nothing but Unicode's white space, as the kits trim it.
func (r *documentReader) admit(path, text string, limit int) {
	switch {
	case strings.TrimSpace(text) == "":
		r.refusals.Refuse(path, Blank)
	case grapheme.Count(text) > limit:
		r.refusals.Refuse(path, TooLong)
	}
}

// languages reads the languages the document offers.
func (r *documentReader) languages(top map[string]any) []string {
	tags, isGiven := r.array("$", top, "languages", true, 0)
	if !isGiven {
		return nil
	}
	if len(tags) == 0 {
		r.refusals.Refuse("$.languages", NoLanguage)
		return nil
	}
	offered := make([]string, 0, len(tags))
	seen := map[string]bool{}
	for index, value := range tags {
		path := "$.languages[" + strconv.Itoa(index) + "]"
		tag, isText := value.(string)
		switch {
		case r.refusals.IsFull():
			return nil
		case !isText:
			r.refusals.Refuse(path, strict.WrongType)
		case !isLanguageTag(tag):
			r.refusals.Refuse(path, BadLanguage)
		case seen[lowerASCII(tag)]:
			r.refusals.Refuse(path, RepeatedLanguage)
		default:
			seen[lowerASCII(tag)] = true
			offered = append(offered, tag)
		}
	}
	return offered
}

// catalogue reads the catalogue the document holds, in the language picked.
func (r *documentReader) catalogue(top map[string]any) Catalogue {
	catalogue := Catalogue{Language: r.language}
	catalogue.Version, _ = r.whole("$", top, "version", true)
	if issued, isGiven := r.whole("$", top, "issuedDate", true); isGiven {
		if issued < 0 {
			r.refusals.Refuse("$.issuedDate", cases.BadTime)
		}
		catalogue.Issued = time.Unix(issued, 0).UTC()
	}
	reasons, _ := r.array("$", top, "reasons", true, r.limits.Reasons)
	for index, value := range reasons {
		path := "$.reasons[" + strconv.Itoa(index) + "]"
		if r.refusals.IsFull() {
			break
		}
		if fields, isObject := value.(map[string]any); isObject {
			catalogue.Reasons = append(catalogue.Reasons, r.reason(path, fields))
		} else {
			r.refusals.Refuse(path, strict.WrongType)
		}
	}
	clocks, _ := r.array("$", top, "clocks", false, r.limits.Clocks)
	for index, value := range clocks {
		path := "$.clocks[" + strconv.Itoa(index) + "]"
		if r.refusals.IsFull() {
			break
		}
		if fields, isObject := value.(map[string]any); isObject {
			catalogue.Clocks = append(catalogue.Clocks, r.clock(path, fields))
		} else {
			r.refusals.Refuse(path, strict.WrongType)
		}
	}
	if fields, isGiven := r.object("$", top, "contact", false); isGiven {
		catalogue.Contact = r.contact("$.contact", fields)
	}
	catalogue.AppealRoute = r.link("$", top, "appealRoute")
	return catalogue
}

// reason reads one reason, at path, and checks the rules a reason keeps on its own.
func (r *documentReader) reason(path string, fields map[string]any) Reason {
	var reason Reason
	reason.ID = r.identifier(path, fields, "id", true)
	reason.Title, _ = r.words(path, fields, "title", true, r.limits.Title)
	reason.Summary, _ = r.words(path, fields, "summary", false, r.limits.Summary)
	reason.Subjects = readSet(r, path, fields, "subjects", true, subjectKinds(), UnknownSubjectKind)
	reason.ClockID = r.identifier(path, fields, "clockID", false)
	reason.RequiresDetails = r.flag(path, fields, "requiresDetails")
	reason.Anonymous = r.flag(path, fields, "isAnonymous")
	reason.Pinned = r.flag(path, fields, "isPinned")
	reason.Asks = readSet(r, path, fields, "asks", false, asks(), UnknownAsk)
	var isGrouped bool
	reason.Group, isGrouped = r.words(path, fields, "group", false, r.limits.Title)
	if extras, isGiven := r.object(path, fields, "extras", false); isGiven {
		for _, key := range slices.Sorted(maps.Keys(extras)) {
			text, isText := extras[key].(string)
			if !isText {
				r.refusals.Refuse(fieldPath(fieldPath(path, "extras"), key), strict.WrongType)
				continue
			}
			if reason.Extras == nil {
				reason.Extras = map[string]string{}
			}
			reason.Extras[key] = text
		}
	}
	if reason.Pinned && isGrouped {
		r.refusals.Refuse(path, PinnedInGroup)
	}
	if reason.Anonymous && slices.Contains(reason.Asks, AskContact) {
		r.refusals.Refuse(path, AnonymousContact)
	}
	return reason
}

// readSet reads a field that holds a set of the values known lists, each refused with unknown when it isn't one
// of them: the values the document gives, once each, in known's order.
func readSet[Value ~string](r *documentReader, path string, fields map[string]any, key string, isRequired bool,
	known []Value, unknown strict.Problem) []Value {
	values, _ := r.array(path, fields, key, isRequired, 0)
	given := map[Value]bool{}
	for index, value := range values {
		at := fieldPath(path, key) + "[" + strconv.Itoa(index) + "]"
		text, isText := value.(string)
		switch {
		case r.refusals.IsFull():
			return nil
		case !isText:
			r.refusals.Refuse(at, strict.WrongType)
		case !slices.Contains(known, Value(text)):
			r.refusals.Refuse(at, unknown)
		default:
			given[Value(text)] = true
		}
	}
	var set []Value
	for _, value := range known {
		if given[value] {
			set = append(set, value)
		}
	}
	return set
}

// clock reads one response clock, at path.
func (r *documentReader) clock(path string, fields map[string]any) Clock {
	return Clock{
		ID:                r.identifier(path, fields, "id", true),
		AcknowledgeWithin: r.duration(path, fields, "acknowledgeWithin"),
		ResolveWithin:     r.duration(path, fields, "resolveWithin"),
	}
}

// contact reads who answers reports, at path.
func (r *documentReader) contact(path string, fields map[string]any) *Contact {
	var contact Contact
	contact.Title, _ = r.words(path, fields, "title", true, r.limits.Title)
	for _, field := range []struct {
		key  string
		text *string
	}{{"name", &contact.Name}, {"email", &contact.Email}, {"phone", &contact.Phone}, {"address", &contact.Address}} {
		if text, isGiven := r.text(path, fields, field.key, false); isGiven {
			r.admit(fieldPath(path, field.key), text, r.limits.Contact)
			*field.text = text
		}
	}
	contact.URL = r.link(path, fields, "url")
	return &contact
}

// checkRules checks the rules that span the catalogue, once it's read with no refusal: IDs given once, the reasons
// required, and the clocks reasons name.
func (r *documentReader) checkRules(catalogue Catalogue, required []string) {
	if r.refusals.Err() != nil {
		return
	}
	reasons := map[string]bool{}
	for index, reason := range catalogue.Reasons {
		if reasons[reason.ID] {
			r.refusals.Refuse("$.reasons["+strconv.Itoa(index)+"].id", RepeatedID)
		}
		reasons[reason.ID] = true
	}
	clocks := map[string]bool{}
	for index, clock := range catalogue.Clocks {
		if clocks[clock.ID] {
			r.refusals.Refuse("$.clocks["+strconv.Itoa(index)+"].id", RepeatedID)
		}
		clocks[clock.ID] = true
	}
	for _, id := range required {
		if !reasons[id] {
			r.refusals.Refuse("$.reasons", MissingReason)
			break
		}
	}
	for index, reason := range catalogue.Reasons {
		if reason.ClockID != "" && !clocks[reason.ClockID] {
			r.refusals.Refuse("$.reasons["+strconv.Itoa(index)+"].clockID", UnknownClock)
		}
	}
}

// fieldPath is the path of the field key of the object at path, as strict writes one: .key for a plain word of
// ASCII letters, digits and underscores, not starting with a digit and at most 64 bytes long, or else ["key"],
// quoted in ASCII. A Collector shortens a path too long to keep.
func fieldPath(path, key string) string {
	isWord := key != "" && len(key) <= 64 && (key[0] < '0' || key[0] > '9')
	for _, c := range []byte(key) {
		isWord = isWord && (c == '_' || c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9')
	}
	if isWord {
		return path + "." + key
	}
	return path + "[" + strconv.QuoteToASCII(key) + "]"
}
