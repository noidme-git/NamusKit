package instance_test

import "strconv"

// quoted writes text as a JSON string.
func quoted(text string) string {
	return strconv.Quote(text)
}
