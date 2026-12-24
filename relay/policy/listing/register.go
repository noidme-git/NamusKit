package listing

import (
	"errors"
	"reflect"
	"strings"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Register adds the package's rules to r, by the names a profile gives them: "geochain", "mediaurls", "catalogue"
// and "price". A rule's options are its configuration's fields, by their JSON names (GeoChainConfig, MediaURLsConfig,
// CatalogueConfig and PriceConfig), and a Catalogue's and a Price's name the catalogue's file beside the profile as
// "file", such as "@catalogue.json", which their constructors parse (catalogue.Parse) with atLeast: a catalogue of an
// older edition is refused, and 0 takes any. A program calls it once, as it makes the Registry it builds profiles
// with, so atLeast is fixed then: the edition in force as the program starts, such as one it kept from its last run.
// A profile built again later is checked against that edition, not against the editions built since, so keeping a
// restored older catalogue from replacing a newer one while the program runs is the program's.
//
// Its constructors refuse, each at its path under the rule's options, every fault they find at once: what each New
// function refuses; words that aren't one line a client reads, at their path under $.words (profile.BadWords); a
// file that names nothing (profile.UnknownReference), or one of the profile's sets, which is no catalogue
// (NoCatalogue); and what catalogue.Parse refuses in the catalogue, each at its path in the catalogue after the
// file's, as in $.rules[2].options.file.categories[3].parent.
func Register(r *profile.Registry, atLeast int) {
	r.Add("geochain", func(o *profile.Options) policy.Rule {
		var options GeoChainConfig
		if !o.Decode(&options) {
			return nil
		}
		checkWords(o, options.Words)
		rule, err := NewGeoChain(options)
		return made(o, rule, err, true)
	})
	r.Add("mediaurls", func(o *profile.Options) policy.Rule {
		var options MediaURLsConfig
		if !o.Decode(&options) {
			return nil
		}
		checkWords(o, options.Words)
		rule, err := NewMediaURLs(options)
		return made(o, rule, err, true)
	})
	r.Add("catalogue", func(o *profile.Options) policy.Rule {
		var options struct {
			CatalogueConfig
			File config.Ref `json:"file"`
		}
		if !o.Decode(&options) {
			return nil
		}
		checkWords(o, options.Words)
		var isRead bool
		options.Catalogue, isRead = readCatalogue(o, options.File, atLeast)
		rule, err := NewCatalogue(options.CatalogueConfig)
		return made(o, rule, err, isRead)
	})
	r.Add("price", func(o *profile.Options) policy.Rule {
		var options struct {
			PriceConfig
			File config.Ref `json:"file"`
		}
		if !o.Decode(&options) {
			return nil
		}
		checkWords(o, options.Words)
		var isRead bool
		options.Catalogue, isRead = readCatalogue(o, options.File, atLeast)
		rule, err := NewPrice(options.PriceConfig)
		return made(o, rule, err, isRead)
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

// readCatalogue parses the catalogue file names, at $.file under o's options. It gives no catalogue, and true, when
// file names nothing or one of the profile's sets, for the rule's New function to refuse as NoCatalogue; and no
// catalogue, and false, when it has refused the file already: one there isn't, or what catalogue.Parse refuses in it.
func readCatalogue(o *profile.Options, file config.Ref, atLeast int) (*catalogue.Catalogue, bool) {
	if file == (config.Ref{}) {
		return nil, true
	}
	found, isFound := o.Reference("$.file", file)
	switch {
	case !isFound:
		return nil, false
	case found.Set != "":
		return nil, true
	}
	c, err := catalogue.Parse(found.Data, atLeast)
	if err == nil {
		return c, true
	}
	refusals, isErrors := errors.AsType[strict.Errors](err)
	if !isErrors {
		o.Refuse("$.file", strict.ValueRefused)
	}
	for _, refusal := range refusals {
		o.Refuse("$.file"+strings.TrimPrefix(refusal.Path, "$"), refusal.Problem)
	}
	return nil, false
}

// made is the rule a New function made from a rule's options, or, when it refused them, nil, with each of its
// refusals recorded at its path under the options; but for NoCatalogue when the catalogue's file was refused
// already, so isRead is false. Build runs no rule whose options it refused.
func made[R policy.Rule](o *profile.Options, rule R, err error, isRead bool) policy.Rule {
	if err == nil {
		return rule
	}
	refusals, _ := errors.AsType[strict.Errors](err)
	for _, refusal := range refusals {
		if isRead || refusal.Problem != NoCatalogue {
			o.Refuse(refusal.Path, refusal.Problem)
		}
	}
	return nil
}
