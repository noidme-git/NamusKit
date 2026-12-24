package contracttest_test

import (
	"context"
	"errors"
	"go/ast"
	"go/parser"
	"go/token"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Each fake satisfies its seam.
var (
	_ contract.Evicter        = (*contracttest.Evicter)(nil)
	_ contract.BlobRemover    = (*contracttest.BlobRemover)(nil)
	_ contract.Reconciler     = (*contracttest.Reconciler)(nil)
	_ contract.HealthReporter = (*contracttest.HealthReporter)(nil)
)

// The events, addresses, keys and blobs the eviction tests name, made up for them.
var (
	listingID = "e1" + zeros(62)
	seller    = "a7" + zeros(62)
	listing   = "30402:" + seller + ":bike-42"
)

// contractSeams reads the interfaces package contract declares, by name, from its source: every exported one.
func contractSeams(t *testing.T) []string {
	t.Helper()
	files, err := filepath.Glob(filepath.Join("..", "*.go"))
	if err != nil {
		t.Fatal(err)
	}
	var seams []string
	positions := token.NewFileSet()
	for _, name := range files {
		if strings.HasSuffix(name, "_test.go") {
			continue
		}
		source, err := os.ReadFile(name)
		if err != nil {
			t.Fatal(err)
		}
		file, err := parser.ParseFile(positions, name, source, parser.SkipObjectResolution)
		if err != nil {
			t.Fatal(err)
		}
		for _, declaration := range file.Decls {
			general, isGeneral := declaration.(*ast.GenDecl)
			if !isGeneral || general.Tok != token.TYPE {
				continue
			}
			for _, spec := range general.Specs {
				typeSpec := spec.(*ast.TypeSpec)
				if _, isInterface := typeSpec.Type.(*ast.InterfaceType); isInterface && typeSpec.Name.IsExported() {
					seams = append(seams, typeSpec.Name.Name)
				}
			}
		}
	}
	slices.Sort(seams)
	return seams
}

func TestEverySeamHasAFakeOfItsName(t *testing.T) {
	fakes := map[string]struct{ seam, fake reflect.Type }{
		"BlobRemover":    {reflect.TypeFor[contract.BlobRemover](), reflect.TypeFor[*contracttest.BlobRemover]()},
		"CachePurger":    {reflect.TypeFor[contract.CachePurger](), reflect.TypeFor[*contracttest.CachePurger]()},
		"Classifier":     {reflect.TypeFor[contract.Classifier](), reflect.TypeFor[*contracttest.Classifier]()},
		"Evicter":        {reflect.TypeFor[contract.Evicter](), reflect.TypeFor[*contracttest.Evicter]()},
		"HealthReporter": {reflect.TypeFor[contract.HealthReporter](), reflect.TypeFor[*contracttest.HealthReporter]()},
		"KnownKeys":      {reflect.TypeFor[contract.KnownKeys](), reflect.TypeFor[*contracttest.KnownKeys]()},
		"Mailbox":        {reflect.TypeFor[contract.Mailbox](), reflect.TypeFor[*contracttest.Mailbox]()},
		"PushProvider":   {reflect.TypeFor[contract.PushProvider](), reflect.TypeFor[*contracttest.PushProvider]()},
		"Reconciler":     {reflect.TypeFor[contract.Reconciler](), reflect.TypeFor[*contracttest.Reconciler]()},
		"Step":           {reflect.TypeFor[contract.Step](), reflect.TypeFor[*contracttest.Step]()},
	}
	seams := contractSeams(t)
	for _, seam := range seams {
		pair, hasFake := fakes[seam]
		switch {
		case !hasFake:
			t.Errorf("contract.%s has no fake here", seam)
		case pair.seam.Name() != seam || pair.fake.Elem().Name() != seam:
			t.Errorf("contract.%s's fake is listed as %v, for %v", seam, pair.fake, pair.seam)
		case !pair.fake.Implements(pair.seam):
			t.Errorf("%v doesn't satisfy contract.%s", pair.fake, seam)
		}
	}
	for name := range fakes {
		if !slices.Contains(seams, name) {
			t.Errorf("a fake is listed for contract.%s, which contract doesn't declare", name)
		}
	}
}

func TestControlFakesRecordCallsInOrderAcrossSeams(t *testing.T) {
	var calls contracttest.Calls
	search := &contracttest.Evicter{Calls: &calls}
	blobs := &contracttest.BlobRemover{Calls: &calls}
	reconciler := &contracttest.Reconciler{Calls: &calls}
	health := &contracttest.HealthReporter{Calls: &calls}
	ctx := t.Context()
	takedown := contract.Eviction{IDs: []string{listingID}, Addresses: []string{listing}, Hashes: []string{photo.Hash}}

	if err := blobs.Quarantine(ctx, photo.Hash); err != nil {
		t.Fatal(err)
	}
	if err := search.Evict(ctx, takedown); err != nil {
		t.Fatal(err)
	}
	if err := blobs.DeleteBlob(ctx, photo.Hash); err != nil {
		t.Fatal(err)
	}
	if err := reconciler.Reconcile(ctx); err != nil {
		t.Fatal(err)
	}
	if err := search.Evict(ctx, contract.Eviction{Keys: []string{seller}}); err != nil {
		t.Fatal(err)
	}
	if got, err := health.Health(ctx); err != nil || got != (contract.Health{Ready: true}) {
		t.Errorf("health: %v, %v; want ready", got, err)
	}

	want := []contracttest.Call{
		{Fake: "blob-remover", Method: "Quarantine"},
		{Fake: "evicter", Method: "Evict"},
		{Fake: "blob-remover", Method: "DeleteBlob"},
		{Fake: "reconciler", Method: "Reconcile"},
		{Fake: "evicter", Method: "Evict"},
		{Fake: "health", Method: "Health"},
	}
	if got := calls.List(); !slices.Equal(got, want) {
		t.Errorf("calls %v\nwant %v", got, want)
	}
	evicted := search.Evicted()
	vanish := contract.Eviction{Keys: []string{seller}}
	if len(evicted) != 2 || !reflect.DeepEqual(evicted[0], takedown) || !reflect.DeepEqual(evicted[1], vanish) {
		t.Errorf("evicted %v", evicted)
	}
	if got := blobs.Deleted(); !slices.Equal(got, []string{photo.Hash}) {
		t.Errorf("deleted %v", got)
	}
	if got := blobs.Quarantined(); !slices.Equal(got, []string{photo.Hash}) {
		t.Errorf("quarantined %v", got)
	}
	if reconciler.Runs() != 1 || health.Asked() != 1 {
		t.Errorf("reconciled %d times, asked for health %d times; want 1 and 1", reconciler.Runs(), health.Asked())
	}
}

func TestAnEvicterKeepsItsOwnCopy(t *testing.T) {
	search := &contracttest.Evicter{}
	ids := []string{listingID}
	if err := search.Evict(t.Context(), contract.Eviction{IDs: ids}); err != nil {
		t.Fatal(err)
	}
	ids[0] = other.Hash
	search.Evicted()[0].IDs[0] = other.Hash
	if got := search.Evicted()[0].IDs; !slices.Equal(got, []string{listingID}) {
		t.Errorf("evicted %v, want the IDs as they were given", got)
	}
}

func TestControlFakesGiveTheirScriptedAnswers(t *testing.T) {
	busy := errors.New("busy")
	tests := []struct {
		name string
		call func(ctx context.Context) error
		want error
	}{
		{"an evicter that fails", func(ctx context.Context) error {
			search := &contracttest.Evicter{Answer: func(contract.Eviction) error { return busy }}
			return search.Evict(ctx, contract.Eviction{IDs: []string{listingID}})
		}, busy},
		{"a deletion that fails", func(ctx context.Context) error {
			blobs := &contracttest.BlobRemover{DeleteAnswer: func(string) error { return busy }}
			return blobs.DeleteBlob(ctx, photo.Hash)
		}, busy},
		{"a quarantine that fails", func(ctx context.Context) error {
			blobs := &contracttest.BlobRemover{QuarantineAnswer: func(string) error { return busy }}
			return blobs.Quarantine(ctx, photo.Hash)
		}, busy},
		{"a deletion's script isn't a quarantine's", func(ctx context.Context) error {
			blobs := &contracttest.BlobRemover{DeleteAnswer: func(string) error { return busy }}
			return blobs.Quarantine(ctx, photo.Hash)
		}, nil},
		{"a reconcile that fails on its first run", func(ctx context.Context) error {
			reconciler := &contracttest.Reconciler{Answer: func(run int) error {
				if run == 1 {
					return busy
				}
				return nil
			}}
			first := reconciler.Reconcile(ctx)
			if err := reconciler.Reconcile(ctx); err != nil || reconciler.Runs() != 2 {
				return errors.New("the second run didn't pass")
			}
			return first
		}, busy},
		{"a health reporter that can't tell", func(ctx context.Context) error {
			health := &contracttest.HealthReporter{Answer: func() (contract.Health, error) {
				return contract.Health{}, busy
			}}
			_, err := health.Health(ctx)
			return err
		}, busy},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if err := test.call(t.Context()); !errors.Is(err, test.want) || (err == nil) != (test.want == nil) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}

	rebuilding := contract.Health{State: "rebuilding"}
	health := &contracttest.HealthReporter{Answer: func() (contract.Health, error) { return rebuilding, nil }}
	if got, err := health.Health(t.Context()); err != nil || got != rebuilding {
		t.Errorf("health: %v, %v; want %v", got, err, rebuilding)
	}
}

// refuses reports whether err is a strict.Errors with the one refusal problem at path.
func refuses(err error, path string, problem strict.Problem) bool {
	refusals, isErrors := errors.AsType[strict.Errors](err)
	return isErrors && slices.Equal(refusals, strict.Errors{{Path: path, Problem: problem}})
}

func TestControlFakesRefuseWhatTheirSeamRefuses(t *testing.T) {
	answered := false
	search := &contracttest.Evicter{Answer: func(contract.Eviction) error { answered = true; return nil }}
	blobs := &contracttest.BlobRemover{
		DeleteAnswer:     func(string) error { answered = true; return nil },
		QuarantineAnswer: func(string) error { answered = true; return nil },
	}
	ctx := t.Context()
	if err := search.Evict(ctx, contract.Eviction{}); !refuses(err, "$", nostr.NoValue) {
		t.Errorf("an empty eviction: %v, want %q", err, nostr.NoValue)
	}
	err := search.Evict(ctx, contract.Eviction{Keys: []string{"A7"}})
	if !refuses(err, "$.keys[0]", nostr.NotLowercaseHex) {
		t.Errorf("a bad key: %v, want %q", err, nostr.NotLowercaseHex)
	}
	if err := blobs.DeleteBlob(ctx, "photo.jpg"); !errors.Is(err, nostr.NotLowercaseHex) {
		t.Errorf("a bad hash to delete: %v, want %q", err, nostr.NotLowercaseHex)
	}
	if err := blobs.Quarantine(ctx, ""); !errors.Is(err, nostr.NotLowercaseHex) {
		t.Errorf("a bad hash to quarantine: %v, want %q", err, nostr.NotLowercaseHex)
	}
	if answered {
		t.Error("a fake answered a call its seam refuses")
	}
	if len(search.Evicted()) != 2 || len(blobs.Deleted()) != 1 || len(blobs.Quarantined()) != 1 {
		t.Errorf("recorded %d evictions, %d deletions, %d quarantines; want every call: 2, 1 and 1",
			len(search.Evicted()), len(blobs.Deleted()), len(blobs.Quarantined()))
	}
}

func TestControlFakesRecordACallOnAnEndedContextAndRefuseIt(t *testing.T) {
	var calls contracttest.Calls
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	answers := []error{
		(&contracttest.Evicter{Calls: &calls}).Evict(ctx, contract.Eviction{IDs: []string{listingID}}),
		(&contracttest.BlobRemover{Calls: &calls}).DeleteBlob(ctx, photo.Hash),
		(&contracttest.BlobRemover{Calls: &calls}).Quarantine(ctx, photo.Hash),
		(&contracttest.Reconciler{Calls: &calls}).Reconcile(ctx),
	}
	_, healthErr := (&contracttest.HealthReporter{Calls: &calls}).Health(ctx)
	for index, err := range append(answers, healthErr) {
		if !errors.Is(err, context.Canceled) {
			t.Errorf("call %d: %v, want the context's error", index, err)
		}
	}
	if got := len(calls.List()); got != 5 {
		t.Errorf("recorded %d calls, want 5", got)
	}
}
