package nip99_test

import (
	"math/big"
	"reflect"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// forms are the forms Read's doc gives a listing's values, as patterns written from the doc, apart from the code.
type forms struct {
	amount, date, currency, word, cell *regexp.Regexp
	// plainURL is an address that is surely a photo's: http or https, a host name of plain labels, perhaps a port, and
	// a plain path. anyURL is what any photo's address starts with: http or https, then a host, with no user before it.
	plainURL, anyURL *regexp.Regexp
	// info is one of an imeta's fields: a name, a space and a value.
	info *regexp.Regexp
}

// newForms makes the patterns.
func newForms() forms {
	return forms{
		amount:   regexp.MustCompile(`^(0|[1-9][0-9]*)(?:\.([0-9]+))?$`),
		date:     regexp.MustCompile(`^(?:0|[1-9][0-9]{0,15})$`),
		currency: regexp.MustCompile(`^[0-9A-Za-z]{3,8}$`),
		word:     regexp.MustCompile(`^[0-9a-z-]{1,32}$`),
		cell:     regexp.MustCompile(`^[0-9b-hjkmnp-z]{1,12}$`),
		plainURL: regexp.MustCompile(`^https?://[a-z0-9]+(?:[.-][a-z0-9]+)*(?::[1-9][0-9]{0,3})?(?:/[0-9A-Za-z._~-]*)*$`),
		anyURL:   regexp.MustCompile(`(?is)^https?://(?:[^/?#@:\[\]]+|\[[^/?#@\[\]]+\])(?::[0-9]*)?(?:[/?#].*)?$`),
		info:     regexp.MustCompile(`(?s)^([^ ]+) (.+)$`),
	}
}

// onceFields are the fields Read's doc takes once.
var onceFields = []string{"d", "title", "summary", "published_at", "location", "price", "price_max", "status"}

// docReader reads an event's tags as Read's doc says, apart from the code: into the listing Read should give, and each
// field's first problem, in the order the event first gives them.
type docReader struct {
	forms    forms
	listing  nip99.Listing
	problems nip99.Errors
	given    map[string]bool
	upTo     nip99.Amount // the first price_max's amount, which only a price that reads well takes
	// unsure is whether an address is neither surely a photo's nor surely none, by the patterns: Read alone says then.
	unsure bool
}

// note adds a problem of field, unless it has one.
func (r *docReader) note(field string, problem nip99.Problem) {
	if !slices.ContainsFunc(r.problems, func(f nip99.FieldError) bool { return f.Field == field }) {
		r.problems = append(r.problems, nip99.FieldError{Field: field, Problem: problem})
	}
}

// isPhoto reports whether address is a photo's, and notes when the patterns can't tell.
func (r *docReader) isPhoto(address string) bool {
	switch {
	case r.forms.plainURL.MatchString(address):
		return true
	case !r.forms.anyURL.MatchString(address):
		return false
	}
	r.unsure = true
	return true
}

// tag reads one tag, which gives its name and at least one value.
func (r *docReader) tag(tag []string) {
	name, value := tag[0], tag[1]
	if slices.Contains(onceFields, name) {
		if r.given[name] {
			r.note(name, nip99.Repeated)
			return
		}
		r.given[name] = true
	}
	switch name {
	case "title":
		r.listing.Title = value
	case "summary":
		r.listing.Summary = value
	case "location":
		r.listing.Location = value
	case "published_at":
		seconds, _ := strconv.ParseInt(value, 10, 64)
		if !r.forms.date.MatchString(value) || seconds > 9007199254740991 {
			r.note(name, nip99.NotADate)
			return
		}
		r.listing.Published = time.Unix(seconds, 0).UTC()
	case "price":
		if len(tag) < 3 || len(tag) > 4 || !r.forms.amount.MatchString(value) || len(value) > 32 ||
			!r.forms.currency.MatchString(tag[2]) || len(tag) == 4 && !r.forms.word.MatchString(tag[3]) {
			r.note(name, nip99.NotAPrice)
			return
		}
		amount, _ := nip99.ParseAmount(value)
		r.listing.Price = nip99.Price{Amount: amount, Currency: tag[2], Frequency: strings.Join(tag[3:], "")}
	case "price_max":
		if !r.forms.amount.MatchString(value) || len(value) > 32 {
			r.note(name, nip99.NotAnAmount)
			return
		}
		r.upTo, _ = nip99.ParseAmount(value)
	case "spec":
		if value != "" && len(tag) > 2 {
			r.listing.Specs = append(r.listing.Specs, nip99.Spec{Name: value, Values: tag[2:]})
		}
	case "status":
		if !r.forms.word.MatchString(value) {
			r.note(name, nip99.NotAWord)
			return
		}
		r.listing.Status = value
	case "t", "L", "l":
		if value == "" || name == "l" && len(tag) > 2 && tag[2] == "" {
			r.note(name, nip99.Empty)
			return
		}
		switch {
		case name == "t":
			r.listing.Topics = append(r.listing.Topics, value)
		case name == "L":
			r.listing.Namespaces = append(r.listing.Namespaces, value)
		case len(tag) > 2:
			r.listing.Labels = append(r.listing.Labels, nip99.Label{Value: value, Namespace: tag[2]})
		default:
			r.listing.Labels = append(r.listing.Labels, nip99.Label{Value: value, Namespace: "ugc"})
		}
	case "g":
		if !r.forms.cell.MatchString(value) {
			r.note(name, nip99.NotACell)
			return
		}
		r.listing.Cells = append(r.listing.Cells, value)
	case "image":
		if !r.isPhoto(value) {
			r.note(name, nip99.NotAURL)
			return
		}
		r.listing.Images = append(r.listing.Images, nip99.Image{URL: value, Tag: "image"})
	case "imeta":
		r.mediaInfo(tag[1:])
	}
}

// mediaInfo reads an imeta's fields.
func (r *docReader) mediaInfo(fields []string) {
	image, urls, hashes, isWell := nip99.Image{Tag: "imeta"}, 0, 0, true
	for _, field := range fields {
		info := r.forms.info.FindStringSubmatch(field)
		if info == nil {
			isWell = false
			continue
		}
		switch info[1] {
		case "url":
			urls++
			image.URL = info[2]
		case "x":
			hashes++
			image.Hash = info[2]
		case "thumb", "image", "fallback":
			image.Alternates = append(image.Alternates, info[2])
		}
	}
	for _, address := range append([]string{image.URL}, image.Alternates...) {
		isWell = r.isPhoto(address) && isWell
	}
	if !isWell || urls != 1 || hashes > 1 {
		r.note("imeta", nip99.NotMediaInfo)
		return
	}
	r.listing.Images = append(r.listing.Images, image)
}

// byTheDoc reads event as Read's doc says: the listing it gives, with the fields that have a problem left out, the
// problems, and whether the patterns are sure of every photo's address.
func byTheDoc(forms forms, event nostr.Event) (nip99.Listing, nip99.Errors, bool) {
	r := docReader{forms: forms, listing: nip99.Listing{Description: event.Content}, given: map[string]bool{}}
	if event.Kind < 30000 || event.Kind > 39999 {
		r.note("kind", nip99.NotAddressable)
	} else {
		r.listing.Address = nostr.Address{Kind: event.Kind, PubKey: event.PubKey}
	}
	for _, tag := range event.Tags {
		if len(tag) < 2 {
			continue
		}
		if tag[0] == "d" && !r.given["d"] && r.listing.Address != (nostr.Address{}) {
			r.listing.Address.Identifier = tag[1]
		}
		r.tag(tag)
	}
	clear := map[string]func(){
		"d":            func() { r.listing.Address = nostr.Address{} },
		"title":        func() { r.listing.Title = "" },
		"summary":      func() { r.listing.Summary = "" },
		"location":     func() { r.listing.Location = "" },
		"published_at": func() { r.listing.Published = time.Time{} },
		"price":        func() { r.listing.Price = nip99.Price{} },
		"status":       func() { r.listing.Status = "" },
		"t":            func() { r.listing.Topics = nil },
		"g":            func() { r.listing.Cells = nil },
		"L":            func() { r.listing.Namespaces = nil },
		"l":            func() { r.listing.Labels = nil },
		"image":        func() { r.listing.Images = photosOf(r.listing.Images, "imeta") },
		"imeta":        func() { r.listing.Images = photosOf(r.listing.Images, "image") },
	}
	for _, problem := range r.problems {
		if leaveOut := clear[problem.Field]; leaveOut != nil {
			leaveOut()
		}
	}
	isUpTo := func(p nip99.FieldError) bool { return p.Field == "price_max" }
	switch {
	case r.listing.Price == (nip99.Price{}): // a price_max gives nothing beside no price, nor beside a malformed one
		r.problems = slices.DeleteFunc(r.problems, isUpTo)
	case !slices.ContainsFunc(r.problems, isUpTo):
		r.listing.Price.UpTo = r.upTo
	}
	return r.listing, r.problems, !r.unsure
}

// photosOf is the photos tag gave, nil for none.
func photosOf(images []nip99.Image, tag string) []nip99.Image {
	var kept []nip99.Image
	for _, image := range images {
		if image.Tag == tag {
			kept = append(kept, image)
		}
	}
	return kept
}

// tagsOf writes a listing's fields as NIP-99 and the kits give them, each field it gives as its tags, apart from
// the code.
func tagsOf(l nip99.Listing) [][]string {
	tags := [][]string{{"d", l.Address.Identifier}}
	for name, value := range map[string]string{"title": l.Title, "summary": l.Summary, "location": l.Location,
		"status": l.Status} {
		if value != "" {
			tags = append(tags, []string{name, value})
		}
	}
	if !l.Published.IsZero() {
		tags = append(tags, []string{"published_at", strconv.FormatInt(l.Published.Unix(), 10)})
	}
	if !l.Price.IsZero() {
		price := []string{"price", l.Price.Amount.String(), l.Price.Currency, l.Price.Frequency}
		tags = append(tags, slices.DeleteFunc(price, func(value string) bool { return value == "" }))
	}
	if !l.Price.UpTo.IsZero() {
		tags = append(tags, []string{"price_max", l.Price.UpTo.String()})
	}
	for _, spec := range l.Specs {
		tags = append(tags, append([]string{"spec", spec.Name}, spec.Values...))
	}
	for _, topic := range l.Topics {
		tags = append(tags, []string{"t", topic})
	}
	for _, cell := range l.Cells {
		tags = append(tags, []string{"g", cell})
	}
	for _, namespace := range l.Namespaces {
		tags = append(tags, []string{"L", namespace})
	}
	for _, label := range l.Labels {
		tags = append(tags, []string{"l", label.Value, label.Namespace})
	}
	for _, image := range l.Images {
		if image.Tag == "image" {
			tags = append(tags, []string{"image", image.URL})
			continue
		}
		info := []string{"imeta", "url " + image.URL}
		if image.Hash != "" {
			info = append(info, "x "+image.Hash)
		}
		for _, address := range image.Alternates {
			info = append(info, "fallback "+address)
		}
		tags = append(tags, info)
	}
	return tags
}

// FuzzRead reads any event a relay may hand it, from the event's JSON, as a listing, and holds Read to its doc, apart
// from the code (byTheDoc): the listing and the problems it gives are those the doc gives, in the doc's order, and
// every photo's address starts as an http or https URL with a host and no user does; the listing's fields, written as
// NIP-99 and the kits give them, read back as the same listing with no problem; and reading allocates no more than the
// event's size allows. Its seeds hold every event a unit test reads.
func FuzzRead(f *testing.F) {
	forms := newForms()
	testkit.CheckSeeds(f, f.Name())
	f.Fuzz(func(t *testing.T, raw []byte) {
		event, err := nostr.ParseEvent(raw)
		if err != nil {
			return
		}
		var got nip99.Listing
		// Each tag costs a listing's field a few words, and each photo's address a parsed URL.
		if grown := testkit.Measure(func() { got, err = nip99.Read(event) }).Bytes; grown > uint64(64*len(raw)+64<<10) {
			t.Errorf("reading an event of %d bytes allocated %d bytes", len(raw), grown)
		}
		problems, _ := err.(nip99.Errors)
		if err != nil && len(problems) == 0 {
			t.Fatalf("Read gave the error %v, want nip99.Errors", err)
		}
		want, wantProblems, sure := byTheDoc(forms, event)
		if !sure {
			// The patterns can't tell whether some address is a URL, so Read says which photos the event gives.
			isPhotos := func(p nip99.FieldError) bool { return p.Field == "image" || p.Field == "imeta" }
			problems, wantProblems = slices.DeleteFunc(slices.Clone(problems), isPhotos),
				slices.DeleteFunc(wantProblems, isPhotos)
			want.Images = got.Images
		}
		if !reflect.DeepEqual(got, want) || !slices.Equal(problems, wantProblems) {
			t.Errorf("Read gave %+v, %v\nwant %+v, %v", got, problems, want, wantProblems)
		}
		for _, image := range got.Images {
			for _, address := range append([]string{image.URL}, image.Alternates...) {
				if !forms.anyURL.MatchString(address) {
					t.Errorf("Read took %q as a photo's address", address)
				}
			}
		}
		again, err := nip99.Read(nostr.Event{PubKey: event.PubKey, Kind: 30402, Tags: tagsOf(got), Content: event.Content})
		again.Address = got.Address
		if err != nil || !reflect.DeepEqual(again, got) {
			t.Errorf("Read gave %+v, which written again reads back as %+v, %v", got, again, err)
		}
	})
}

// FuzzParseAmount reads any text as an amount and holds ParseAmount to its doc, apart from the code: it takes one or
// more digits with no leading zero but a lone one's, then perhaps a point and one or more digits, in at most 32
// characters, and no other text; and an amount it takes keeps its text, counts its digits, and compares with another
// as math/big's exact fractions do. Its seeds hold every text a unit test reads.
func FuzzParseAmount(f *testing.F) {
	pattern := newForms().amount
	testkit.CheckSeeds(f, f.Name())
	f.Fuzz(func(t *testing.T, raw []byte) {
		text := string(raw)
		amount, err := nip99.ParseAmount(text)
		digits := pattern.FindStringSubmatch(text)
		if takes := digits != nil && len(text) <= 32; takes != (err == nil) || !takes && err != nip99.ErrAmount {
			t.Fatalf("ParseAmount(%q) = %v, %v", text, amount, err)
		}
		if err != nil {
			if !amount.IsZero() {
				t.Errorf("ParseAmount(%q) gave %v with its refusal", text, amount)
			}
			return
		}
		if amount.String() != text || amount.IsZero() || amount.WholeDigits() != len(digits[1]) ||
			amount.Decimals() != len(digits[2]) {
			t.Errorf("ParseAmount(%q) = %v, of %d digits and %d decimals", text, amount, amount.WholeDigits(),
				amount.Decimals())
		}
		exact, _ := new(big.Rat).SetString(text)
		for _, other := range []string{"0", "0.5", "1", "1.50", "9.99", "10", "1500.50", strings.Repeat("9", 32),
			digits[1], digits[1] + ".0", digits[1] + ".5"} {
			beside, err := nip99.ParseAmount(other)
			if err != nil {
				continue // longer than an amount may be
			}
			exactOther, _ := new(big.Rat).SetString(other)
			if got, want := amount.Compare(beside), exact.Cmp(exactOther); got != want || beside.Compare(amount) != -want {
				t.Errorf("%s against %s: got %d, and %d the other way; want %d", text, other, got,
					beside.Compare(amount), want)
			}
		}
	})
}
