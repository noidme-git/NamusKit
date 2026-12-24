package main

import (
	"cmp"
	"log"
	"net/http"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
)

// The limits a server keeps when its configuration gives none.
const (
	defaultReadHeader  = 10 * time.Second
	defaultRead        = 10 * time.Minute
	defaultWrite       = 10 * time.Minute
	defaultIdle        = 2 * time.Minute
	defaultHeaderBytes = 16 << 10
)

// limitsConfig bounds what one client may hold of the server: the time to send its request's header, and the whole
// request with its body, the time to take its answer, the time an idle connection stays open, and its header's
// bytes. A request's body is bounded by its route: an upload by its namespace's largest blob, and a report by the
// largest report. Zero keeps the default; a deployment sets read and write to fit its largest blob on the slowest
// network it serves.
type limitsConfig struct {
	// ReadHeader is the time to send a request's header; zero means ten seconds.
	ReadHeader config.Duration `json:"readHeader"`
	// Read is the time to send a whole request, its body with it; zero means ten minutes.
	Read config.Duration `json:"read"`
	// Write is the time to take an answer, from the end of the request's header; zero means ten minutes.
	Write config.Duration `json:"write"`
	// Idle is the time a connection stays open between requests; zero means two minutes.
	Idle config.Duration `json:"idle"`
	// HeaderBytes is the most bytes a request's header holds; zero means 16 KiB.
	HeaderBytes config.Size `json:"headerBytes"`
}

// newHTTPServer makes the server that answers with handler, within limits. Its own error log, whose lines name a
// client's address, writes nothing: each line only counts, through counted.
func newHTTPServer(handler http.Handler, limits limitsConfig, counted func()) *http.Server {
	return &http.Server{
		Handler:                      handler,
		ReadHeaderTimeout:            cmp.Or(time.Duration(limits.ReadHeader), defaultReadHeader),
		ReadTimeout:                  cmp.Or(time.Duration(limits.Read), defaultRead),
		WriteTimeout:                 cmp.Or(time.Duration(limits.Write), defaultWrite),
		IdleTimeout:                  cmp.Or(time.Duration(limits.Idle), defaultIdle),
		MaxHeaderBytes:               int(cmp.Or(limits.HeaderBytes, defaultHeaderBytes)),
		DisableGeneralOptionsHandler: true,
		ErrorLog:                     log.New(countedLines(counted), "", 0),
	}
}

// countedLines is a log's writer that counts each line it's given, and writes none of it.
type countedLines func()

// Write counts a line, and drops it.
func (count countedLines) Write(line []byte) (int, error) {
	count()
	return len(line), nil
}
