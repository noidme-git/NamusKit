package main

import (
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/reload"
)

// draftTray keeps the ticket drafts the plugin's rules open as its chain records an event (content.Register's open),
// until the plugin, which owns the spool they go to and the counts and the log of what fails, writes them, once the
// chain is done with the event. It's used from the goroutine that decides, one event at a time.
type draftTray struct {
	drafts []contract.TicketDraft
}

// open keeps draft for the plugin to write.
func (t *draftTray) open(draft contract.TicketDraft) {
	t.drafts = append(t.drafts, draft)
}

// take gives the drafts kept since it last gave them, and keeps none.
func (t *draftTray) take() []contract.TicketDraft {
	drafts := t.drafts
	t.drafts = nil
	return drafts
}

// writeDrafts writes each draft the rules opened as the chain recorded the event it decided last to the spool of
// --drafts, for the moderation worker, and gives how many it couldn't write, logging why for each, as reload.Describe
// gives it: without the spool's path or anything a draft holds. It writes nothing for a plugin that takes no drafts,
// whose rules open none.
func (p *policyPlugin) writeDrafts() (failed int) {
	if p.tray == nil {
		return 0
	}
	for _, draft := range p.tray.take() {
		name, err := p.drafts.Put(draft)
		switch {
		case err == nil:
			continue
		case name != "": // in place, but the folder wasn't synced
			p.log("relay-policy: a ticket draft may not outlast a crash: " + reload.Describe(err).Error())
		default:
			p.log("relay-policy: a ticket draft wasn't kept: " + reload.Describe(err).Error())
		}
		failed++
	}
	return failed
}
