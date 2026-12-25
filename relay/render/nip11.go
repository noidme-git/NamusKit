package render

import (
	"encoding/json"
	"fmt"
	"time"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/nip11"
)

// nip11Document renders the relay's NIP-11 document, through package nip11, from the instance's text and the limits
// the render set: the gate in front of strfry serves it.
func nip11Document(where layout, text instance.NIP11, limits nip11.Limitation) (File, error) {
	document := nip11.Document{Name: text.Name, Description: text.Description, Contact: text.Contact,
		Limitation: limits}
	data, err := json.Marshal(document)
	if err != nil {
		return File{}, fmt.Errorf("render: the relay's NIP-11 document: %w", err)
	}
	return File{Path: onHost(where.nip11()), Mode: readable, Data: append(data, '\n')}, nil
}

// limitationOf is what the relay publishes of the limits it keeps: the gate budget's, as package budget publishes
// them, with strfry's caps where the budget leaves one off; strfry's bounds on an event and a message, which are the
// write policy's where it bounds every kind it takes; the policy's bound on content, where it bounds every kind it
// takes; and its buckets, where a rate paces every event a client sends.
func limitationOf(gateBudget budget.Limits, caps readCaps, events eventLimits, p policyLimits) nip11.Limitation {
	limits := gateBudget.Limitation()
	for _, read := range []struct {
		published *int
		strfrys   int
	}{
		{&limits.MaxSubscriptions, caps.subscriptions}, {&limits.MaxLimit, caps.maxLimit},
		{&limits.DefaultLimit, caps.maxLimit}, {&limits.MaxFilters, caps.filters},
	} {
		if *read.published == 0 {
			*read.published = read.strfrys
		}
	}
	limits.MaxMessageLength = int(events.messageBytes)
	limits.MaxEventTags = int(events.tags)
	limits.CreatedAtLowerLimit = time.Duration(events.oldest) * time.Second
	limits.CreatedAtUpperLimit = time.Duration(events.newerThan) * time.Second
	if content, isBounded := boundOf(p.content, p.taken, anyKind).published(); isBounded {
		limits.MaxContentLength = int(content)
	}
	if p.network != nil {
		limits.WritesPerNetwork = nip11.WriteBucket{Burst: p.network.Burst, RefillPerSecond: p.network.PerSecond}
	}
	if p.key != nil {
		limits.WritesPerKey = nip11.WriteBucket{Burst: p.key.Burst, RefillPerSecond: p.key.PerSecond}
	}
	return limits
}
