// Package instance reads an instance file: one deployment of the relay's modules, as its operator describes it. The
// file gives the instance's name; its host (provider, region, size and addresses); the hostnames it answers on; the
// modules it runs, each with its data folder, its profile, its port and its route, and the release the relay's
// software is pinned to; how long each store keeps personal data; where backups go, the key they're sealed to and
// what they hold; how the monitor checks it; and the paths of the files that hold its secrets, never their values. A
// deployment's own values are all here, so what renders its configuration needs nothing else.
//
// Parse reads a file strictly, as strict reads every file the relay reads, refusing a value shaped like a key
// wherever it stands, then checks what the format asks of each part. It returns every refusal at once, each at its
// JSON path, and never repeats a value: a refused value may be a secret.
//
// Authorize is the check every deploy step makes first: a deploy runs only with a reference to where its OK is
// written, a note and its line or a date and the words; a dry run needs none.
//
// An instance belongs to its operator, and so do the files it names: the format and a neutral sample are public,
// an operator's own instance files are not.
//
// Level: atom.
package instance
