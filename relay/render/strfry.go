package render

import (
	"bytes"
	"encoding/json"
	"strings"
	"text/template"

	"github.com/noidme-git/NamusKit/relay/instance"
)

// strfryTemplate is strfry.conf, the relay's configuration, with the values the render gives it. Its strings come
// written as the configuration's strings (configString); the rest are numbers.
const strfryTemplate = `# The relay's configuration, rendered from the instance and its profiles.
# Render it again rather than edit it: the next render replaces it.

db = {{.Database}}

dbParams {
    maxreaders = 256
    mapsize = 10995116277760
    noReadAhead = false
}

# Bounds on an event, each so the relay refuses no event the write policy takes: the loosest the policy gives the
# kinds it takes, or strfry's own where it leaves one of them unbounded.
events {
    maxEventSize = {{.EventBytes}}
    rejectEventsNewerThanSeconds = {{.NewerThan}}
    rejectEventsOlderThanSeconds = {{.OlderThan}}
    rejectEphemeralEventsOlderThanSeconds = {{.EphemeralOlderThan}}
    ephemeralEventsLifetimeSeconds = 300
    maxNumTags = {{.Tags}}
    maxTagValSize = {{.TagValueBytes}}
}

relay {
    # On the host's loopback alone, where the gate or the tunnel connects to it.
    bind = {{.Bind}}
    port = {{.Port}}
    # The relay's service sets how many files it may hold open.
    nofiles = 0
    # The header the relay's front gives each client's address in, by which the write policy counts a network's
    # writes. With none, every client is at the host's loopback, so the policy counts them all as one network.
    realIpHeader = {{.ClientAddressHeader}}

    # NIP-11's text, from the instance's relay module; empty where the instance gives none.
    info {
        name = {{.Name}}
        description = {{.Description}}
        pubkey = ""
        contact = {{.Contact}}
        icon = ""
        nips = ""
    }

    maxWebsocketPayloadSize = {{.MessageBytes}}
    autoPingSeconds = 55
    enableTcpKeepalive = false
    queryTimesliceBudgetMicroseconds = 10000

    # Caps on a read, from the gate's budget; strfry's own where the instance runs no gate or the budget leaves one off.
    maxReqFilterSize = {{.FiltersPerRequest}}
    maxFilterLimit = {{.MaxLimit}}
    maxSubsPerConnection = {{.Subscriptions}}

    # The write policy, which strfry runs for each event; none when the instance runs no policy.
    writePolicy {
        plugin = {{.Plugin}}
    }

    compression {
        enabled = true
        slidingWindow = true
    }

    # Nothing a client sends is logged: no message, no event, no request, no reason an event is refused.
    logging {
        dumpInAll = false
        dumpInEvents = false
        dumpInReqs = false
        dbScanPerf = false
        invalidEvents = false
    }

    numThreads {
        ingester = 3
        reqWorker = 3
        reqMonitor = 3
        negentropy = 2
    }

    negentropy {
        enabled = true
        maxSyncEvents = 1000000
    }
}
`

// strfryValues are the values strfryTemplate takes: its strings written as the configuration's strings.
type strfryValues struct {
	Bind, Database, Name, Description, Contact, Plugin string
	ClientAddressHeader                                string
	Port                                               int
	EventBytes, NewerThan, OlderThan, Tags             int64
	EphemeralOlderThan, TagValueBytes, MessageBytes    int64
	FiltersPerRequest, MaxLimit, Subscriptions         int
}

// strfryConf renders strfry.conf for relay, the instance's relay module, with the caps on a read and the bounds on an
// event the render worked out.
func strfryConf(where layout, relay instance.Module, caps readCaps, events eventLimits) File {
	values := strfryValues{
		Bind: configString(instance.Loopback(relay.Port).Addr().String()), Database: configString(where.database() + "/"),
		Port:                relay.Port,
		ClientAddressHeader: configString(relay.ClientAddressHeader), Name: configString(""),
		Description: configString(""), Contact: configString(""), Plugin: configString(""),
		EventBytes: events.eventBytes, NewerThan: events.newerThan, OlderThan: events.olderThan,
		EphemeralOlderThan: events.ephemeralOlderThan, Tags: events.tags, TagValueBytes: events.tagValueBytes,
		MessageBytes:      events.messageBytes,
		FiltersPerRequest: caps.filters, MaxLimit: caps.maxLimit, Subscriptions: caps.subscriptions,
	}
	if text := relay.NIP11; text != nil {
		values.Name, values.Description, values.Contact =
			configString(text.Name), configString(text.Description), configString(text.Contact)
	}
	if where.running.has(instance.Policy) {
		values.Plugin = configString(where.policyPlugin())
	}
	return File{Path: onHost(where.strfryConf()), Mode: readable, Data: filled(strfryTemplate, values)}
}

// filled is text, a template the package holds, filled with values.
func filled(text string, values any) []byte {
	var out bytes.Buffer
	parsed := template.Must(template.New("").Option("missingkey=error").Parse(text))
	if err := parsed.Execute(&out, values); err != nil {
		panic("render: a template of the package's own fails: " + err.Error())
	}
	return out.Bytes()
}

// configString is s as one of strfry.conf's strings: in double quotes, escaped as a JSON string is, which strfry's
// configuration reads.
func configString(s string) string {
	var out strings.Builder
	encoder := json.NewEncoder(&out)
	encoder.SetEscapeHTML(false)
	if err := encoder.Encode(s); err != nil {
		panic("render: a string fails to encode: " + err.Error()) // a string always encodes
	}
	return strings.TrimSuffix(out.String(), "\n")
}

// policyPlugin renders the program strfry runs as its write-policy plugin, which runs the instance's write policy,
// relay-policy, as strfry runs a plugin by its path alone, and in the relay's service: with policy's profile, its
// state folder, the relay's ban list, when policy names one, the catalogue in force, and, when the instance runs a
// moderation worker, the spool it takes ticket drafts from.
func policyPlugin(where layout, policy instance.Module) File {
	script := "#!/bin/sh\n" +
		"# The relay's write-policy plugin, rendered from the instance.\n" +
		"# Render it again rather than edit it: the next render replaces it.\n" +
		"exec " + shellWord(where.program("relay-policy")) +
		" --profile " + shellWord(where.inInstanceFolder(policy.Profile)) +
		" --state " + shellWord(policy.Data) +
		" --bans " + shellWord(where.bans())
	if policy.Catalogue != "" {
		script += " --catalogue " + shellWord(where.inInstanceFolder(policy.Catalogue))
	}
	if spool := where.drafts(); spool != "" {
		script += " --drafts " + shellWord(spool)
	}
	return File{Path: onHost(where.policyPlugin()), Mode: executable, Data: []byte(script + "\n")}
}

// shellWord is s as one word of a POSIX shell's command, whatever it holds: in single quotes, with each single quote
// of its own closing them, escaped and opening them again.
func shellWord(s string) string {
	return "'" + strings.ReplaceAll(s, "'", `'\''`) + "'"
}
