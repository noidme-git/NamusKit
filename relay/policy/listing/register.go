package listing

import (
	"errors"
	"reflect"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Register adds the package's rules to r, by the names a profile gives them: "geochain", "mediaurls", "catalogue"
// and "price". A rule's options are its configuration's fields, by their JSON names (GeoChainConfig, MediaURLsConfig,
// CatalogueConfig and PriceConfig), but for the catalogue a Catalogue and a Price check listings against, which is
// inForce: the program's catalogue in force, or nil when it has none, so a profile that names either rule doesn't
// build. A profile never names a catalogue of its own. The program reads its catalogue, keeps an older edition from
// replacing a newer one (catalogue.Parse's atLeast), and makes its Registry with Register again as the edition in
// force changes, so each chain it builds checks every listing against one edition.
//
// Its constructors refuse, each at its path under the rule's options, every fault they find at once: what each New
// function refuses, and words that aren't one line a client reads, at their path under $.words (profile.BadWords).
func Register(r *profile.Registry, inForce *catalogue.Catalogue) {
	r.Add("geochain", func(o *profile.Options) policy.Rule {
		var options GeoChainConfig
		if !o.Decode(&options) {
			return nil
		}
		checkWords(o, options.Words)
		rule, err := NewGeoChain(options)
		return made(o, rule, err)
	})
	r.Add("mediaurls", func(o *profile.Options) policy.Rule {
		var options MediaURLsConfig
		if !o.Decode(&options) {
			return nil
		}
		checkWords(o, options.Words)
		rule, err := NewMediaURLs(options)
		return made(o, rule, err)
	})
	r.Add("catalogue", func(o *profile.Options) policy.Rule {
		var options CatalogueConfig
		if !o.Decode(&options) {
			return nil
		}
		checkWords(o, options.Words)
		options.Catalogue = inForce
		rule, err := NewCatalogue(options)
		return made(o, rule, err)
	})
	r.Add("price", func(o *profile.Options) policy.Rule {
		var options PriceConfig
		if !o.Decode(&options) {
			return nil
		}
		checkWords(o, options.Words)
		options.Catalogue = inForce
		rule, err := NewPrice(options)
		return made(o, rule, err)
	})
}

// checkWords checks each of the words a rule's options give, a struct of strings such as GeoChainWords, at $.words
// and its field's JSON name, as a reason's words (profile.Options.Words). Those left empty are the rule's own.
func checkWords(o *profile.Options, words any) {
	value := reflect.ValueOf(words)
	for index := range value.NumField() {
		if given := value.Field(index).String(); given != "" {
			o.Words("$.words."+value.Type().Field(index).Tag.Get("json"), given)
		}
	}
}

// made is the rule a New function made from a rule's options, or, when it refused them, nil, with each of its
// refusals recorded at its path under the options. Build runs no rule whose options it refused.
func made[R policy.Rule](o *profile.Options, rule R, err error) policy.Rule {
	if err == nil {
		return rule
	}
	refusals, _ := errors.AsType[strict.Errors](err)
	for _, refusal := range refusals {
		o.Refuse(refusal.Path, refusal.Problem)
	}
	return nil
}
