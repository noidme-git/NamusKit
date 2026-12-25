package ws_test

import (
	"errors"
	"testing"

	"github.com/noidme-git/NamusKit/relay/ws"
)

func TestCheckURLRefusesWhatDialRefuses(t *testing.T) {
	tests := []struct {
		url  string
		want error
	}{
		{"wss://relay.example/", nil},
		{"wss://relay.example:8443/search?x=1", nil},
		{"ws://[::1]:7777/", nil},
		{"ws://relay.example/", ws.ErrCleartext},
		{"ws://localhost:7777/", ws.ErrCleartext},
		{"https://relay.example/", ws.ErrBadURL},
		{"wss://user:secret@relay.example/", ws.ErrBadURL},
		{"wss://relay.example/#part", ws.ErrBadURL},
		{"wss:///feed", ws.ErrBadURL},
	}
	for _, test := range tests {
		t.Run(test.url, func(t *testing.T) {
			if err := ws.CheckURL(test.url); !errors.Is(err, test.want) || (err == nil) != (test.want == nil) {
				t.Errorf("CheckURL: %v, want %v", err, test.want)
			}
		})
	}
}
