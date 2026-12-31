package main

import (
	"context"
	"encoding/hex"
	"errors"
	"io"
	"net/http"
	"net/netip"
	"regexp"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/rights"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/wrap"
)

// countsLine is the shape of the worker's counts' line: its label, the length of its time in seconds, and each
// counter's name and number, and nothing else (package counts).
var countsLine = regexp.MustCompile(`^mod-worker seconds=[0-9]+( [a-z0-9._-]+=[0-9]+)+$`)

// The addresses the tests' export requests come from, as the operator's proxy gives each.
const (
	clientAddress  = "203.0.113.7"
	clientAddress6 = "2001:db8:7::9"
)

// loggedRoute is the export route over the worker's own rights, taking each request's client address from the header
// ask gives it in, and counting what it does in the worker's tally.
func loggedRoute(t *testing.T, r *running) http.Handler {
	t.Helper()
	route, err := newExportHandler(r.opened.rights, exportConfig{Listen: "[::1]:7790", Origin: origin,
		ClientHeader: "X-Client-Address"}, r.clock.Now, testkit.Random("export"), r.tally)
	if err != nil {
		t.Fatal(err)
	}
	return route
}

// namesNoOne fails t for each line of logged that holds a value never holds, in any of the forms testkit.Never looks
// for, or that holds the webhook's URL, the operator's, which a line may only name by what failed.
func namesNoOne(t *testing.T, logged []string, never *testkit.Never, webhook string) {
	t.Helper()
	text := strings.Join(logged, "\n")
	never.Check(t, text)
	if strings.Contains(text, webhook) {
		t.Errorf("the log names the webhook's URL:\n%s", text)
	}
}

// staffAndKeys are what every log test looks for: the member's identity, as their bridge names them, and the keys
// of the operator, the report key and a person who asks for an export.
func staffAndKeys(r *running, person string) *testkit.Never {
	never := &testkit.Never{}
	never.Text("the member", "7f3a")
	never.Key("the operator's key", nostrtestKey(operatorSeed))
	never.Key("the report key", r.reportKey)
	never.Key("the person's key", person)
	return never
}

// TestAWorkerAtItsWorkLogsItsCountsAlone: a worker at its work writes nothing to its log but its counts' line, an
// hour's at a time. Here it follows the reports wrapped to its report key, answers one and deletes its wrap, takes a
// draft, tells a clock's warning to the webhook, carries out a member of staff's orders over its channel, a ban among
// them, which changes the ban list it reads, makes a person's export for a request from their address, and stops:
// its modules' states, backfills and loads make no line of their own, and no line names a key, an event, a ticket,
// what a report says, the member, an address or a URL.
func TestAWorkerAtItsWorkLogsItsCountsAlone(t *testing.T) {
	h := newHookService(t)
	socket := shortSocket(t)
	r := openTestWorker(t, h.edit(), warnAndPage, withControl(t, socket))
	draft := r.openDraftCase(t, "photo")
	r.start()
	ctx := context.Background()
	reporter := contracttest.NewMailbox("reporter", nil, r.clock.Now, wrap.Options{})
	const reportID = "quokka-filed-71"
	report, err := reporter.Wrap(ctx, itemReport(reportID), r.reportKey)
	if err != nil {
		t.Fatal(err)
	}
	r.source.Publish(report)
	r.waitForDelete(t)
	ticket, seller := cases.TicketNumberOf(reportID).String(), nostrtestKey("seller")
	orders := staffLines(t, r, `{"v":1,"op":"queue"}`, `{"v":1,"op":"show","ticket":"`+ticket+`"}`,
		`{"v":1,"op":"ticket","ticket":"`+ticket+`","to":"reviewing"}`,
		`{"v":1,"op":"ban","ticket":"`+ticket+`","why":"scam","ban":{"type":"key","value":"`+seller+`"}}`)
	var answers strings.Builder
	if err := bridge(ctx, socket, "7f3a", strings.NewReader(orders), &answers); err != nil {
		t.Fatalf("bridge: %v", err)
	}
	if done := strings.Count(answers.String(), `{"v":1,"ok":true`); done != 4 {
		t.Fatalf("the session answered %q; want each of the 4 orders carried out", answers.String())
	}
	r.at(13 * day)
	h.waitForPost(t)
	person := nostrtest.NewSigner("person")
	if asked := ask(loggedRoute(t, r), http.MethodGet, "http://[::1]:7790"+rights.ExportPath, clientAddress,
		credentialFor(t, "person", origin+rights.ExportPath, r.clock.Now()), ""); asked.StatusCode != http.StatusOK {
		t.Fatalf("the export route answered %d, want 200", asked.StatusCode)
	}
	r.at(14 * day)
	r.log.waitFor(t, "its counts' line", countsLine.MatchString)
	r.stop()

	logged := r.log.all()
	for _, line := range logged {
		if !countsLine.MatchString(line) {
			t.Errorf("logged %q, which isn't the counts' line", line)
		}
	}
	never := staffAndKeys(r, person.PublicKey())
	never.Text("the ticket", ticket)
	never.Text("the draft's ticket", draft.String())
	never.Key("the report's wrap", report.ID)
	never.Key("the reporter", reporter.PublicKey())
	never.Key("the seller", seller)
	inner := itemReport(reportID)
	never.Tags("the report's tags", inner.Tags)
	never.Text("the report's words", inner.Content)
	never.Key("the draft's hash", hex.EncodeToString(sum("photo")))
	never.Address("the client's address", netip.MustParseAddr(clientAddress))
	namesNoOne(t, logged, never, h.server.URL)
}

