package instance_test

import (
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/strict"
)

func TestRetentionIsRequiredWherePersonalDataIsKept(t *testing.T) {
	const moderation = `{"module":"moderation","data":"/var/lib/moderation","profile":"moderation.json"`
	const gate = `{"module":"gate","data":"/var/lib/gate","profile":"gate.json","port":7778`
	tests := []struct {
		name, modules string
		want          strict.Errors
	}{
		{"the case and evidence stores' retentions", moderation + `,"retention":{"cases":"30d","evidence":"180d"}}`, nil},
		{"no evidence retention", moderation + `,"retention":{"cases":"30d"}}`,
			strict.Errors{{Path: "$.modules[0].retention.evidence", Problem: instance.MissingRetention}}},
		{"no retention at all", moderation + `}`, strict.Errors{
			{Path: "$.modules[0].retention.cases", Problem: instance.MissingRetention},
			{Path: "$.modules[0].retention.evidence", Problem: instance.MissingRetention}}},
		{"a connection log with its retention", gate + `,"connectionLog":true,"retention":{"connections":"180d"}}`, nil},
		{"a connection log with no retention", gate + `,"connectionLog":true}`,
			strict.Errors{{Path: "$.modules[0].retention.connections", Problem: instance.MissingRetention}}},
		{"the blob server's connection log with no retention",
			`{"module":"blob","data":"/var/lib/blob","port":7780,"apps":[{"name":"chat","profile":"blob.json"}],"connectionLog":true}`,
			strict.Errors{{Path: "$.modules[0].retention.connections", Problem: instance.MissingRetention}}},
		{"no connection log, so no retention", gate + `}`, nil},
		{"a retention for a log that's off", gate + `,"retention":{"connections":"180d"}}`,
			strict.Errors{{Path: "$.modules[0].retention.connections", Problem: instance.NotTaken}}},
		{"a connection log on a module that keeps none",
			`{"module":"push","data":"/var/lib/push","port":7779,"apps":[{"name":"chat","profile":"push.json"}],"connectionLog":true}`,
			strict.Errors{{Path: "$.modules[0].connectionLog", Problem: instance.NotTaken}}},
		{"a store the module doesn't keep", gate + `,"retention":{"cases":"30d"}}`,
			strict.Errors{{Path: "$.modules[0].retention.cases", Problem: instance.NotTaken}}},
		{"the relay's prunes", `{"module":"relay","data":"/var/lib/relay","port":7777,"retention":{"events":[{"kinds":[1059,1501],"after":"7d"}]}}`, nil},
		{"prunes on a module that keeps no events", gate + `,"retention":{"events":[{"kinds":[1059],"after":"7d"}]}}`,
			strict.Errors{{Path: "$.modules[0].retention.events", Problem: instance.NotTaken}}},
		{"a prune of no kinds", `{"module":"relay","data":"/var/lib/relay","port":7777,"retention":{"events":[{"after":"7d"}]}}`,
			strict.Errors{{Path: "$.modules[0].retention.events[0].kinds", Problem: instance.Missing}}},
		{"a prune of no kind", `{"module":"relay","data":"/var/lib/relay","port":7777,"retention":{"events":[{"kinds":[1059,70000],"after":"7d"}]}}`,
			strict.Errors{{Path: "$.modules[0].retention.events[0].kinds[1]", Problem: instance.BadKind}}},
		{"a kind in two prunes", `{"module":"relay","data":"/var/lib/relay","port":7777,"retention":{"events":[{"kinds":[1059],"after":"7d"},
			{"kinds":[1501,1059],"after":"1d"}]}}`,
			strict.Errors{{Path: "$.modules[0].retention.events[1].kinds[1]", Problem: instance.Repeated}}},
		{"a kind twice in one prune", `{"module":"relay","data":"/var/lib/relay","port":7777,"retention":{"events":[{"kinds":[1059,1059],"after":"7d"}]}}`,
			strict.Errors{{Path: "$.modules[0].retention.events[0].kinds[1]", Problem: instance.Repeated}}},
		{"a prune with no age", `{"module":"relay","data":"/var/lib/relay","port":7777,"retention":{"events":[{"kinds":[1059]}]}}`,
			strict.Errors{{Path: "$.modules[0].retention.events[0].after", Problem: instance.Missing}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			_, err := instance.Parse([]byte(withModules(test.modules)))
			checkRefusals(t, err, test.want)
		})
	}
}

func TestRetentionIsRead(t *testing.T) {
	got, err := instance.Parse([]byte(withModules(`
 {"module":"relay","data":"/var/lib/relay","port":7777,"retention":{"events":[{"kinds":[1059,1501],"after":"7d"}]}},
 {"module":"moderation","data":"/var/lib/moderation","profile":"moderation.json","retention":{"cases":"30d","evidence":"180d"}}`)))
	if err != nil {
		t.Fatalf("refused: %v", err)
	}
	const day = 24 * time.Hour
	prunes := got.Modules[0].Retention.Events
	if len(prunes) != 1 || !slices.Equal(prunes[0].Kinds, []int{1059, 1501}) || time.Duration(prunes[0].After) != 7*day {
		t.Fatalf("prunes %+v", prunes)
	}
	kept := got.Modules[1].Retention
	if kept.Cases == nil || time.Duration(*kept.Cases) != 30*day || kept.Evidence == nil ||
		time.Duration(*kept.Evidence) != 180*day {
		t.Fatalf("keeps %+v", kept)
	}
}
