package plugin

import (
	"bytes"
	"encoding/json"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
)

// The actions a reply gives, as the protocol writes them.
const (
	replyAccept       = "accept"
	replyReject       = "reject"
	replyShadowReject = "shadowReject"
)

// reply is a reply as the protocol writes it, its keys in the protocol's order.
type reply struct {
	ID     string `json:"id"`
	Action string `json:"action"`
	Msg    string `json:"msg,omitempty"`
}

// Reply is the line that answers the request for the event id names with v: a JSON object on one line, with the
// keys id, action and msg in that order, ended by a newline. id is the event's ID, as the request gave it, or empty
// for a line that named none.
//
//   - An acceptance is "accept".
//   - A refusal in silence is "shadowReject", with no msg: its sender is told the event was stored, and its reason
//     is for the relay's own counts.
//   - A refusal and a hold are "reject", with the verdict's reason as msg, which the sender reads: a hold refuses its
//     event for now, as one that waits for review.
//   - A verdict that is none of the four is "reject" too, so it keeps its event out.
//
// msg is left out when there is no reason. The text is written as it is, escaping only what JSON must: quotation
// marks, backslashes and control characters, and the line and paragraph separators, which a reason never holds.
func Reply(id string, v policy.Verdict) []byte {
	answer := reply{ID: id, Action: replyReject}
	switch v.Action {
	case policy.Accept:
		answer.Action = replyAccept
	case policy.ShadowReject:
		answer.Action = replyShadowReject
	default:
		if v.Reason != (nostr.Reason{}) {
			answer.Msg = v.Reason.String()
		}
	}
	var line bytes.Buffer
	encoder := json.NewEncoder(&line)
	encoder.SetEscapeHTML(false)
	_ = encoder.Encode(answer) // three strings into memory: nothing to fail
	return line.Bytes()
}
