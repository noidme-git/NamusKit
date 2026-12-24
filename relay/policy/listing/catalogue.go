package listing

import (
	"errors"
	"slices"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// NoCatalogue is a Catalogue rule with no catalogue: what NewCatalogue refuses, beside NoKinds.
const NoCatalogue strict.Problem = "no catalogue"

// CatalogueConfig configures a Catalogue rule. Its fields' JSON names are its options' in a profile, but for the
// catalogue, which a profile names by its file ("file": "@catalogue") and its builder parses.
type CatalogueConfig struct {
	// ID names the rule in its chain; "catalogue" when it's empty.
	ID string `json:"id"`
	// Kinds are the kinds of the listings it reads.
	Kinds []nostr.Kind `json:"kinds"`
	// Catalogue is the marketplace's catalogue, parsed.
	Catalogue *catalogue.Catalogue `json:"-"`
	// Words are its refusals' words; each left empty is the rule's own.
	Words CatalogueWords `json:"words"`
}

// CatalogueWords are a Catalogue rule's refusals' words.
type CatalogueWords struct {
	// Category refuses topics that aren't one leaf and its ancestors: "not one category and its parents".
	Category string `json:"category"`
	// Label refuses a label the category doesn't take: "a label the category doesn't take".
	Label string `json:"label"`
	// Required refuses a listing without a required label: "a required label is missing".
	Required string `json:"required"`
}

// Catalogue is the rule that takes a listing only in one leaf of the catalogue, with its ancestors, as its topics (t),
// and its labels about itself only in the catalogue's namespace (L and l), each one the category takes, with every
// required one there. It refuses, as invalid:
//
//   - with "<id>.category" at t: topics that aren't the leaf and its ancestors, each once (catalogue.Catalogue.Leaf),
//     or an empty topic;
//   - with "<id>.label" at l: a namespace (L) or a label's namespace (l, its mark, or "ugc" with none) other than
//     the catalogue's, labels with no L naming it, an empty one, or a label the category doesn't take
//     (catalogue.ErrLabel);
//   - with "<id>.required" at l: a required attribute with no label (catalogue.ErrRequired).
type Catalogue struct {
	rule
	catalogue *catalogue.Catalogue
	words     CatalogueWords
}

// The words a Catalogue rule gives when its configuration gives none.
const (
	defaultCategoryWords = "not one category and its parents"
	defaultLabelWords    = "a label the category doesn't take"
	defaultRequiredWords = "a required label is missing"
)

// NewCatalogue makes a Catalogue rule. It refuses, as a strict.Errors, a configuration with no kinds (NoKinds, at
// $.kinds) or no catalogue (NoCatalogue, at $.file).
func NewCatalogue(c CatalogueConfig) (*Catalogue, error) {
	var refusals strict.Collector
	r := newRule(c.ID, "catalogue", c.Kinds, &refusals)
	if c.Catalogue == nil {
		refusals.Refuse("$.file", NoCatalogue)
	}
	if err := refusals.Err(); err != nil {
		return nil, err
	}
	words := CatalogueWords{
		Category: or(c.Words.Category, defaultCategoryWords),
		Label:    or(c.Words.Label, defaultLabelWords),
		Required: or(c.Words.Required, defaultRequiredWords),
	}
	return &Catalogue{rule: r, catalogue: c.Catalogue, words: words}, nil
}

// Check refuses a listing of the rule's kinds whose topics or labels the catalogue doesn't take, and has no opinion
// on any other event.
func (r *Catalogue) Check(in policy.Input, _ policy.Facts) (policy.Verdict, bool) {
	if !r.reads(in.Event.Kind) {
		return policy.Verdict{}, false
	}
	l, err := nip99.Read(in.Event)
	faults, _ := errors.AsType[nip99.Errors](err)
	category, isLeaf := r.catalogue.Leaf(l.Topics)
	if _, bad := faults.Of("t"); bad || !isLeaf {
		return r.refuse(r.words.Category, "category", "t")
	}
	namespace := r.catalogue.Namespace()
	_, badNamespace := faults.Of("L")
	_, badLabel := faults.Of("l")
	values := make([]string, 0, len(l.Labels))
	for _, label := range l.Labels {
		badLabel = badLabel || label.Namespace != namespace
		values = append(values, label.Value)
	}
	for _, named := range l.Namespaces {
		badNamespace = badNamespace || named != namespace
	}
	// NIP-32: an L names the namespace of the labels marked with it.
	if badNamespace || badLabel || len(values) > 0 && !slices.Contains(l.Namespaces, namespace) {
		return r.refuse(r.words.Label, "label", "l")
	}
	switch category.CheckLabels(values) {
	case nil:
		return policy.Verdict{}, false
	case catalogue.ErrRequired:
		return r.refuse(r.words.Required, "required", "l")
	default:
		return r.refuse(r.words.Label, "label", "l")
	}
}
