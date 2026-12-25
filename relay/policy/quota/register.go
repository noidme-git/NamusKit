package quota

import (
	"errors"
	"reflect"

	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// AttestationAtGate is a hold's noAttest, which would hold the events of logins that weren't attested: a relay's
// requests to its write-policy plugin carry at most the key a client proved it holds (package plugin's Authed), often
// none, and never an attestation, so attestation is the gate's to check and require. Register refuses a profile that
// names it, whatever it gives, at its path.
const AttestationAtGate strict.Problem = "attestation is the gate's to check: a write policy never sees one"

// Register adds the package's rules to r, by the names a profile gives them: "quota" and "hold". A rule's options are
// its configuration's fields, by their JSON names (QuotaConfig and HoldConfig), read strictly: a misspelt option, or
// one in another case, is refused at its path, at any depth. Each quota reads the versions of its items with read, as
// NewQuota's does: the program's own reader of the events its profiles count, such as its listings' reader and
// catalogue, which names no categories when the program has none. A program calls it as it makes the Registry it
// builds a profile with. It panics when read's Published is nil, as a program that wires its rules wrong should fail
// at once.
//
// Its constructors refuse, each at its path under the rule's options, every fault they find at once: a hold's noAttest
// (AttestationAtGate, at $.when.noAttest), words that aren't one line a client reads, at their path under $.words
// (profile.BadWords), and what NewQuota and NewHold refuse.
func Register(r *profile.Registry, read Reader) {
	if read.Published == nil {
		panic("quota: Register needs a reader of published dates")
	}
	r.Add("quota", func(o *profile.Options) policy.Rule {
		var c QuotaConfig
		if !o.Decode(&c) {
			return nil
		}
		checkWords(o, c.Words)
		q, err := NewQuota(c, read)
		return made(o, q, err)
	})
	r.Add("hold", func(o *profile.Options) policy.Rule {
		var options holdOptions
		if !o.Decode(&options) {
			return nil
		}
		c := options.HoldConfig
		c.When = options.When.HoldWhen
		checkWords(o, c.Words)
		h, err := NewHold(c)
		return made(o, h, err)
	})
}

// holdOptions are a hold's options as a profile gives them: its configuration, whose when may name noAttest only to
// have it refused.
type holdOptions struct {
	HoldConfig
	When struct {
		HoldWhen
		NoAttest attestation `json:"noAttest"`
	} `json:"when"`
}

// attestation is a hold's noAttest, which a write policy can't run: it refuses every value, null too, with
// AttestationAtGate, so a profile that names it is refused at its path.
type attestation struct{}

// UnmarshalJSON refuses the value with AttestationAtGate, whatever it is.
func (*attestation) UnmarshalJSON([]byte) error {
	return AttestationAtGate
}

// checkWords checks each of the words a rule's options give, a struct of strings such as QuotaWords, at $.words and
// its field's JSON name, as a reason's words (profile.Options.Words). Those left empty are the rule's own.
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
