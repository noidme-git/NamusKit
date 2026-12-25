package quota_test

import (
	"errors"
	"math"
	"net/netip"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/blobauth/quota"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// The uploaders below, by key, and the networks they upload from.
var (
	alice = nostrtest.NewSigner("alice").PublicKey()
	bob   = nostrtest.NewSigner("bob").PublicKey()
	carol = nostrtest.NewSigner("carol").PublicKey()
	dave  = nostrtest.NewSigner("dave").PublicKey()
	home  = netip.MustParseAddr("2001:db8:1:2::1")
	// next door shares home's /48, not its /64.
	nextDoor = netip.MustParseAddr("2001:db8:1:3::1")
	// elsewhere shares neither.
	elsewhere = netip.MustParseAddr("2001:db8:2:2::1")
)

// newQuota is a quota by config on clock, with a keyer of its own, and stored as the store's count of what it holds.
func newQuota(t *testing.T, clock *testkit.ManualClock, config quota.Config, stored func() quota.Stored) *quota.Quota {
	t.Helper()
	keyer, err := ratelimit.NewKeyer(testkit.Random("quota keyer"))
	if err != nil {
		t.Fatalf("NewKeyer: %v", err)
	}
	q, err := quota.New(config, keyer, stored, clock.Now)
	if err != nil {
		t.Fatalf("New: %v", err)
	}
	return q
}

// refusal is the measure and scope err refuses for, and its retry; an empty measure when err is nil.
func refusal(t *testing.T, err error) quota.Refusal {
	t.Helper()
	if err == nil {
		return quota.Refusal{}
	}
	var refused quota.Refusal
	if !errors.As(err, &refused) {
		t.Fatalf("Admit: got %v, want a Refusal", err)
	}
	return refused
}

// A key's day of bytes and blobs is there at once, and comes back over the day after it's spent.
func TestDailyAllowancesComeBackAcrossADay(t *testing.T) {
	clock := testkit.NewManualClock(time.Unix(1700000000, 0))
	q := newQuota(t, clock, quota.Config{Allowances: []quota.Allowance{
		{Scope: ratelimit.ScopePublicKey, BytesPerDay: 1000, BlobsPerDay: 2},
	}}, nil)
	steps := []struct {
		name     string
		advance  time.Duration
		bytes    int
		want     quota.Measure
		minRetry time.Duration // the least retry hint a refusal gives, and at most a second more
	}{
		{"the first blob", 0, 600, "", 0},
		{"the second, the rest of the day's bytes", 0, 400, "", 0},
		{"a third: no blob left until half a day has passed", 0, 1, quota.MeasureBlobs, 12 * time.Hour},
		{"just before half a day", 12*time.Hour - time.Second, 1, quota.MeasureBlobs, time.Second - time.Millisecond},
		{"half a day on: one blob back, and half the bytes", time.Second, 500, "", 0},
		{"another blob: none left", 0, 0, quota.MeasureBlobs, 12 * time.Hour},
		{"a day after the first: a blob and half the bytes back", 12 * time.Hour, 501, quota.MeasureBytes,
			time.Second * 864 / 10},
		{"half the bytes", 0, 500, "", 0},
		{"a blob over a whole day's bytes never passes", 48 * time.Hour, 1001, quota.MeasureBytes, ratelimit.Never},
		{"and the refusal spent nothing", 0, 1000, "", 0},
	}
	for _, step := range steps {
		clock.Advance(step.advance)
		admission, err := q.Admit(quota.Upload{Key: alice, From: home, Bytes: step.bytes})
		got := refusal(t, err)
		if got.Measure != step.want {
			t.Fatalf("%s: got %q, want %q", step.name, got.Measure, step.want)
		}
		if err == nil {
			admission.Done()
			continue
		}
		if got.Scope != ratelimit.ScopePublicKey {
			t.Errorf("%s: the scope: got %q, want the key's", step.name, got.Scope)
		}
		maxRetry := step.minRetry + time.Second
		if step.minRetry == ratelimit.Never {
			maxRetry = ratelimit.Never
		}
		if got.RetryAfter < step.minRetry || got.RetryAfter > maxRetry {
			t.Errorf("%s: retry after %v, want %v to %v", step.name, got.RetryAfter, step.minRetry, maxRetry)
		}
	}
}

// A network's allowance is shared by every key that uploads from it, as an IPv6 /64 or /48, or an IPv4 address;
// everyone's by every upload.
func TestNetworksShareTheirAllowance(t *testing.T) {
	type upload struct {
		key  string
		from netip.Addr
		want quota.Measure
	}
	tests := []struct {
		name    string
		scope   ratelimit.Scope
		uploads []upload
	}{
		{"one home's /64", ratelimit.ScopeNetwork64, []upload{
			{alice, home, ""}, {bob, netip.MustParseAddr("2001:db8:1:2::99"), quota.MeasureBlobs},
			{bob, nextDoor, ""},
		}},
		{"one site's /48", ratelimit.ScopeNetwork48, []upload{
			{alice, home, ""}, {bob, nextDoor, quota.MeasureBlobs}, {bob, elsewhere, ""},
		}},
		{"an IPv4 address, mapped or not", ratelimit.ScopeNetwork64, []upload{
			{alice, netip.MustParseAddr("192.0.2.7"), ""}, {bob, netip.MustParseAddr("::ffff:192.0.2.7"),
				quota.MeasureBlobs}, {bob, netip.MustParseAddr("192.0.2.8"), ""},
		}},
		{"everyone", ratelimit.ScopeEveryone, []upload{
			{alice, home, ""}, {bob, elsewhere, quota.MeasureBlobs},
		}},
		{"each key", ratelimit.ScopePublicKey, []upload{
			{alice, home, ""}, {alice, elsewhere, quota.MeasureBlobs}, {bob, home, ""},
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			q := newQuota(t, testkit.NewManualClock(time.Unix(1700000000, 0)), quota.Config{
				Allowances: []quota.Allowance{{Scope: test.scope, BlobsPerDay: 1}},
			}, nil)
			for index, upload := range test.uploads {
				_, err := q.Admit(quota.Upload{Key: upload.key, From: upload.from, Bytes: 10})
				if got := refusal(t, err); got.Measure != upload.want || (err != nil && got.Scope != test.scope) {
					t.Errorf("upload %d: got %q for %q, want %q", index, got.Measure, got.Scope, upload.want)
				}
			}
		})
	}
}

// The strictest allowance decides, and a refusal spends nothing of any other: not a blob for bytes refused, nor
// a day's allowance for uploads refused at once.
func TestARefusalSpendsNothing(t *testing.T) {
	clock := testkit.NewManualClock(time.Unix(1700000000, 0))
	q := newQuota(t, clock, quota.Config{Allowances: []quota.Allowance{
		{Scope: ratelimit.ScopePublicKey, BytesPerDay: 1000, BlobsPerDay: 1, AtOnce: 1},
		{Scope: ratelimit.ScopeNetwork64, BytesPerDay: 500},
	}}, nil)
	if got := refusal(t, admitOnly(q, alice, 600)); got.Measure != quota.MeasureBytes ||
		got.Scope != ratelimit.ScopeNetwork64 {
		t.Fatalf("600 bytes: got %q for %q, want the network's bytes", got.Measure, got.Scope)
	}
	running, err := q.Admit(quota.Upload{Key: alice, From: home, Bytes: 500})
	if err != nil {
		t.Fatalf("500 bytes after the refusal: got %v, want it to pass", err)
	}
	if got := refusal(t, admitOnly(q, alice, 1)); got.Measure != quota.MeasureAtOnce {
		t.Fatalf("a second upload at once: got %q, want MeasureAtOnce", got.Measure)
	}
	running.Done()
	if got := refusal(t, admitOnly(q, alice, 1)); got.Measure != quota.MeasureBlobs {
		t.Errorf("a second blob the same day: got %q, want MeasureBlobs", got.Measure)
	}
}

// admitOnly asks q to admit an upload of bytes by key from home, and ends it at once if it passes.
func admitOnly(q *quota.Quota, key string, bytes int) error {
	admission, err := q.Admit(quota.Upload{Key: key, From: home, Bytes: bytes})
	if err == nil {
		admission.Done()
	}
	return err
}

// Each key and each network has at most AtOnce uploads going; one that's done frees its place once, however often
// it says so.
func TestUploadsAtOnce(t *testing.T) {
	q := newQuota(t, testkit.NewManualClock(time.Unix(1700000000, 0)), quota.Config{Allowances: []quota.Allowance{
		{Scope: ratelimit.ScopePublicKey, AtOnce: 2},
		{Scope: ratelimit.ScopeNetwork64, AtOnce: 3},
	}}, nil)
	admit := func(key string) (*quota.Admission, quota.Refusal) {
		admission, err := q.Admit(quota.Upload{Key: key, From: home, Bytes: 10})
		return admission, refusal(t, err)
	}
	first, _ := admit(alice)
	if _, got := admit(alice); got.Measure != "" {
		t.Fatalf("alice's second: got %q, want it to pass", got.Measure)
	}
	if _, got := admit(alice); got.Measure != quota.MeasureAtOnce || got.Scope != ratelimit.ScopePublicKey {
		t.Fatalf("alice's third: got %q for %q, want her key's MeasureAtOnce", got.Measure, got.Scope)
	}
	if _, got := admit(bob); got.Measure != "" {
		t.Fatalf("bob's first: got %q, want it to pass", got.Measure)
	}
	if _, got := admit(bob); got.Measure != quota.MeasureAtOnce || got.Scope != ratelimit.ScopeNetwork64 {
		t.Fatalf("bob's second: got %q for %q, want the network's MeasureAtOnce", got.Measure, got.Scope)
	}
	first.Done()
	first.Done()
	if _, got := admit(carol); got.Measure != "" {
		t.Fatalf("carol's once alice's first is done: got %q, want it to pass", got.Measure)
	}
	if _, got := admit(dave); got.Measure != quota.MeasureAtOnce || got.Scope != ratelimit.ScopeNetwork64 {
		t.Errorf("dave's, the network full again: got %q for %q, want the network's MeasureAtOnce", got.Measure,
			got.Scope)
	}
}

// Of uploads that ask at once, AtOnce pass.
func TestUploadsAtOnceUnderConcurrency(t *testing.T) {
	q := newQuota(t, testkit.NewManualClock(time.Unix(1700000000, 0)), quota.Config{Allowances: []quota.Allowance{
		{Scope: ratelimit.ScopeEveryone, AtOnce: 3},
	}}, nil)
	const uploads = 16
	passed := make(chan bool, uploads)
	var asked sync.WaitGroup
	for range uploads {
		asked.Go(func() {
			_, err := q.Admit(quota.Upload{Key: alice, From: home, Bytes: 1})
			passed <- err == nil
		})
	}
	asked.Wait()
	close(passed)
	count := 0
	for ok := range passed {
		if ok {
			count++
		}
	}
	if count != 3 {
		t.Errorf("%d of %d uploads passed; want 3", count, uploads)
	}
}

// The server stores at most MaxStoredBytes: what its store counts, and what uploads going now will add.
func TestStoredBytesAreCapped(t *testing.T) {
	var stored int64 = 600
	q := newQuota(t, testkit.NewManualClock(time.Unix(1700000000, 0)), quota.Config{MaxStoredBytes: 1000},
		func() quota.Stored { return quota.Stored{Bytes: stored, Blobs: 1} })
	first, err := q.Admit(quota.Upload{Key: alice, From: home, Bytes: 300})
	if err != nil {
		t.Fatalf("300 bytes into 1000 holding 600: got %v, want it to pass", err)
	}
	if got := refusal(t, admitOnly(q, bob, 101)); got.Measure != quota.MeasureStored || got.Scope != "" {
		t.Fatalf("101 more while 300 are on their way: got %q for %q, want MeasureStored", got.Measure, got.Scope)
	}
	if err := admitOnly(q, bob, 100); err != nil {
		t.Fatalf("100 more, to the cap: got %v, want it to pass", err)
	}
	stored += 300 // the store keeps the first, and counts it
	first.Done()
	if err := admitOnly(q, bob, 100); err != nil {
		t.Errorf("100 more once the first is kept: got %v, want it to pass", err)
	}
	if got := refusal(t, admitOnly(q, bob, 101)); got.Measure != quota.MeasureStored {
		t.Errorf("101 more: got %q, want MeasureStored", got.Measure)
	}
}

// The server stores at most MaxStoredBlobs: those its store counts, and those the uploads going now will add, each
// one blob, however many bytes it has; and an upload that fails frees its place.
func TestStoredBlobsAreCapped(t *testing.T) {
	stored := quota.Stored{Bytes: 1 << 30, Blobs: 1}
	q := newQuota(t, testkit.NewManualClock(time.Unix(1700000000, 0)), quota.Config{MaxStoredBlobs: 3},
		func() quota.Stored { return stored })
	first, err := q.Admit(quota.Upload{Key: alice, From: home, Bytes: 300})
	if err != nil {
		t.Fatalf("a second blob of 3: got %v, want it to pass", err)
	}
	second, err := q.Admit(quota.Upload{Key: bob, From: home, Bytes: 0})
	if err != nil {
		t.Fatalf("a third blob of 3, while the second is on its way: got %v, want it to pass", err)
	}
	if got := refusal(t, admitOnly(q, bob, 1)); got.Measure != quota.MeasureStoredBlobs || got.Scope != "" {
		t.Fatalf("a fourth blob of 3: got %q for %q, want MeasureStoredBlobs", got.Measure, got.Scope)
	}
	stored.Blobs++ // the store keeps the first, and counts it
	first.Done()
	if got := refusal(t, admitOnly(q, bob, 1)); got.Measure != quota.MeasureStoredBlobs {
		t.Errorf("a fourth blob once the first is kept: got %q, want MeasureStoredBlobs", got.Measure)
	}
	second.Done() // the second fails, and the store counts nothing of it
	if err := admitOnly(q, bob, 1); err != nil {
		t.Errorf("a third blob once the second failed: got %v, want it to pass", err)
	}
}

// A size a request gives, however large, can't wrap the count of bytes stored past the cap.
func TestStoredBytesCapHoldsForAnyDeclaredSize(t *testing.T) {
	q := newQuota(t, testkit.NewManualClock(time.Unix(1700000000, 0)), quota.Config{MaxStoredBytes: 1000},
		func() quota.Stored { return quota.Stored{Bytes: 600} })
	for _, size := range []int{math.MaxInt, math.MaxInt - 599, math.MaxInt - 600} {
		if got := refusal(t, admitOnly(q, alice, size)); got.Measure != quota.MeasureStored {
			t.Errorf("a blob of %d bytes: got %q, want MeasureStored", size, got.Measure)
		}
	}
	if err := admitOnly(q, alice, 400); err != nil {
		t.Errorf("400 bytes, to the cap, after them: got %v, want it to pass", err)
	}
}

// A refusal says what was refused, never whose key or which address.
func TestARefusalNamesNoKeyOrAddress(t *testing.T) {
	q := newQuota(t, testkit.NewManualClock(time.Unix(1700000000, 0)), quota.Config{Allowances: []quota.Allowance{
		{Scope: ratelimit.ScopeNetwork64, BlobsPerDay: 1},
	}}, nil)
	_ = admitOnly(q, alice, 1)
	err := admitOnly(q, alice, 1)
	if err == nil {
		t.Fatalf("a second blob: want a refusal")
	}
	text := err.Error()
	for _, private := range []string{alice, alice[:8], "2001", "db8"} {
		if strings.Contains(text, private) {
			t.Errorf("the refusal %q holds %q", text, private)
		}
	}
}

func TestAdmitRefusesAnUploadWithoutItsParts(t *testing.T) {
	q := newQuota(t, testkit.NewManualClock(time.Unix(1700000000, 0)), quota.Config{Allowances: []quota.Allowance{
		{Scope: ratelimit.ScopePublicKey, BlobsPerDay: 5},
		{Scope: ratelimit.ScopeNetwork64, BlobsPerDay: 5},
	}}, nil)
	for name, upload := range map[string]quota.Upload{
		"no key":         {From: home, Bytes: 1},
		"no address":     {Key: alice, Bytes: 1},
		"a size below 0": {Key: alice, From: home, Bytes: -1},
	} {
		if _, err := q.Admit(upload); !errors.Is(err, quota.ErrUpload) {
			t.Errorf("%s: got %v, want ErrUpload", name, err)
		}
	}
	if err := admitOnly(q, alice, 0); err != nil {
		t.Errorf("an empty blob: got %v, want it to pass", err)
	}
}

func TestNewRefuses(t *testing.T) {
	stored := func() quota.Stored { return quota.Stored{} }
	keyer, err := ratelimit.NewKeyer(testkit.Random("keyer"))
	if err != nil {
		t.Fatalf("NewKeyer: %v", err)
	}
	tests := []struct {
		name   string
		config quota.Config
		stored func() quota.Stored
	}{
		{"nothing limited", quota.Config{}, stored},
		{"an allowance that limits nothing", quota.Config{Allowances: []quota.Allowance{
			{Scope: ratelimit.ScopePublicKey}}}, stored},
		{"a scope an upload doesn't name", quota.Config{Allowances: []quota.Allowance{
			{Scope: "login", BlobsPerDay: 1}}}, stored},
		{"a scope given twice", quota.Config{Allowances: []quota.Allowance{
			{Scope: ratelimit.ScopePublicKey, BlobsPerDay: 1}, {Scope: ratelimit.ScopePublicKey, AtOnce: 1}}},
			stored},
		{"bytes below zero", quota.Config{Allowances: []quota.Allowance{
			{Scope: ratelimit.ScopePublicKey, BytesPerDay: -1, BlobsPerDay: 1}}}, stored},
		{"blobs below zero", quota.Config{Allowances: []quota.Allowance{
			{Scope: ratelimit.ScopePublicKey, BlobsPerDay: -1, AtOnce: 1}}}, stored},
		{"uploads at once below zero", quota.Config{Allowances: []quota.Allowance{
			{Scope: ratelimit.ScopePublicKey, AtOnce: -1, BlobsPerDay: 1}}}, stored},
		{"a cap below zero", quota.Config{MaxStoredBytes: -1}, stored},
		{"a cap with no count of what's stored", quota.Config{MaxStoredBytes: 1000}, nil},
		{"a cap of blobs below zero", quota.Config{MaxStoredBlobs: -1}, stored},
		{"a cap of blobs with no count of what's stored", quota.Config{MaxStoredBlobs: 10}, nil},
		{"MaxEntries below zero", quota.Config{MaxEntries: -1, Allowances: []quota.Allowance{
			{Scope: ratelimit.ScopePublicKey, BlobsPerDay: 1}}}, stored},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			now := func() time.Time { return time.Unix(1700000000, 0) }
			if _, err := quota.New(test.config, keyer, test.stored, now); !errors.Is(err, quota.ErrConfig) {
				t.Errorf("New: got %v, want ErrConfig", err)
			}
		})
	}
}
