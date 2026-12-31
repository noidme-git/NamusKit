package instance_test

import (
	"testing"

	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/strict"
)

func TestClientAddressHeaderIsRead(t *testing.T) {
	got, err := instance.Parse([]byte(withModules(`{"module":"relay","data":"/var/lib/sample/relay","port":7777,` +
		`"clientAddressHeader":"x-client-address"},` +
		`{"module":"gate","data":"/var/lib/sample/gate","port":7778,"profile":"gate.json"}`)))
	if err != nil {
		t.Fatalf("refused: %v", err)
	}
	if header := got.Modules[0].ClientAddressHeader; header != "x-client-address" {
		t.Errorf("the relay's header %q, want x-client-address", header)
	}
	if header := got.Modules[1].ClientAddressHeader; header != "" {
		t.Errorf("a module that names no header: %q, want none", header)
	}
}

func TestClientAddressHeaderIsChecked(t *testing.T) {
	const relay = `{"module":"relay","data":"/var/lib/sample/relay","port":7777,"clientAddressHeader":`
	const search = `{"module":"search","data":"/var/lib/sample/search","port":7779,"profile":"search.json",` +
		`"clientAddressHeader":`
	refused := func(problem strict.Problem) strict.Errors {
		return strict.Errors{{Path: "$.modules[0].clientAddressHeader", Problem: problem}}
	}
	tests := []struct {
		name, modules string
		want          strict.Errors
	}{
		{"a header's name", relay + `"x-client-address"}`, nil},
		{"none, as an empty name", relay + `""}`, nil},
		// RFC 9110's token: letters, digits and these marks, here in lower case, but for "^" and "_".
		{"every mark a field's name may hold that the relay matches", relay + quoted("!#$%&'*+-.`|~09az") + `}`,
			nil},
		// strfry sets the 0x20 bit of each byte of a header's name as it reads a request, so "^" reads as "~" and
		// "_" as DEL, and a name holding either never matches the header a front sends.
		{"a caret, which the relay reads as a tilde", relay + `"x-client^address"}`, refused(instance.BadHeaderName)},
		{"an underscore, which the relay reads as DEL", relay + `"x_client_address"}`,
			refused(instance.BadHeaderName)},
		{"on a module other than the relay and the search relay", `{"module":"gate","data":"/var/lib/sample/gate",` +
			`"port":7778,"profile":"gate.json","clientAddressHeader":"x-client-address"}`, refused(instance.NotTaken)},
		// The search relay budgets each client's reads by its address, so it runs only with the header its front
		// gives it in: an instance that names none is refused, rather than run with every client as one.
		{"on the search relay", search + `"x-client-address"}`, nil},
		{"none on the search relay", search + `""}`, refused(instance.Missing)},
		{"a search relay's that the relay can't match", search + `"x_client_address"}`,
			refused(instance.BadHeaderName)},
		{"an upper-case letter, which no header's name the relay reads holds", relay + `"X-Client-Address"}`,
			refused(instance.BadHeaderName)},
		{"a space", relay + `"x-client address"}`, refused(instance.BadHeaderName)},
		{"a colon, which ends a field's name", relay + `"x-client-address:"}`, refused(instance.BadHeaderName)},
		{"a letter beyond ASCII", relay + `"x-clïent-address"}`, refused(instance.BadHeaderName)},
		{"a quote", relay + quoted(`x-"client"`) + `}`, refused(instance.BadHeaderName)},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			_, err := instance.Parse([]byte(withModules(test.modules)))
			checkRefusals(t, err, test.want)
		})
	}
}
