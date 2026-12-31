package main

import (
	"time"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/httpserver"
)

// defaultLimits are the bounds the server keeps on a client where its configuration gives none: ten seconds to send a
// request's header, ten minutes to send the whole request and to take its answer, two minutes for an idle connection,
// and 16 KiB of header. A deployment sets read and write to fit its largest blob on the slowest network it serves.
func defaultLimits() httpserver.Limits {
	return httpserver.Limits{ReadHeader: config.Duration(10 * time.Second), Read: config.Duration(10 * time.Minute),
		Write: config.Duration(10 * time.Minute), Idle: config.Duration(2 * time.Minute), HeaderBytes: 16 << 10}
}

// largestBody is the most bytes any route reads of a request's body on a server of list's namespaces: the largest
// blob any of them takes, or the largest report and the byte that shows one is too long, whichever is more. The
// server reads no request's body past it (package httpserver), whatever its route bounds of its own: an upload by its
// namespace's largest blob, and a report by the largest report.
func largestBody(list []blob.Namespace[*site]) int64 {
	largest := int64(bloblife.MaxReportBytes) + 1
	for _, space := range list {
		largest = max(largest, int64(space.Profile.rules.MaxBytes))
	}
	return largest
}