// TestAWorkersFailuresAreLoggedWithNoValue: what fails is logged in words of its own, which name the part that
// failed and never what it was handling. Here the relay refuses the follower's first read, the webhook refuses the
// clocks' alerts, a connection to the staff channel opens no member's session, a member's order gives a reason the
// catalogue doesn't, and an export is asked for with a credential that doesn't pass: the follower's and the clocks'
// failures are logged, the refusals only answered and counted, and no line names a key, a ticket, a member, an
// address or the webhook's URL.
func TestAWorkersFailuresAreLoggedWithNoValue(t *testing.T) {
	h := newHookService(t)
	h.status.Store(http.StatusInternalServerError)
	socket := shortSocket(t)
	r := openTestWorker(t, h.edit(), warnAndPage, withControl(t, socket))
	draft := r.openDraftCase(t, "photo").String()
	r.source.Fail(errors.New("the relay refused the read"))
	r.start()
	ctx := context.Background()
	conn, err := control.DialSocket(ctx, socket)
	if err != nil {
		t.Fatal(err)
	}
	_, err = conn.Write([]byte(`{"v":1,"staff":"7f 3a"}` + "\n"))
	refusal, readErr := io.ReadAll(conn)
	_ = conn.Close()
	if err != nil || readErr != nil || !strings.Contains(string(refusal), `"ok":false`) {
		t.Fatalf("a session for no member was answered %q (%v, %v), want its refusal", refusal, err, readErr)
	}
	seller := nostrtestKey("seller")
	var answers strings.Builder
	if err := bridge(ctx, socket, "7f3a", strings.NewReader(staffLines(t, r, `{"v":1,"op":"ban","ticket":"`+draft+
		`","why":"harassment","ban":{"type":"key","value":"`+seller+`"}}`)), &answers); err != nil ||
		!strings.Contains(answers.String(), `"ok":false`) {
		t.Fatalf("an order for a reason the catalogue doesn't give was answered %q (%v), want its refusal",
			answers.String(), err)
	}
	person := nostrtest.NewSigner("person")
	if asked := ask(loggedRoute(t, r), http.MethodGet, "http://[::1]:7790"+rights.ExportPath, clientAddress6,
		credentialFor(t, "person", "https://elsewhere.example/export", r.clock.Now()), ""); asked.StatusCode ==
		http.StatusOK {
		t.Fatal("the export route made an export for a credential signed for another route")
	}
	r.at(13 * day)
	r.log.waitFor(t, "the follower's failure", func(line string) bool {
		return strings.Contains(line, "the relay refused the read")
	})
	r.log.waitFor(t, "the clocks' failure", func(line string) bool {
		return strings.Contains(line, "telling the clocks' alerts failed")
	})
	r.stop()

	never := staffAndKeys(r, person.PublicKey())
	never.Text("the draft's ticket", draft)
	never.Key("the draft's hash", hex.EncodeToString(sum("photo")))
	never.Text("the identity no member has", "7f 3a")
	never.Key("the seller", seller)
	never.Address("the client's address", netip.MustParseAddr(clientAddress6))
	never.Text("the route another credential names", "elsewhere.example")
	namesNoOne(t, r.log.all(), never, h.server.URL)
}
