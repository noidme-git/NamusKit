// Package nip99 reads classified listings (NIP-99): the addressable events, kind 30402 and its drafts' 30403, whose
// tags say what is offered, for how much and where. It's the one reader of listings on a relay: the write policy's
// rules, the search index and the saved-search matcher all read a listing through Read, so they agree on what a
// listing says and on which listings are malformed.
//
// Read gives every field NIP-99 names (title, summary, published_at, location, price, status), the topics (t), the
// geohash cells (g), the labels (NIP-32's L and l) and the photos (image, and NIP-92's imeta), the event's content as
// the description, and two tags the kits write beside NIP-99's: a price's upper amount (price_max) and the values of
// its attributes (spec). It checks each field's shape, and nothing a relay's operator chooses: which kinds,
// currencies, cells, photo hosts or attributes a relay takes is its policy's to say.
//
// Pure value code: it keeps no state, does no I/O and logs nothing, and its errors name fields, never what they hold.
//
// Level: atom.
package nip99

import (
	"net/url"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/geohash"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Listing is a classified listing, as its event gives it. A field the event doesn't give, or gives malformed, is its
// zero value.
type Listing struct {
	// Address is the listing's address: its kind, its author and its d.
	Address nostr.Address
	// Title is the title tag's value.
	Title string
	// Summary is the summary tag's value: a short line about the listing.
	Summary string
	// Description is the event's content.
	Description string
	// Published is when the listing was first published, as its published_at tag says; the zero Time when it doesn't.
	Published time.Time
	// Location is the location tag's value: the place, in its seller's words.
	Location string
	// Price is the price tag's amount, currency and frequency; the zero Price when there's none.
	Price Price
	// Status is the status tag's value, such as "active" or "sold"; empty when there's none.
	Status string
	// Topics are the t tags' values, in the event's order.
	Topics []string
	// Cells are the g tags' geohash cells, in the event's order.
	Cells []string
	// Namespaces are the L tags' label namespaces (NIP-32), in the event's order.
	Namespaces []string
	// Labels are the l tags' labels, in the event's order.
	Labels []Label
	// Images are the photos' addresses, from image tags and from imeta's url fields, each imeta's with the hash and
	// the other addresses it gives, in the event's order: a photo given by both comes twice. image and imeta are two
	// fields: when one is malformed, only its photos are left out.
	Images []Image
	// Specs are the values the spec tags give the listing's attributes, in the event's order: a choice of several
	// options gives one spec for each.
	Specs []Spec
}

// Price is a listing's price: an amount, its currency, and how often it's due when it recurs.
type Price struct {
	// Amount is how much.
	Amount Amount
	// Currency is the currency, as written: a code of 3 to 8 ASCII letters and digits, as ISO 4217's are ("XYZ").
	Currency string
	// Frequency is how often the amount is due, such as "month"; empty for a price paid once.
	Frequency string
	// UpTo is the price's upper amount, for a price that's a range, from Amount up to UpTo, as its price_max tag
	// gives it; the zero Amount when it's none. The kits write it beside NIP-99's price, and it's read only beside a
	// price.
	UpTo Amount
}

// IsZero reports whether p is the zero Price, which no listing gives: a price read always has a currency.
func (p Price) IsZero() bool {
	return p == Price{}
}

// Label is one of a listing's labels (NIP-32).
type Label struct {
	// Value is the label.
	Value string
	// Namespace is its namespace: its l tag's mark, or "ugc" when it has none, as NIP-32 reads it.
	Namespace string
}

// unmarkedNamespace is the namespace of a label with no mark (NIP-32).
const unmarkedNamespace = "ugc"

// Spec is one spec tag: an attribute's name, and its value, as ["spec", name, value…] gives it. The kits write a
// value in its attribute's own form: a number, a day, an amount and its currency, an option, or true and false.
type Spec struct {
	// Name is the attribute's name, such as "frame".
	Name string
	// Values are its value's parts, one or more: "50" and "XYZ" for an amount.
	Values []string
}

// Image is one photo's address, and the tag that gave it.
type Image struct {
	// URL is the photo's address: an http or https URL, with a host and no user.
	URL string
	// Tag is the tag that gave it: "image", or "imeta" for an imeta's url field.
	Tag string
	// Hash is the photo's SHA-256, as its imeta's x field (NIP-94) writes it; empty when the imeta gives none, and
	// for an image tag.
	Hash string
	// Alternates are the photo's other addresses, which a client may load in its place: its imeta's thumb, image and
	// fallback fields (NIP-94), each such a URL too, in the tag's order; none for an image tag.
	Alternates []string
}

// The most a date may be, 2^53 − 1 seconds after 1970 began: the largest whole number every client reads exactly.
const largestDate = 1<<53 - 1

// The longest a word may be: a status or a price's frequency.
const longestWord = 32

// Read reads event as a listing. It gives what reads well in any case, and, when some field doesn't, an Errors that
// names each such field once, with the first problem found in it, in the order the event first gives them:
//
//   - kind: not an addressable kind (NotAddressable);
//   - d, title, summary, published_at, location, price, price_max and status: given more than once (Repeated);
//   - published_at: not a date in seconds, in decimal, with no sign and no leading zero, up to 2^53 − 1
//     (NotADate);
//   - price: not an amount (ParseAmount), a currency (ValidCurrency), and perhaps a frequency (ValidFrequency)
//     (NotAPrice);
//   - price_max: not an amount (NotAnAmount);
//   - status: not a status (ValidStatus), a word of 1 to 32 lowercase ASCII letters, digits and hyphens (NotAWord);
//   - t, L and l: an empty value, or an l's empty mark (Empty);
//   - g: not a geohash cell (NotACell);
//   - image: not an http or https URL, with a host and no user (NotAURL);
//   - imeta: not fields each a name, a space and a value, with one url field and at most one x, and its url, thumb,
//     image and fallback fields each such a URL (NotMediaInfo).
//
// A tag with only its name gives nothing, as relays read tags; values after those NIP-99 names are left unread, but
// for a price's, which has at most three. As the kits read them, a price_max belongs to its price: beside no price,
// or a malformed one, it gives nothing, neither an amount nor a problem; and a spec with no attribute's name or no
// value gives nothing.
func Read(event nostr.Event) (Listing, error) {
	r := reader{listing: Listing{Description: event.Content}}
	if event.Kind.Class() == nostr.Addressable {
		r.listing.Address, _ = event.Address()
	} else {
		r.fault("kind", NotAddressable)
	}
	r.seen = map[string]bool{}
	for _, tag := range event.Tags {
		if len(tag) < 2 {
			continue
		}
		r.read(tag[0], tag[1], tag[2:])
	}
	return r.result()
}

// reader reads one event's tags into a listing, noting each field's first fault.
type reader struct {
	listing Listing
	seen    map[string]bool // the single fields a tag has given
	upTo    Amount          // price_max's amount, which joins the price once every tag is read
	faults  Errors          // price_max's too, which stays only beside a price that reads well
}

// read reads one tag, named name, with its first value and the values after it.
func (r *reader) read(name, value string, rest []string) {
	switch name {
	case "d":
		r.once(name)
	case "title":
		r.single(name, value, &r.listing.Title)
	case "summary":
		r.single(name, value, &r.listing.Summary)
	case "location":
		r.single(name, value, &r.listing.Location)
	case "published_at":
		if r.once(name) {
			r.date(value)
		}
	case "price":
		if r.once(name) {
			r.price(value, rest)
		}
	case "price_max":
		if r.once(name) {
			r.upperAmount(value)
		}
	case "spec":
		if value != "" && len(rest) > 0 {
			r.listing.Specs = append(r.listing.Specs, Spec{Name: value, Values: slices.Clone(rest)})
		}
	case "status":
		if !r.once(name) {
			return
		}
		if !ValidStatus(value) {
			r.fault(name, NotAWord)
			return
		}
		r.listing.Status = value
	case "t":
		r.listing.Topics = r.text(name, value, r.listing.Topics)
	case "L":
		r.listing.Namespaces = r.text(name, value, r.listing.Namespaces)
	case "g":
		if !geohash.Valid(value) {
			r.fault(name, NotACell)
			return
		}
		r.listing.Cells = append(r.listing.Cells, value)
	case "l":
		r.label(value, rest)
	case "image":
		if !isPhotoURL(value) {
			r.fault(name, NotAURL)
			return
		}
		r.listing.Images = append(r.listing.Images, Image{URL: value, Tag: name})
	case "imeta":
		r.mediaInfo(append([]string{value}, rest...))
	}
}

// once reports whether name's tag is the first the event gives, and notes Repeated when it isn't.
func (r *reader) once(name string) bool {
	if r.seen[name] {
		r.fault(name, Repeated)
		return false
	}
	r.seen[name] = true
	return true
}

// single reads a field one tag gives, whatever its text.
func (r *reader) single(name, value string, field *string) {
	if r.once(name) {
		*field = value
	}
}

// text adds a tag's value to a field of many, unless it's empty.
func (r *reader) text(name, value string, field []string) []string {
	if value == "" {
		r.fault(name, Empty)
		return field
	}
	return append(field, value)
}

// date reads published_at's value.
func (r *reader) date(value string) {
	isDecimal := isDigits(value) && (len(value) == 1 || value[0] != '0')
	seconds, err := strconv.ParseInt(value, 10, 64)
	if !isDecimal || err != nil || seconds > largestDate {
		r.fault("published_at", NotADate)
		return
	}
	r.listing.Published = time.Unix(seconds, 0).UTC()
}

// price reads a price tag's amount, and its currency and frequency in rest.
func (r *reader) price(amountText string, rest []string) {
	amount, err := ParseAmount(amountText)
	isPrice := err == nil && (len(rest) == 1 || len(rest) == 2 && ValidFrequency(rest[1])) && ValidCurrency(rest[0])
	if !isPrice {
		r.fault("price", NotAPrice)
		return
	}
	r.listing.Price = Price{Amount: amount, Currency: rest[0]}
	if len(rest) == 2 {
		r.listing.Price.Frequency = rest[1]
	}
}

// upperAmount reads price_max's value.
func (r *reader) upperAmount(value string) {
	amount, err := ParseAmount(value)
	if err != nil {
		r.fault("price_max", NotAnAmount)
		return
	}
	r.upTo = amount
}

// label reads an l tag: its value, and its mark in rest when it has one.
func (r *reader) label(value string, rest []string) {
	namespace := unmarkedNamespace
	if len(rest) > 0 {
		namespace = rest[0]
	}
	if value == "" || namespace == "" {
		r.fault("l", Empty)
		return
	}
	r.listing.Labels = append(r.listing.Labels, Label{Value: value, Namespace: namespace})
}

// mediaInfo reads an imeta tag's fields (NIP-92) as one photo.
func (r *reader) mediaInfo(fields []string) {
	image, ok := readMediaInfo(fields)
	if !ok {
		r.fault("imeta", NotMediaInfo)
		return
	}
	r.listing.Images = append(r.listing.Images, image)
}

// readMediaInfo reads an imeta's fields as one photo: its url, its x, and its other addresses, NIP-94's thumb, image
// and fallback. It reports whether they're well formed: each field a name, a space and a value; one url and at most
// one x; and every address an http or https URL with a host and no user.
func readMediaInfo(fields []string) (Image, bool) {
	image, urls, hashes := Image{Tag: "imeta"}, 0, 0
	for _, field := range fields {
		name, value, _ := strings.Cut(field, " ")
		if name == "" || value == "" {
			return Image{}, false
		}
		switch name {
		case "url":
			image.URL = value
			urls++
		case "x":
			image.Hash = value
			hashes++
		case "thumb", "image", "fallback":
			if !isPhotoURL(value) {
				return Image{}, false
			}
			image.Alternates = append(image.Alternates, value)
		}
	}
	return image, urls == 1 && hashes <= 1 && isPhotoURL(image.URL)
}

// fault notes a problem with field, unless the field has one already.
func (r *reader) fault(field string, problem Problem) {
	if _, found := r.faults.Of(field); !found {
		r.faults = append(r.faults, FieldError{Field: field, Problem: problem})
	}
}

// result is the listing, with every field that had a fault left out, and the faults; no error when there are none.
func (r *reader) result() (Listing, error) {
	r.settleUpTo()
	if len(r.faults) == 0 {
		return r.listing, nil
	}
	l := r.listing
	for _, f := range r.faults {
		switch f.Field {
		case "d":
			l.Address = nostr.Address{}
		case "title":
			l.Title = ""
		case "summary":
			l.Summary = ""
		case "location":
			l.Location = ""
		case "published_at":
			l.Published = time.Time{}
		case "price":
			l.Price = Price{}
		case "status":
			l.Status = ""
		case "t":
			l.Topics = nil
		case "g":
			l.Cells = nil
		case "L":
			l.Namespaces = nil
		case "l":
			l.Labels = nil
		case "image", "imeta":
			l.Images = withoutTag(l.Images, f.Field)
		}
	}
	return l, r.faults
}

// settleUpTo gives what price_max gave, its amount or its fault, to a price that read well, and drops it beside any
// other, or none.
func (r *reader) settleUpTo() {
	_, isPriceBad := r.faults.Of("price")
	if r.listing.Price.IsZero() || isPriceBad {
		r.faults = slices.DeleteFunc(r.faults, func(f FieldError) bool { return f.Field == "price_max" })
	} else if _, isBad := r.faults.Of("price_max"); !isBad {
		r.listing.Price.UpTo = r.upTo
	}
}

// withoutTag is images without those tag gave, and nil when none is left, as for a listing with no photo.
func withoutTag(images []Image, tag string) []Image {
	kept := slices.DeleteFunc(images, func(image Image) bool { return image.Tag == tag })
	if len(kept) == 0 {
		return nil
	}
	return kept
}

// isWord reports whether text is a word: 1 to 32 lowercase ASCII letters, digits and hyphens.
func isWord(text string) bool {
	if text == "" || len(text) > longestWord {
		return false
	}
	for _, c := range []byte(text) {
		if !(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '-') {
			return false
		}
	}
	return true
}

// ValidCurrency reports whether text is a currency's code as a price gives it: 3 to 8 ASCII letters and digits, as
// ISO 4217's codes are ("XYZ") and those NIP-99 likens to them.
func ValidCurrency(text string) bool {
	if len(text) < 3 || len(text) > 8 {
		return false
	}
	for _, c := range []byte(text) {
		if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9') {
			return false
		}
	}
	return true
}

// ValidFrequency reports whether text is how often a price is due, as a price gives it: a word, 1 to 32 lowercase
// ASCII letters, digits and hyphens, such as "month".
func ValidFrequency(text string) bool {
	return isWord(text)
}

// ValidStatus reports whether text is a listing's status as its status tag gives it: a word, 1 to 32 lowercase
// ASCII letters, digits and hyphens, such as "active" or "sold".
func ValidStatus(text string) bool {
	return isWord(text)
}

// isPhotoURL reports whether text is an http or https URL with a host, more than a port alone, and no user.
func isPhotoURL(text string) bool {
	address, err := url.Parse(text)
	return err == nil && (address.Scheme == "https" || address.Scheme == "http") && address.Hostname() != "" &&
		address.User == nil && address.Opaque == ""
}
