package nip99_test

import (
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nip99"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

func TestParseAmountReadsPlainDecimals(t *testing.T) {
	for _, text := range []string{"0", "7", "100", "1500.5", "1500.50", "0.05", "0.000001",
		strings.Repeat("9", 32)} {
		testkit.CheckSeeds(t, "FuzzParseAmount", []byte(text))
		amount, err := nip99.ParseAmount(text)
		if err != nil {
			t.Errorf("%q: got %v, want an amount", text, err)
			continue
		}
		if amount.String() != text {
			t.Errorf("got %q, want %q as it's written", amount.String(), text)
		}
	}
}

func TestParseAmountRefusesAnythingElse(t *testing.T) {
	for _, text := range []string{"", " ", "1 ", "+1", "-1", "1e3", "1E3", "0x10", "1,000", "1_000", "01", "00.5",
		".5", "5.", "1.2.3", "Infinity", "NaN", "١٢٣", "1.5e2", strings.Repeat("9", 33)} {
		testkit.CheckSeeds(t, "FuzzParseAmount", []byte(text))
		if amount, err := nip99.ParseAmount(text); err != nip99.ErrAmount {
			t.Errorf("%q: got %v and %v, want ErrAmount", text, amount, err)
		}
	}
}

func TestAmountsCompareByValue(t *testing.T) {
	tests := []struct {
		a, b string
		want int
	}{
		{"1", "1", 0},
		{"1.50", "1.5", 0},
		{"1.0", "1", 0},
		{"0.5", "1", -1},
		{"9", "10", -1},
		{"99.99", "100", -1},
		{"100", "99.999", 1},
		{"1500.5", "1500.49", 1},
		{"0", "0.01", -1},
		{strings.Repeat("9", 31), "1" + strings.Repeat("0", 31), -1},
	}
	for _, test := range tests {
		a, b := mustAmount(t, test.a), mustAmount(t, test.b)
		if got := a.Compare(b); got != test.want {
			t.Errorf("%s against %s: got %d, want %d", test.a, test.b, got, test.want)
		}
		if got := b.Compare(a); got != -test.want {
			t.Errorf("%s against %s: got %d, want %d", test.b, test.a, got, -test.want)
		}
	}
}

func TestTheZeroAmountIsNone(t *testing.T) {
	var none nip99.Amount
	if !none.IsZero() || mustAmount(t, "0").IsZero() {
		t.Error("the zero Amount is no amount, and 0 is an amount")
	}
}

func TestAmountDecimalsAreTheDigitsAfterItsPointAsWritten(t *testing.T) {
	tests := []struct {
		text string
		want int
	}{
		{"0", 0},
		{"1500", 0},
		{"1500.5", 1},
		{"1500.50", 2},
		{"0.000001", 6},
	}
	for _, test := range tests {
		if got := mustAmount(t, test.text).Decimals(); got != test.want {
			t.Errorf("%s: got %d decimals, want %d", test.text, got, test.want)
		}
	}
	var none nip99.Amount
	if none.Decimals() != 0 {
		t.Error("the zero Amount has no decimals")
	}
}

func TestAmountWholeDigitsAreTheDigitsBeforeItsPoint(t *testing.T) {
	tests := []struct {
		text string
		want int
	}{
		{"0", 1},
		{"0.05", 1},
		{"7", 1},
		{"1500", 4},
		{"1500.50", 4},
		{"9999999999.99", 10},
		{"10000000000", 11},
		{strings.Repeat("9", 32), 32},
	}
	for _, test := range tests {
		if got := mustAmount(t, test.text).WholeDigits(); got != test.want {
			t.Errorf("%s: got %d digits before the point, want %d", test.text, got, test.want)
		}
	}
	var none nip99.Amount
	if none.WholeDigits() != 0 {
		t.Error("the zero Amount has no digits")
	}
}
