package content

import "github.com/noidme-git/NamusKit/relay/strict"

// What the rule's constructor refuses its options with, beside strict's, profile's and access's own problems, and a
// screen's document's problem as package detect gives it, with where in the document it is. None repeats a value.
const (
	// NoScreen is options with no screen: the text screen document the rule reads with.
	NoScreen strict.Problem = "no screen: the text screen document the rule reads with"
	// ScreenNotAFile is a screen that names one of the profile's sets, which holds lines of text, not a document.
	ScreenNotAFile strict.Problem = "a screen that is a set: a screen is a document in a list file beside the profile"
	// NoFields is options that read nothing, which would give no opinion on any event.
	NoFields strict.Problem = "no fields: what the rule reads of the events of each kind"
	// NoKinds is an entry of fields with no kinds.
	NoKinds strict.Problem = "no kinds"
	// BadKind is a kind outside 0 to 65,535.
	BadKind strict.Problem = "a kind outside 0 to 65,535"
	// RepeatedKind is a kind an earlier entry of fields lists, or the same one does already.
	RepeatedKind strict.Problem = "a kind the rule's fields list twice"
	// NothingRead is an entry of fields that reads neither content, nor tags, nor metadata.
	NothingRead strict.Problem = "an entry that reads nothing: its kinds' content, tags or metadata"
	// ContentAndMetadata is an entry of fields that reads both content and metadata, which is read from the content.
	ContentAndMetadata strict.Problem = "content and metadata both: metadata is read from the content"
	// BadField is a tag or a key a reason can't name as its field: lowercase letters, digits, "_" and "-".
	BadField strict.Problem = `a field a reason can't name: lowercase letters, digits, "_" and "-"`
	// RepeatedField is a field an entry of fields reads already, such as a tag named "content" beside the content.
	RepeatedField strict.Problem = "a field the entry reads already"
	// NoActions is options that say nothing of what to do with any class.
	NoActions strict.Problem = "no actions: what the rule does with each class"
	// NoClasses is an action with no classes.
	NoClasses strict.Problem = "no classes"
	// BadClass is a class a rule can't be named for: lowercase letters, digits, "." and "-", as the screen names them.
	BadClass strict.Problem = `a class other than lowercase letters, digits, "." and "-"`
	// RepeatedClass is a class an earlier action names, or the same one does already.
	RepeatedClass strict.Problem = "a class the rule's actions name twice"
	// ReservedClass is a class that takes the name of one of the rule's own answers, which a finding of it would answer
	// as: its refusal of metadata it can't read whole, "metadata", or its hold of an event its screen didn't read whole,
	// "unscreened".
	ReservedClass strict.Problem = `a class named as one of the rule's own answers: "metadata" or "unscreened"`
	// UnknownAction is an action other than reject, shadow, hold and flag, exactly as they're written, or none.
	UnknownAction strict.Problem = "an action other than reject, shadow, hold and flag"
	// NoDrafts is a flag in a program that takes no ticket drafts from the rule, as Register says.
	NoDrafts strict.Problem = "a flag, in a program that takes no ticket drafts"
	// WordsOnlyOnReject are words on an action other than reject, which no sender reads.
	WordsOnlyOnReject strict.Problem = "words on an action other than reject, whose words no sender reads"
	// NoClock is a flag with no clock class for its drafts.
	NoClock strict.Problem = "a flag with no clock class"
	// ClockOnlyOnFlag is a clock class on an action other than flag, which opens no drafts.
	ClockOnlyOnFlag strict.Problem = "a clock class on an action other than flag"
	// BadClock is a clock class a draft can't name: lowercase letters, digits, "." and "-".
	BadClock strict.Problem = `a clock class other than lowercase letters, digits, "." and "-"`
	// UnknownField is an action's field that no entry of the rule's fields reads.
	UnknownField strict.Problem = "a field the rule doesn't read"
)
