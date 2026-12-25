package monitor

import (
	"context"
	"encoding/json"
	"errors"

	"github.com/noidme-git/NamusKit/relay/pushclient"
	"github.com/noidme-git/NamusKit/relay/pushenv"
)

// longestResult is the longest result word of a push relay's answer an alert repeats.
const longestResult = 16

// Hello is a canary of a push relay, through client: it sends the push relay's hello, sealed as a phone seals a
// request, and passes when the relay's sealed answer opens and its result is "ok". A hello names no one: only a new
// request ID, the time and the operation. An answer that opens proves the route to the relay, that what's in front of
// it passes sealed bodies, and that the relay holds the key and labels client seals to; a result other than "ok",
// such as one that says this machine's clock is off or that the relay seals to a newer key, fails it. Make client with
// Tries set to 1, so each round sees one try's result. It returns ErrOptions for no name or no client.
func Hello(name string, client *pushclient.Client) (Canary, error) {
	if name == "" || client == nil {
		return Canary{}, ErrOptions
	}
	return Canary{Name: name, Check: func(ctx context.Context) error {
		answer, err := client.Send(ctx, "hello", nil)
		switch {
		case errors.Is(err, pushclient.ErrNoAnswer):
			return failed("the push relay didn't answer", err)
		case errors.Is(err, pushclient.ErrRefused):
			return failed("the push relay refused the hello", err)
		case errors.Is(err, pushenv.ErrAnswer):
			return failed("the push relay's answer doesn't open: it holds another key or labels, or isn't the relay",
				err)
		case err != nil:
			return failed("the hello wasn't sent", err)
		}
		var read struct {
			Result string `json:"result"`
		}
		switch {
		case json.Unmarshal(answer, &read) != nil:
			return failed("the push relay's answer isn't a JSON object", nil)
		case read.Result != "ok":
			return failed("the push relay answered the hello with "+resultWord(read.Result)+", not ok", nil)
		}
		return nil
	}}, nil
}

// resultWord is a push relay's result as an alert gives it: the word, when it's a short one of lowercase ASCII
// letters, digits and "-", as a push relay's results are; and "another result" for any other text, which an alert
// doesn't repeat.
func resultWord(result string) string {
	if result == "" || len(result) > longestResult {
		return "another result"
	}
	for _, c := range result {
		if (c < 'a' || c > 'z') && (c < '0' || c > '9') && c != '-' {
			return "another result"
		}
	}
	return result
}
