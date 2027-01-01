package render

import (
	"encoding/json"
	"strconv"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/instance"
)

// pruneTemplate is the service that runs the relay's prunes: strfry deletes, on its own database, the events of each
// prune's kinds older than its age, one prune after another, slowly and off the network. systemd gives a oneshot
// service no time limit of its own, so the unit gives one shorter than the timer's hour: a prune that hangs is ended,
// the run is marked failed, and the next hour's starts. systemd counts the limit afresh for each ExecStart, so several
// slow prunes that each keep to it may together run past the hour, which only skips a run. Ended midway, a prune harms
// nothing, as strfry deletes in database transactions.
const pruneTemplate = `# The relay's prunes of the instance {{.Instance}}, rendered from the instance.
# Render it again rather than edit it: the next render replaces it.

[Unit]
Description={{.Instance}} relay prune
After={{.After}}

[Service]
Type=oneshot
TimeoutStartSec=45min
User={{.Sandbox.User}}
Group={{.Sandbox.User}}
{{- range .Prunes}}
ExecStart={{.}}
{{- end}}
Nice=10
IOSchedulingClass=idle
UMask=0077
PrivateNetwork=yes
` + sandboxSettings

// pruneTimerTemplate is the timer that starts the relay's prunes each hour, at a moment of its own within five minutes
// of it, and on start when the host was off when one was due.
const pruneTimerTemplate = `# The timer of the relay's prunes of the instance {{.Instance}}, rendered from the instance.
# Render it again rather than edit it: the next render replaces it.

[Unit]
Description={{.Instance}} relay prune, each hour

[Timer]
OnCalendar=hourly
RandomizedDelaySec=300
Persistent=true

[Install]
WantedBy=timers.target
`

// pruneValues are the values pruneTemplate and pruneTimerTemplate take.
type pruneValues struct {
	Instance, After string
	Sandbox         sandbox
	Prunes          []string
}

// prunes renders the service and the timer that run the relay's prunes, or nothing when it prunes nothing.
func prunes(where layout, relay instance.Module) []File {
	if len(relay.Retention.Events) == 0 {
		return nil
	}
	values := pruneValues{Instance: where.name, After: where.unit(instance.Relay),
		Sandbox: where.sandboxOf(instance.Relay)}
	for _, prune := range relay.Retention.Events {
		values.Prunes = append(values.Prunes, strfryCommand(where)+" delete --age="+
			strconv.FormatInt(int64(time.Duration(prune.After)/time.Second), 10)+" '--filter="+kindsFilter(prune.Kinds)+"'")
	}
	return []File{
		{Path: onHost(where.unitFileNamed("prune.service")), Mode: readable, Data: filled(pruneTemplate, values)},
		{Path: onHost(where.unitFileNamed("prune.timer")), Mode: readable, Data: filled(pruneTimerTemplate, values)},
	}
}

// kindsFilter is a NIP-01 filter of kinds, as JSON: digits, brackets and the one key, which a unit's command takes
// in single quotes as it is.
func kindsFilter(kinds []int) string {
	filter, err := json.Marshal(struct {
		Kinds []int `json:"kinds"`
	}{kinds})
	if err != nil {
		panic("render: a list of numbers fails to encode: " + err.Error())
	}
	return strings.TrimSpace(string(filter))
}

// strfryCommand is how the relay's units run strfry: on the relay's configuration, logging warnings and errors alone,
// so it logs no client's address.
func strfryCommand(where layout) string {
	return where.program("strfry") + " --config=" + where.strfryConf() + " --verbosity=WARNING"
}
