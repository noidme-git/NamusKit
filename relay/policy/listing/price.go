package listing

import (
	"errors"
	"slices"
	"strconv"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// What NewPrice refuses a configuration with, beside NoKinds and NoCatalogue.
const (
	// NoCurrencies is a Price with no currency to take.
	NoCurrencies strict.Problem = "no currencies"
	// BadCurrency is a currency that isn't a code a price gives (nip99.ValidCurrency).
	BadCurrency strict.Problem = "a currency that isn't a code a price gives"
	// BadFrequency is a frequency that isn't a word a price gives (nip99.ValidFrequency).
	BadFrequency strict.Problem = "a frequency that isn't a word a price gives"
	// BadMaxDigits is a most digits below 1, which no amount meets: every amount has a digit before its point.
	BadMaxDigits strict.Problem = "a most digits below 1"
	// BadMaxDecimals is a most decimals below 0.
	BadMaxDecimals strict.Problem = "a most decimals below 0"
	// BadOutside is an outside other than hold.
	BadOutside strict.Problem = "an outside other than hold"
)

// outsideHold is the one thing a Price does with a price outside its band: hold the listing for review.
const outsideHold = "hold"

// defaultMaxDecimals is the most decimals a Price takes when its configuration gives none.
const defaultMaxDecimals = 2

// PriceConfig configures a Price. Its fields' JSON names are its options' in a profile, but for the catalogue, which
// a profile names by its file ("file": "@catalogue.json") and Register parses.
type PriceConfig struct {
	// ID names the rule in its chain; "price" when it's empty.
	ID string `json:"id"`
	// Kinds are the kinds of the listings it reads.
	Kinds []nostr.Kind `json:"kinds"`
	// Catalogue is the marketplace's catalogue, parsed: which categories require a price and which take none, and
	// the bands each expects its prices in.
	Catalogue *catalogue.Catalogue `json:"-"`
	// Currencies are the currencies a price may be in, each a code as a price gives one, matched as written, such as
	// "XYZ".
	Currencies []string `json:"currencies"`
	// Frequencies are how often a recurring price may be due, each a word as a price gives one, such as "month";
	// when it's empty, every price is paid once.
	Frequencies []string `json:"frequencies"`
	// MaxDigits is the most digits an amount may have before its point, so every amount is below 10 to the MaxDigits,
	// however many decimals it's written with: 10 takes up to 9999999999.99. When it's nil, the rule caps no amount
	// beyond the 32 characters package nip99 reads.
	MaxDigits *int `json:"maxDigits"`
	// MaxDecimals is the most digits an amount may have after its point, as written: 2 when it's nil, and 0 for whole
	// amounts only.
	MaxDecimals *int `json:"maxDecimals"`
	// Outside is what the rule does with a price outside its category's band: "hold", the rule's when it's empty,
	// holds the listing for review. No price is refused for being outside its band.
	Outside string `json:"outside"`
	// Words are its refusals' words; each left empty is the rule's own.
	Words PriceWords `json:"words"`
}

// PriceWords are a Price's refusals' words.
type PriceWords struct {
	// Form refuses a price that isn't as NIP-99 gives one: "a price isn't an amount, a currency and perhaps a
	// frequency".
	Form string `json:"form"`
	// Digits refuses an amount with more digits before its point than the rule takes: "a price has more digits than
	// accepted".
	Digits string `json:"digits"`
	// Decimals refuses an amount with more decimals than the rule takes: "a price has more decimals than accepted".
	Decimals string `json:"decimals"`
	// Currency refuses a currency the rule doesn't take: "a price's currency isn't accepted".
	Currency string `json:"currency"`
	// Frequency refuses a frequency the rule doesn't take: "a price's frequency isn't accepted".
	Frequency string `json:"frequency"`
	// Missing refuses a listing with no price in a category that requires one: "a price is required in this
	// category".
	Missing string `json:"missing"`
	// Unwanted refuses a price in a category that takes none: "this category takes no price".
	Unwanted string `json:"unwanted"`
}

// Price is the rule that takes a listing's price (NIP-99's price tag) only where the listing's category takes one,
// and only as the relay takes it: an amount, a plain decimal with at most the rule's digits before its point and its
// decimals after it; one of the rule's currencies; and, for a price that recurs, one of its frequencies. The
// catalogue says whether each category requires a price, takes one as an option, or takes none, and the band of
// prices it expects in each currency, its ends included. It refuses, as invalid, at price:
//
//   - with "<id>.form": a price that isn't an amount, a currency and perhaps a frequency, as package nip99 reads one,
//     or a price given twice;
//   - with "<id>.missing": no price, in a category that requires one;
//   - with "<id>.unwanted": a price, in a category that takes none;
//   - with "<id>.currency": a currency the rule doesn't take;
//   - with "<id>.frequency": a frequency the rule doesn't take;
//   - with "<id>.digits": an amount with more digits before its point than the rule takes;
//   - with "<id>.decimals": an amount with more digits after its point, as written, than the rule takes.
//
// A price outside its category's band in its currency is never refused, since a band says what a category's prices
// usually are, not what they may be. The rule holds the listing for review instead, with its ID as why
// (policy.HoldFor), as in "restricted: held for review [hold.price]". A category with no band in the price's currency
// holds nothing. A listing whose topics name no leaf of the catalogue has its price checked, but not against a
// category: the Catalogue rule refuses its topics.
type Price struct {
	rule
	catalogue   *catalogue.Catalogue
	currencies  []string
	frequencies []string
	maxDigits   int // 0 for no cap
	maxDecimals int
	words       PriceWords
}

// The words a Price gives when its configuration gives none.
const (
	defaultFormWords      = "a price isn't an amount, a currency and perhaps a frequency"
	defaultDigitsWords    = "a price has more digits than accepted"
	defaultDecimalsWords  = "a price has more decimals than accepted"
	defaultCurrencyWords  = "a price's currency isn't accepted"
	defaultFrequencyWords = "a price's frequency isn't accepted"
	defaultNoPriceWords   = "a price is required in this category"
	defaultUnwantedWords  = "this category takes no price"
)

// NewPrice makes a Price. It refuses, as a strict.Errors: no kinds (NoKinds, at $.kinds); no catalogue (NoCatalogue,
// at $.file); no currencies (NoCurrencies, at $.currencies), or one that isn't a code a price gives (BadCurrency, at
// its path); a frequency that isn't a word a price gives (BadFrequency, at its path); a most digits below 1
// (BadMaxDigits, at $.maxDigits); a most decimals below 0 (BadMaxDecimals, at $.maxDecimals); and an outside other
// than hold (BadOutside, at $.outside).
func NewPrice(c PriceConfig) (*Price, error) {
	var refusals strict.Collector
	r := newRule(c.ID, "price", c.Kinds, &refusals)
	if c.Catalogue == nil {
		refusals.Refuse("$.file", NoCatalogue)
	}
	if len(c.Currencies) == 0 {
		refusals.Refuse("$.currencies", NoCurrencies)
	}
	for index, currency := range c.Currencies {
		if !nip99.ValidCurrency(currency) {
			refusals.Refuse("$.currencies["+strconv.Itoa(index)+"]", BadCurrency)
		}
	}
	for index, frequency := range c.Frequencies {
		if !nip99.ValidFrequency(frequency) {
			refusals.Refuse("$.frequencies["+strconv.Itoa(index)+"]", BadFrequency)
		}
	}
	var maxDigits int
	if c.MaxDigits != nil {
		maxDigits = *c.MaxDigits
		if maxDigits < 1 {
			refusals.Refuse("$.maxDigits", BadMaxDigits)
		}
	}
	maxDecimals := defaultMaxDecimals
	if c.MaxDecimals != nil {
		maxDecimals = *c.MaxDecimals
	}
	if maxDecimals < 0 {
		refusals.Refuse("$.maxDecimals", BadMaxDecimals)
	}
	if c.Outside != "" && c.Outside != outsideHold {
		refusals.Refuse("$.outside", BadOutside)
	}
	if err := refusals.Err(); err != nil {
		return nil, err
	}
	words := PriceWords{
		Form:      or(c.Words.Form, defaultFormWords),
		Digits:    or(c.Words.Digits, defaultDigitsWords),
		Decimals:  or(c.Words.Decimals, defaultDecimalsWords),
		Currency:  or(c.Words.Currency, defaultCurrencyWords),
		Frequency: or(c.Words.Frequency, defaultFrequencyWords),
		Missing:   or(c.Words.Missing, defaultNoPriceWords),
		Unwanted:  or(c.Words.Unwanted, defaultUnwantedWords),
	}
	return &Price{rule: r, catalogue: c.Catalogue, currencies: slices.Clone(c.Currencies),
		frequencies: slices.Clone(c.Frequencies), maxDigits: maxDigits, maxDecimals: maxDecimals, words: words}, nil
}

// Check refuses a listing of the rule's kinds whose price its category or the rule doesn't take, holds one whose
// price is outside its category's band, and has no opinion on any other event.
func (r *Price) Check(in policy.Input, _ policy.Facts) (policy.Verdict, bool) {
	if !r.reads(in.Event.Kind) {
		return policy.Verdict{}, false
	}
	l, err := nip99.Read(in.Event)
	faults, _ := errors.AsType[nip99.Errors](err)
	if _, bad := faults.Of("price"); bad {
		return r.refuse(r.words.Form, "form", "price")
	}
	price := l.Price
	category, _ := r.catalogue.Leaf(l.Topics) // when the topics name no leaf, the zero Category: no need, no band
	switch {
	case price.IsZero() && category.Price == catalogue.PriceRequired:
		return r.refuse(r.words.Missing, "missing", "price")
	case price.IsZero():
		return policy.Verdict{}, false
	case category.Price == catalogue.PriceNone:
		return r.refuse(r.words.Unwanted, "unwanted", "price")
	case !slices.Contains(r.currencies, price.Currency):
		return r.refuse(r.words.Currency, "currency", "price")
	case price.Frequency != "" && !slices.Contains(r.frequencies, price.Frequency):
		return r.refuse(r.words.Frequency, "frequency", "price")
	case r.maxDigits > 0 && price.Amount.WholeDigits() > r.maxDigits:
		return r.refuse(r.words.Digits, "digits", "price")
	case price.Amount.Decimals() > r.maxDecimals:
		return r.refuse(r.words.Decimals, "decimals", "price")
	}
	band, hasBand := category.Band(price.Currency)
	if hasBand && (price.Amount.Compare(band.Min) < 0 || price.Amount.Compare(band.Max) > 0) {
		return policy.HoldFor(r.id), true
	}
	return policy.Verdict{}, false
}
