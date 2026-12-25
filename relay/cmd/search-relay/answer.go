package main

import (
	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/search/index"
	"github.com/noidme-git/NamusKit/relay/search/query"
)

// answer gives the replies to message, one message a client sent on a connection whose share of the read budget is
// spend, in the order they go:
//
//   - for a REQ, the events each filter finds, in the order its search asks for, each filter served at most the
//     profile's maxLimit events, and each event once, for the first filter that finds it; then its EOSE. Every event
//     is sent in the bytes the relay stored it as, never written again. Nothing follows the EOSE: a search has no live
//     updates, so no subscription outlives it;
//   - for a COUNT (NIP-45), how many listings its filters find together, each once;
//   - for a CLOSE, nothing, as no subscription is open;
//   - for an EVENT, its refusal, as the relay takes none;
//   - for a request that's refused, as the read budget, the search's parser or the index refuse one, a CLOSED of its
//     subscription, and no event, whichever of its filters is refused; and for a message the relay can't read, or
//     doesn't take, a NOTICE, unless it's a request whose subscription the relay read, which a CLOSED refuses.
//
// The budget decides each REQ and COUNT before it's searched (budget.Connection's Read and Count), so one it refuses
// costs the relay no search, and spends nothing of the budget. A refusal is in the profile's words, or the relay's or
// its budget's, naming its rule as the profile says, and never repeats what the message held. Beside the replies,
// answer gives the count of what it did (counterNames): what it served, or its refusal's; none for a CLOSE. A fault
// writing a reply is one in the relay itself, which answer returns, with the replies before it.
func (g *generation) answer(message []byte, spend *budget.Connection) ([][]byte, string, error) {
	read, err := nostr.ParseClientMessage(message)
	switch {
	case err != nil && read.Subscription != "":
		return g.closed(read.Subscription, badFilter, "")
	case err != nil:
		return g.notice(unreadable)
	}
	switch read.Type {
	case nostr.MessageRequest:
		return g.request(read, spend)
	case nostr.MessageCount:
		return g.count(read, spend)
	case nostr.MessageClose:
		return nil, "", nil
	case nostr.MessageEvent:
		out := replies{did: refusedCount(string(readOnly))}
		out.add(nostr.OKMessage(read.Event.ID, false, g.profile.reasons.reason(readOnly, "")))
		return out.done()
	}
	return g.notice(unsupported)
}

// request answers a REQ, once spend's budget lets it read: every filter's search first, and then, when none is
// refused, the events they found and the EOSE; or the CLOSED of the budget's refusal, or of the first search refused.
// Its subscription ends with its answer, as a search has no live updates.
func (g *generation) request(read nostr.ClientMessage, spend *budget.Connection) ([][]byte, string, error) {
	if decision := spend.Read(read.Subscription, read.Filters...); decision.Refusal != "" {
		return g.refusedRead(read.Subscription, decision)
	}
	defer spend.Close(read.Subscription)
	queries, refused, field := g.queries(read.Filters, true)
	if refused != "" {
		return g.closed(read.Subscription, refused, field)
	}
	pages := make([]index.Page, 0, len(queries))
	for _, q := range queries {
		page, err := g.index.Search(q)
		if err != nil {
			refused, field := refusalOf(err)
			return g.closed(read.Subscription, refused, field)
		}
		pages = append(pages, page)
	}
	out := replies{did: countRequests}
	sent := map[string]bool{}
	for _, page := range pages {
		for at, score := range page.Scores {
			if sent[score.ID] {
				continue
			}
			sent[score.ID] = true
			out.add(nostr.StoredEventMessage(read.Subscription, page.Events[at]))
		}
	}
	out.add(nostr.EndOfStoredMessage(read.Subscription))
	return out.done()
}

// count answers a COUNT, once spend's budget lets it read: how many listings its filters find together; or the
// CLOSED of the budget's refusal, or of the first search refused.
func (g *generation) count(read nostr.ClientMessage, spend *budget.Connection) ([][]byte, string, error) {
	if decision := spend.Count(read.Filters...); decision.Refusal != "" {
		return g.refusedRead(read.Subscription, decision)
	}
	queries, refused, field := g.queries(read.Filters, false)
	if refused != "" {
		return g.closed(read.Subscription, refused, field)
	}
	tally, err := g.index.Count(queries...)
	if err != nil {
		refused, field := refusalOf(err)
		return g.closed(read.Subscription, refused, field)
	}
	out := replies{did: countCounted}
	out.add(nostr.CountResultMessage(read.Subscription, tally.Docs))
	return out.done()
}

// queries reads each of filters as a search, in order, each filter's limit, when served, made what it's served
// (budget.Limits.ServedLimit, always bounded by the profile's maxLimit); or gives the refusal of the first the parser
// refuses, and the extension it's about.
func (g *generation) queries(filters []nostr.Filter, served bool) ([]query.Query, refusal, string) {
	queries := make([]query.Query, 0, len(filters))
	for _, filter := range filters {
		q, err := g.profile.parser.Parse(filter)
		if err != nil {
			refused, field := refusalOf(err)
			return nil, refused, field
		}
		if served {
			limit, _ := g.profile.limits.ServedLimit(filter)
			q.Filter.Limit = &limit
		}
		queries = append(queries, q)
	}
	return queries, "", ""
}

// closed is the CLOSED that refuses the request of subscription with r, about the extension field.
func (g *generation) closed(subscription string, r refusal, field string) ([][]byte, string, error) {
	out := replies{did: refusedCount(string(r))}
	out.add(nostr.ClosedMessage(subscription, g.profile.reasons.reason(r, field)))
	return out.done()
}

// refusedRead is the CLOSED that refuses the read of subscription with d, the budget's decision.
func (g *generation) refusedRead(subscription string, d budget.Decision) ([][]byte, string, error) {
	out := replies{did: refusedCount(string(d.Refusal))}
	out.add(nostr.ClosedMessage(subscription, g.profile.reasons.budget(d)))
	return out.done()
}

// notice is the NOTICE that refuses a message naming no subscription with r.
func (g *generation) notice(r refusal) ([][]byte, string, error) {
	out := replies{did: refusedCount(string(r))}
	out.add(nostr.NoticeMessage(g.profile.reasons.reason(r, "")))
	return out.done()
}

// replies gathers a message's replies, in order, up to the first fault writing one, which it keeps, and the count of
// what the answer did. A fault is one in the relay itself, as what a reply is written from was checked before, when
// the relay stored an event or loaded its profile.
type replies struct {
	written [][]byte
	did     string
	err     error
}

// add keeps a reply, until a fault writing one: then it keeps that fault, and no reply after it, as the relay closes
// the connection once the replies before it are sent.
func (r *replies) add(reply []byte, err error) {
	switch {
	case r.err != nil:
	case err != nil:
		r.err = err
	default:
		r.written = append(r.written, reply)
	}
}

// done gives the replies kept, the count of what the answer did, and the first fault.
func (r *replies) done() ([][]byte, string, error) {
	return r.written, r.did, r.err
}
