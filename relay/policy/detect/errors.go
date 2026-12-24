package detect

// Problem is what's wrong at a place in a text screen's document, named as the kit names it (its DocumentProblem's
// raw value), so a relay and an app refuse a document in the same words.
type Problem string

// The problems a document can have.
const (
	// Malformed is a document that isn't one strict JSON document: not JSON, a key repeated in an object, a byte
	// order mark, a lone surrogate, bytes that aren't UTF-8, a number a double can't hold, arrays and objects nested
	// more than 128 deep, or anything after the document.
	Malformed Problem = "malformed"
	// NewerVersion is a "v" newer than the format's version this package reads, 1.
	NewerVersion Problem = "newerVersion"
	// MissingKey is a key the format requires that isn't there.
	MissingKey Problem = "missingKey"
	// UnexpectedKey is a key the format doesn't have there.
	UnexpectedKey Problem = "unexpectedKey"
	// WrongType is a value of the wrong kind: not a string, a whole number, an array or an object where one is
	// needed.
	WrongType Problem = "wrongType"
	// OutOfRange is a number outside the range its key allows.
	OutOfRange Problem = "outOfRange"
	// InvalidName is an ID, a class or a list's name that isn't lowercase ASCII letters and digits in words joined by
	// single "." or "-", at most 64 bytes.
	InvalidName Problem = "invalidName"
	// InvalidValue is a string its key can't take, such as a host that isn't one, or an entry with no words.
	InvalidValue Problem = "invalidValue"
	// UnknownDetectorType is a detector type the format doesn't have.
	UnknownDetectorType Problem = "unknownDetectorType"
	// RepeatedID is a detector's ID that an earlier detector has.
	RepeatedID Problem = "repeatedID"
	// UnknownList is a list a detector names that the document doesn't hold.
	UnknownList Problem = "unknownList"
)

// DocumentError is why a text screen's document is refused: the first problem the kit's own reader finds, and where
// it is.
type DocumentError struct {
	// Path is where the problem is, as a JSON Pointer (RFC 6901) into the document, such as /detectors/0/minRun or
	// /lists/numbers.en/3/value; empty for the whole document. A missing key's path is where the key would be.
	Path string
	// Problem is what's wrong there.
	Problem Problem
}

// Error gives the problem and where it is, for the operator who wrote the document.
func (e *DocumentError) Error() string {
	if e.Path == "" {
		return "text screen document: " + string(e.Problem)
	}
	return "text screen document: " + string(e.Problem) + " at " + e.Path
}
