// Package instance reads an instance file: one deployment of the relay's modules, as its operator describes it. The
// file gives the instance's name; its host (provider, region, size and addresses); the hostnames it answers on; the
// modules it runs, each with its profile, its port and its route; how long each store keeps personal data; where
// backups go; how the monitor checks it; and the paths of the files that hold its secrets, never their values.
//
// Parse reads a file strictly, as strict reads every file the relay reads, refusing a value shaped like a key
// wherever it stands, then checks what the format asks of each part. It returns every refusal at once, each at its
// JSON path, and never repeats a value: a refused value may be a secret.
//
// An instance belongs to its operator, and so do the files it names: the format and a neutral sample are public,
// an operator's own instance files are not.
//
// Level: atom.
package instance
