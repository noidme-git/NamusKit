package testkit

import (
	"os"
	"reflect"
	"testing"
)

// CheckLoad has load read a program's own file, such as its configuration, from path, where it writes given with the
// keys PlantKeys plants in it, and fails t unless load keeps what every such loader promises: the same result on each
// reading; a refusal within strict's bounds that repeats no key (CheckRefusal), and no value with it; and no file
// taken with a key written in it (JSONRead.HoldsKey). It returns what load took, and whether it took the file, for a
// loader's fuzz test to hold to that loader's own rules.
func CheckLoad[T any](t testing.TB, path string, given []byte, load func(path string) (T, error)) (T, bool) {
	t.Helper()
	planted := PlantKeys(given)
	if err := os.WriteFile(path, planted, 0o600); err != nil {
		t.Fatal(err)
	}
	loaded, err := load(path)
	CheckRefusal(t, err)
	if again, errAgain := load(path); !reflect.DeepEqual(again, loaded) || !reflect.DeepEqual(errAgain, err) {
		t.Errorf("read once as %+v, %v; then as %+v, %v", loaded, err, again, errAgain)
	}
	var none T
	switch {
	case err != nil && !reflect.DeepEqual(loaded, none):
		t.Errorf("refused with %v, giving %+v", err, loaded)
	case err == nil && ReadJSON(planted).HoldsKey():
		t.Errorf("took a file with a key written in it")
	}
	return loaded, err == nil
}
