package detect

import "strings"

// hostSet holds hosts or endings, folded, matched against a host's last labels.
type hostSet struct {
	entries       map[string]bool
	maximumLabels int
}

func newHostSet() hostSet {
	return hostSet{entries: map[string]bool{}}
}

func (h *hostSet) insert(labels []string) {
	h.entries[strings.Join(labels, ".")] = true
	h.maximumLabels = max(h.maximumLabels, len(labels))
}

func (h hostSet) isEmpty() bool {
	return len(h.entries) == 0
}

// matches reports whether a host's last labels are an entry; when leavingAName is true, at least one label must come
// before them, as a domain's name comes before its ending.
func (h hostSet) matches(labels []string, leavingAName bool) bool {
	limit := len(labels)
	if leavingAName {
		limit--
	}
	limit = min(limit, h.maximumLabels)
	for count := 1; count <= limit; count++ {
		if h.entries[strings.Join(labels[len(labels)-count:], ".")] {
			return true
		}
	}
	return false
}

// linksMatcher finds links: with a listed scheme, from the scheme to the end of the host; bare domains whose ending
// is on a TLD list with a name before it, or whose host is listed; and endings spelled out, from the word before
// them. A host allowed, or under one, isn't found, with a scheme or without; a spelled-out ending is found whatever
// the allowed hosts are.
type linksMatcher struct {
	schemes                   map[string]bool
	tlds, hosts, allowedHosts hostSet
	spelledForms              phrases
	class                     string
}

func (m linksMatcher) spans(t *text) []span {
	var spans []span
	links := m.linksWithSchemes(t)
	for _, l := range links {
		if l.found {
			spans = append(spans, l.span)
		}
	}
	spans = append(spans, m.bareDomains(t, links)...)
	for index := 1; index < len(t.words); index++ {
		for _, match := range m.spelledForms.matching(t, index) {
			spans = append(spans, span{start: t.words[index-1].start, end: match.end, class: m.class})
		}
	}
	return spans
}

// link is a link with a listed scheme, and whether it's found: it isn't when its host is allowed.
type link struct {
	span
	found bool
}

// linksWithSchemes gives the links with a listed scheme, a whole word directly before "://", in the order they
// start, each up to the end of its host.
func (m linksMatcher) linksWithSchemes(t *text) []link {
	if len(m.schemes) == 0 {
		return nil
	}
	var links []link
	for index := 0; index+2 < t.count(); index++ {
		if t.characters[index] != ":" || t.characters[index+1] != "/" || t.characters[index+2] != "/" {
			continue
		}
		start := index
		for start > 0 && t.roles[start-1] != roleSeparator {
			start--
		}
		if start == index || !m.schemes[t.joined(start, index)] {
			continue
		}
		host := t.hostLabels(index + 3)
		if len(host) == 0 {
			continue
		}
		links = append(links, link{
			span:  span{start: start, end: host[len(host)-1].end, class: m.class},
			found: !m.allowedHosts.matches(labelsOf(t, host), false),
		})
	}
	return links
}

// bareDomains gives the hosts of two labels or more outside links whose ending is on the TLD lists, with a name
// before it, or whose last labels are a listed host, unless they're allowed. Each host is read once, from its start.
func (m linksMatcher) bareDomains(t *text, links []link) []span {
	if m.tlds.isEmpty() && m.hosts.isEmpty() {
		return nil
	}
	var domains []span
	nextLink := 0
	for index := 0; index < t.count(); {
		if !t.isLabel(index) || index > 0 && t.isLabel(index-1) {
			index++
			continue
		}
		host := t.hostLabels(index)
		index = host[len(host)-1].end
		if len(host) < 2 {
			continue
		}
		start, end := host[0].start, host[len(host)-1].end
		for nextLink < len(links) && links[nextLink].end <= start {
			nextLink++
		}
		if nextLink < len(links) && links[nextLink].start <= start && end <= links[nextLink].end {
			continue
		}
		labels := labelsOf(t, host)
		if !m.allowedHosts.matches(labels, false) && (m.hosts.matches(labels, false) || m.tlds.matches(labels, true)) {
			domains = append(domains, span{start: start, end: end, class: m.class})
		}
	}
	return domains
}

// labelsOf gives a host's labels as folded text.
func labelsOf(t *text, host []span) []string {
	labels := make([]string, len(host))
	for index, label := range host {
		labels[index] = t.joined(label.start, label.end)
	}
	return labels
}
