package shape_test

import "testing"

func TestRegisterAddsTheSixRulesWithStrictOptions(t *testing.T) {
	// Each rule's options are read strictly: a misspelt option, or one in another case, is refused at its path under
	// the rule's options, at whatever depth, and nothing else is said of them. A rule Register didn't add would be
	// refused as unregistered instead.
	tests := []struct {
		name  string
		rule  string
		wants string
	}{
		{"kinds", `{"rule": "kinds", "options": {"accept": [1], "word": "not taken"}}`,
			"$.rules[0].options.word: unknown key"},
		{"dates", `{"rule": "dates", "options": {"windows": [{"kinds": [1], "past": "1d", "ahaed": "1m"}]}}`,
			"$.rules[0].options.windows[0].ahaed: unknown key"},
		{"size", `{"rule": "size", "options": {"limits": [{"kinds": [1], "maxContent": {"codePoints": 10}}]}}`,
			"$.rules[0].options.limits[0].maxContent.codePoints: key in another case"},
		{"tags", `{"rule": "tags", "options": {"shapes": [
			{"kinds": [1], "tags": [{"name": "p", "value": {"hexx": 64}}]}]}}`,
			"$.rules[0].options.shapes[0].tags[0].value.hexx: unknown key"},
		{"expiry", `{"rule": "expiry", "options": {"windows": [{"kinds": [1], "words": {"passed": "gone"}}]}}`,
			"$.rules[0].options.windows[0].words.passed: unknown key"},
		{"deletion", `{"rule": "deletion", "options": {"target": [30402]}}`,
			"$.rules[0].options.target: unknown key"},
		{"deletion, in another case", `{"rule": "deletion", "options": {"ownonly": true}}`,
			"$.rules[0].options.ownonly: key in another case"},
		{"deletion's words", `{"rule": "deletion", "options": {"words": {"emtpy": "name what to delete"}}}`,
			"$.rules[0].options.words.emtpy: unknown key"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			checkRefusals(t, nil, []string{test.wants}, test.rule)
		})
	}
}
