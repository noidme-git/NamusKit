# Relay modules

Go packages for the server side of apps built on Nostr: the rules that decide which events a relay accepts, and the
services around a relay. They're generic, so an operator composes them for any app and passes in the app's own
values (hosts, word lists, keys, limits); the values in the packages are neutral defaults. MIT, as the rest of the
repository.

This folder is one Go module, kept outside the Swift package's sources. The repository's `go.work` uses it, so Go
commands run from the repository's root as well as from here.

## What's here

Each folder that holds Go files is a package, and its doc comment says what it does and how to use it: read it with
`go doc ./relay/bans`, for example. [docs/KITS.md](../docs/KITS.md#relay-modules) lists every package by level.

| Folder | What it holds |
|---|---|
| [`cmd/`](cmd) | the programs an operator runs, each described in its doc comment |
| [`policy/`](policy), [`search/`](search) | the packages behind the write policy and the search relay |
| [`templates/`](templates) | ready-made settings as JSON, with neutral values, to start from |
| [`testkit/`](testkit), [`vectors/`](vectors) | what every package's tests share, and the reader of the kits' relay vectors |
| [`harness/`](harness) | a real relay in Docker, for the few tests that need one |
| [`layout/`](layout) | the tests that hold this folder, and these documents, to the rules below |

Every other folder is a package, some with a smaller one or their test support inside.

## Levels

Every package names its level in its doc comment, on a line of its own, and uses only its own level and those
below. The layout tests check this on every run.

| Level | Declared as | What it holds | Its rule |
|---|---|---|---|
| Atom | `Level: atom.` | a value, a rule, a parser or a seam (an interface) | no I/O, no logging, no clock and no shared randomness: the time and random bytes come in as values |
| Molecule | `Level: molecule.` | a composition of atoms that gives the same result for the same input | takes the time as a `func() time.Time` and randomness as an `io.Reader`; no I/O |
| Organism | `Level: organism.` | I/O and state: files, sockets, processes, the clock; every command and every seam's implementation that does I/O | takes its clock, stores and network through its constructor |
| Template | `Level: template.` | a ready-made wiring of organisms for one kind of use, with neutral values | uses any level below it |

- **Test support** (fakes, a manual clock, fixtures) declares its level like any package, says so on the line beside
  it, `Test support.`, and only tests and other test support import it. A package in a folder named for its parent's
  tests (`nostr/nostrtest`), or one that imports `testing` outside its tests, is test support and carries the line.
- **A deployment is not a level here.** An operator's own instance files, with their profiles, lists and secret
  paths, belong to the operator who runs them, and stay out of this tree. The format (`instance`) and a neutral
  sample (`templates/instance/sample.json`, with documentation names and addresses only) are public.

## Rules every package follows

- **The standard library only.** A module from outside it comes with the maintainers' decision, which the layout
  tests' allowlist names, and goes to the one package that needs it; `THIRD-PARTY-NOTICES.md` names it with its
  licence. Add or change one in this folder with the workspace off, `GOWORK=off go get <module>@<version>`, not with
  `GOFLAGS=-mod=mod` from the root. Run `GOWORK=off go mod tidy` only once that package imports the module: tidy drops
  a module nothing imports, and the layout tests then fail on its allowlist entry and its notice. Before committing
  go.mod, check from the root that the module loads alone: `GOWORK=off go -C relay list -deps -test ./...`. go.sum
  pins every module's hashes, and the module isn't vendored.
- **Nothing global.** No package-level state and no side effects at start: clocks, randomness, stores and the network
  come in through constructors, and a refusal is a constant. The layout tests check that no non-test file declares a
  variable at its package's top level.
- **No app inside.** No host, word list, key or product rule. An app's values are parameters.
- **Secrets and logs.** Both keep to [Security of the relay modules](#security-of-the-relay-modules) below.
- **Bounded servers.** Only `httpserver` makes an HTTP server: its `http.Server` literal sets the header, read, write
  and idle timeouts and the header's size, and limits a request's body with `http.MaxBytesHandler`, whatever each
  route bounds of its own. It refuses a bound of zero, which net/http reads as none, and counts its error log, whose
  lines name clients' addresses, rather than writing it. The layout tests refuse a server any other package makes,
  check each server's bounds, and refuse net/http's own `ListenAndServe` and `Serve`, which bound nothing.
- **Bounded state.** A map grows with what goes into it, so every map an organism keeps in a struct's field says
  what bounds it in a note that starts `Bound:`: `fixed` for a set its configuration or its code gives as it starts,
  or else the bound and the test that shows it kept, the map evicting or its owner refusing past it. The layout
  tests refuse a map with no note, and a note that names a test its package doesn't declare. A store that grows with
  what clients send keeps to a bound of its own. Past theirs (`MaxFacts`), the policy facts forget what no rule needs
  to stay as strict, the keys they first saw longest ago among it, so the relay goes on taking what its rules accept;
  past their held events' bytes (`MaxHeldBytes`), they refuse an event to hold. A blob namespace (`maxStoredBlobs`),
  the case journal (`MaxCases`, `MaxTraces`) and the evidence store (`MaxObjects`) refuse past theirs.
- **Private control sockets.** Only `control` listens on a Unix socket: the socket is mode 0600 in a mode 0700
  folder, and both belong to the one user the service and the commands that give it orders run as, so each refuses a
  socket or a folder another user made, even as root. The layout tests refuse a Unix socket in any other package.
- **Documented.** A doc comment on every exported name; `gofmt` and `go vet` clean.

## Who runs as whom

`render` gives the units, the users and the folders an instance's services run with on its host. The modules that
share the relay's files run as one user, the services' user, as the ban list (`banfile`), a ticket's draft (`spool`)
and a control socket (`control`) are each their owner's alone. A module that shares none of them, as the gate and the
push relay today, runs as a user of its own.

What keeps the services of one user apart is each unit's sandbox. A service can't see a folder it doesn't open, so the
relay's, which reads what strangers send, sees none of the moderation worker's cases, evidence or keys; and none can
trace another or read its memory. The package's documentation says what each may open and what the walls leave, and
gives the paths each command's configuration must name.

## Security of the relay modules

These packages read what strangers send and hold an operator's keys, so a way around a rule they enforce is a
vulnerability.

- **Reporting.** Report it privately, by the route [SECURITY.md](../SECURITY.md) gives, never in a public issue or
  pull request. Name the package, as in `relay/gate`, and the commit, and show it with a failing test on fakes if you
  can. Leave out real keys, addresses and events. An issue in someone's running relay goes to its operator.
- **Secrets.** A secret lives in a file of its own, mode 0600, and is never printed: not in a log, an error or a
  command's output. A profile or an instance file names the file, never its value, and refuses a value shaped like a
  key. Only `keyfile` reads the file, refusing one that others may read, and only it keeps the file's path: the
  layout tests refuse any other package that uses the path `SecretPath` gives, or reads the paths a `Secrets` map
  holds outside `config` and `instance`, which declare and carry them.
- **Logs.** Logs hold counts and codes only, in a program's own fixed words: how many events it took, which check
  failed, when it tries again. They never hold a person's key, address or place, an event's ID or contents, or what
  someone searched for. Each command has a test that runs it and checks its log for what the run carried
  (`testkit.Never`).
- **What a public pass shows.** A person may publish a push pass so that strangers can reach them. Each push through
  such a public pass shows the push relay a key and a device together, which links the two. The relay doesn't need to
  keep that, so neither goes in a log, and an operator who offers public passes says so in their privacy notice.

## Tests

Tests are table-driven, and need nothing but Go. From the repository's root:

```sh
go vet ./relay/... && go test ./relay/...
```

or `go vet ./... && go test ./...` from this folder. One package's tests run alone, as in `go test ./relay/bans`, and
the layout tests, which check the rules on this page, with `go test ./relay/layout`.
[CONTRIBUTING.md](../CONTRIBUTING.md#checks-on-every-pull-request) lists the checks CI runs on this folder. On a
machine several people build on, run them through its build queue, so heavy jobs take turns.

Each area of the kit's vectors, which `relay-vectors/MANIFEST.json` lists, is read by a Go test that calls
`vectors.Require` with the area's name in quotes, so the two sides can't drift apart unseen. An area no Go test reads
yet is on the layout tests' kit-only list, with the reason, or they fail.

## Contributing to the relay modules

[CONTRIBUTING.md](../CONTRIBUTING.md) covers the repository: commits, checks and public API. A change in this folder
also keeps to these, and to the rules above:

- **Give a package one level.** Declare its [level](#levels) in its doc comment, import only that level and those
  below, and add the package under that level in [docs/KITS.md](../docs/KITS.md#relay-modules).
- **Test first, with fakes.** A test reaches every seam through a fake, and time through an injected clock:
  `testkit.NewManualClock` makes one the test moves by hand. No sleeps, and no real keys: `nostrtest` and `sealtest`
  make test keys from a short seed.
- **Use no network.** A test may serve and call itself on the machine's own loopback address, and nothing beyond it.
- **Put a test that needs a real relay behind the `harness` build tag**, in `harness`. It runs strfry in Docker, on
  Linux, so `go test` leaves it out unless asked, and CI runs it only on demand:

  ```sh
  go test -tags harness -count=1 -timeout 40m -v ./relay/harness/...
  ```

  The first run builds strfry from source, which can take longer than the 10 minutes Go allows by default. Where
  Docker can't run the relay, its tests skip, and only `-v` shows that they did and why; with
  `RELAY_HARNESS_REQUIRE_DOCKER=1` they fail.
- **Name no app, host or brand.** The layout tests check the tree against a list of such names when
  `RELAY_NAMES_FILE` is set to the list's path. Keep the list outside the tree, as it would publish the very names it
  guards. Without it the tests say so and check the rest: private keys, home folders and addresses that aren't kept
  for documentation.
- **Keep deployments out.** Nothing here deploys: no test or CI job reaches anyone's server, zone or tunnel, and a
  command reaches only what its operator's settings name. An operator's instance pages (the files that describe a
  deployment), word lists, keys, deploy scripts and runbooks never enter this repository; they stay in the operator's
  own private one.
