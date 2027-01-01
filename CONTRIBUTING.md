# Contributing to NamusKit

Thank you for helping. Read [docs/KITS.md](docs/KITS.md) first: it maps the kits and their layers, and sets the rules
every kit follows, from naming and the five folder levels to logging and tests. To report a vulnerability, follow
[SECURITY.md](SECURITY.md) instead of opening an issue.

## Build and test

```sh
swift build
swift test
```

Tests use Swift Testing, with injected clocks and in-memory stores: no network, no sleeps and no real keychain. A test
sits at the same level as the code it drives, under `Tests/<Kit>Tests/`. Add a test that fails before your change and
passes after it.

The Namus language's compiler front end is a package of its own, in `Tools/namus`, which no app links. Its tests are
the main check of the 1.0 draft's conformance vectors and examples in [docs/namus/1.0](docs/namus/1.0/README.md); the
root package's tests check only that the lowered projects there are valid 0.1 projects. Run them after changing the
language, its kits or those documents:

```sh
swift test --package-path Tools/namus
```

The language and its kits, NamusKitLanguage, NamusKitRenderer and NamusKitRendererTesting, are a draft, on hold.

For a change in `relay/`, also follow
[Contributing to the relay modules](relay/README.md#contributing-to-the-relay-modules).

## Checks on every pull request

GitHub runs `.github/workflows/ci.yml` on every pull request and every push to `main`, once a week, and on demand. It
can only read the repository, uses no secret, keeps nothing between runs and checks out without keeping a credential,
so it's safe to run on anyone's pull request. Every job runs on one of GitHub's free runners, and each action is pinned
to a commit, with its tag beside it. `Tools/ci/test_workflow.py` checks all of this: after changing the workflow, run
`python3 -I -B -m unittest discover -s Tools/ci -p 'test_*.py'`.

- **Tools**, on Linux: the Python tests of every folder in `Tools` that has them (`publish-guard`, `release-gate`,
  `docs`, `ci`, `nostr-conformance` and `relay-vectors`); the publish guard over every tracked file
  (`python3 -I -B Tools/publish-guard/guard.py tree --checkout .`), which fails on a home folder's path, an email
  address outside the example domains, or a file a machine makes for itself, such as `.DS_Store`; and last, the
  release gate's check that every word is in every language and reviewed
  (`python3 -I -B Tools/release-gate/catalogs.py .`), which fails while any word awaits review.
- **macOS**, on the `xcode-27` runner image, the one free image whose Xcode has the Swift that `Package.swift` needs:
  `Tools/ci/xcode.py` picks the newest Xcode 27 with that Swift, a release before a release candidate and never a
  beta. The job prints the system's version, and the display's scale and the accessibility settings drawn tests read.
  It builds, then runs a canary by itself, the suite `MachineCanaryTests`, which checks what the drawn tests assume of
  the Mac they run on. If the canary is red, the runner's Mac differs from what they assume, and your change is
  probably not the cause: the failure says what differs and which tests that breaks, and the job stops there. Then the
  job runs the whole suite with `NAMUSKIT_RELEASE_GATE=1`, eight test cases at a time, and tests `Tools/namus`.
- **iOS**, on the same image and Xcode, once the macOS job has ended, with the release gate's iPhone simulator, in two
  steps: every run builds the suite for testing (`xcodebuild build-for-testing`), and every run but a pull request's
  then tests what it built on the simulator (`xcodebuild test-without-building`), unsigned, as the release gate does.
- **Relay**, on Linux, with the Go that `relay/go.mod` names, from the repository's root, where `go.work` uses the
  relay module, and with `GOFLAGS=-mod=readonly`, so no step changes `go.mod` or `go.sum`: `gofmt -l relay` must list
  no file; `go mod download` and `go mod verify` check the dependencies against `go.sum`;
  `GOWORK=off go -C relay list -deps -test ./...` loads every package and test without the workspace, so a `go.sum`
  that lacks an entry fails; then `go vet ./relay/...`, and `go test -race ./relay/...` with the race detector.

To run the same checks yourself before you push, on a Mac with Xcode 27, from the repository's root: the release gate
runs the word check, then the macOS and iOS jobs' suites; the publish guard over every tracked file is the Tools job's
check; and the tests of `Tools/namus` are the macOS job's last step:

```sh
Tools/release-gate/run.sh
python3 -I -B Tools/publish-guard/guard.py tree --checkout .
swift test --package-path Tools/namus
```

For the relay module, run the Relay job's steps from the repository's root, with Go 1.26 or later. They run in a
subshell, so `GOFLAGS` is set for them alone, as in the job, and not for the go commands you run after them. With
`GOFLAGS=-mod=readonly` no step changes `go.mod` or `go.sum`; `gofmt -l relay` lists nothing when every Go file is as
gofmt writes it; `go mod download` and `go mod verify` check that the dependencies are as `go.sum` records them; and
listing every package and test with `GOWORK=off` checks that `go.sum` is whole without `go.work`:

```sh
(
  export GOFLAGS=-mod=readonly
  gofmt -l relay
  go mod download && go mod verify
  GOWORK=off go -C relay list -deps -test ./... > /dev/null
  go vet ./relay/...
  go test -race ./relay/...
)
```

`Tools/release-gate/run.sh` runs its own tests, the word check and the canary, then the whole suite with
`NAMUSKIT_RELEASE_GATE=1` on the Mac and on an iPhone simulator, which is what the macOS and iOS jobs run on `main`;
"Before a release: the release gate" below says what each step proves. It stops at the first step that fails, so while a
word awaits review it stops before the suites; run the Mac suite as the macOS job does, with
`NAMUSKIT_RELEASE_GATE=1 swift test --experimental-maximum-parallelization-width 8`. For a tool you changed, run its
tests as the Tools job does:
`python3 -I -B -m unittest discover -s Tools/<tool> -p 'test_*.py'`.

CI doesn't run the cross-check with nostr-tools, which needs an npm install, or build the documentation website; run
those as the sections below describe.

## Commits and pushes

A commit's message says what changed and why, for someone reading the history later. Write a command as a contributor
runs it (`swift test --filter LogCoverageTests`), and refer only to what a reader of the repository can open: a file, a
commit, an issue or pull request, a published specification. Never a private tool, log, plan or path.

Whatever reaches a public repository stays public, a file that a later commit deletes included. The publish guard,
`Tools/publish-guard`, reads every commit a push would publish and every file at each of them, text or binary, and
stops the push if any names your machine: your home folder, the checkout's path or the machine's names, such as the
path a compiled Python file keeps of its source. Git runs it before a push only in a clone that turns it on, so turn it
on once in your clone, before your first push, and every worktree of the clone runs it:

```sh
git config core.hooksPath Tools/publish-guard/hooks
```

It reads only what the remote doesn't have yet, so a first push to a new remote reads all the history it publishes.
To read the whole history yourself, run `python3 -I Tools/publish-guard/guard.py push --checkout . -- --all`.

## Public API and versions

Every kit shares one version, and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html). While
the version is 0.x, a patch version (0.1.1) only fixes, and changes no public API; a minor version (0.2.0) may add,
deprecate and remove it.

From 0.1.0, public API is deprecated before it's removed. Deprecate a declaration in a minor version with
`@available(*, deprecated, message: "Use … instead.")`, naming what replaces it, and keep it working; remove it no
sooner than the next minor version, so one deprecated in 0.2.0 may go in 0.3.0. Before 0.1.0 there was nothing to
deprecate: an old public form was deleted outright, in the change that added its replacement.

The kits [README.md](README.md) marks as a draft (NamusKitLanguage, NamusKitRenderer and NamusKitRendererTesting) are
outside these rules while they're drafts: any version may change them, and each change still gets a line in
CHANGELOG.md.

Every change an app's developer notices gets a line in [CHANGELOG.md](CHANGELOG.md), under `## [Unreleased]` and one
of Added, Changed, Deprecated, Removed, Fixed and Security: the kit, what changed for an app, and what replaces anything
deprecated or removed. When a version is tagged, its lines move under its own heading, with the date.

## Before a release: the release gate

Before a release is tagged, run the release gate. It isn't part of the everyday `swift test`. It takes `swift test`'s
options, such as `--scratch-path`, and with `SWIFT="xcrun swift"` it runs on Xcode's toolchain:

```sh
Tools/release-gate/run.sh
SWIFT="xcrun swift" Tools/release-gate/run.sh
```

It runs its own tests, then fails while any word in any kit's String Catalog (`Sources/<Kit>/Resources/*.xcstrings`) is
missing from a language the package ships, or is in a state other than "translated", such as "needs_review". The package
ships every language any catalogue has: one kit's words show on the same screens as another's, so a kit in fewer
languages would read in English among words in the person's language. The everyday tests accept words awaiting review,
so a kit can grow before its words are reviewed; a release can't, since those words are what VoiceOver says. Mark a
word "translated", in Xcode's String Catalog editor, only once its translation has been reviewed.

Each Hindi, Tamil and Telugu word marked "translated" has been reviewed by an AI reviewer, for meaning, naturalness,
register, consistency and plural forms, and each change that reviewer proposed was checked by a second AI reviewer
before it was applied. No native speaker has reviewed these words yet. If you speak one of these languages, corrections
are welcome as an issue or a pull request.

Then the gate builds the package and runs the canary by itself, as the macOS job does: `MachineCanaryTests` checks what
the drawn tests assume of the Mac they run on. If it's red, your Mac differs from what they assume, the failure says
what differs and which tests that breaks, and the gate stops before the whole suite.

Then the gate runs the whole suite with `NAMUSKIT_RELEASE_GATE=1`, on the Mac, eight test cases at a time as the macOS
job runs it, and then on an iOS simulator, unsigned as in the iOS job. The tests that read the compiled translations,
which the everyday suite skips where the build compiled no String Catalogs, run under the gate and fail there instead:
NamusKitUI's words resolve from the built bundle in each language, and the count words its components' tests read take
their forms for one and for several in English, Hindi, Tamil and Telugu; the count words NamusKitChatsUI's and
NamusKitListingsUI's tests read take theirs in English. The everyday tests of those three kits check, in each kit's
catalogue itself, that every count word it holds has both forms in each language; no other kit's tests check its count
words yet. On iOS, text grows with Dynamic Type, so the tests at the largest text size run there, and so does the code
only iOS builds. The gate builds with SwiftPM's default build system, which compiles String Catalogs, so don't pass it
`--build-system native`. The iOS run needs Xcode and an iPhone simulator: `IOS_DESTINATION` names one, as xcodebuild's
`-destination` (`platform=iOS Simulator,id=<udid>`), and by default the gate takes the first iPhone simulator on the
newest iOS.

The full accessibility audit (`performAccessibilityAudit` over the component gallery) needs an app host and a UI test
bundle, which a Swift package can't declare, so it isn't part of the gate; the package's tests prove the same
properties offscreen instead, as [docs/KITS.md](docs/KITS.md) says under "Accessibility, proven".

Once the gate passes, build the documentation website from the same commit, as the next section says, and publish it
with the release, so what the site documents is what's tagged.

## Build the documentation website

The website, [noidme-git.github.io/NamusKit](https://noidme-git.github.io/NamusKit/), has the DocC documentation of the
kits, a landing page listing them by layer and naming the commit it was built from, and a gallery of every public
NamusKitUI component in each built-in theme, light and dark. Build it on a Mac with Xcode 27 or later and `python3`,
into `build/site`, which git ignores, or into a folder you name:

```sh
Tools/docs/build-site.sh
Tools/docs/build-site.sh ~/namuskit-site
```

It takes three steps, all with Xcode's own tools and no package plugin:

1. The documentation: `xcodebuild docbuild` for iOS, then DocC's static-hosting transform for each library product
   in `Package.swift`, so each kit sits at `<kit>/documentation/<kit>/`, such as
   `namuskitcore/documentation/namuskitcore/`.
2. The gallery: `WebsiteGalleryTests`, in NamusKitUIGallery's tests (`NamusKitUIGalleryTests`), draws every sample
   the UI kit's render tests draw, from the same list, into `gallery/` as AVIF images with a manifest. The test writes
   only when `NAMUSKIT_GALLERY_OUTPUT` names a folder; in a plain `swift test` it checks the listing and skips the
   drawing.
3. The pages: `Tools/docs/pages.py` writes `index.html` from `docs/KITS.md`, the README's first paragraph and the
   platforms and library products `Package.swift` declares, listing only the kits that are library products (not the
   gallery or the harness made for the package's own tests), naming the commit the site is built from, and
   `gallery/index.html` from the gallery's manifest. Both are plain HTML and CSS, with no scripts and nothing loaded
   from elsewhere.

`Tools/docs/build-site.sh --help` lists its options: `--derived-data` and `--scratch-path` for the build folders, taken
from where you run it, `--hosting-base-path` for a site served from somewhere other than `/NamusKit/`, and
`--no-gallery`. It refuses to empty a folder it didn't build. Before building it runs the tests of the site's scripts
and of the publish guard (`python3 -I -m unittest discover -s Tools/docs -p 'test_*.py'`, and the same for
`Tools/publish-guard`), and it stops if a kit's documentation is built but `docs/KITS.md` doesn't list it, if the
README's list of kits and `docs/KITS.md` name different kits, or if the publish guard finds that the site names the
machine it was built on (a path, in any file, text or binary, its long names, or the checkout folder's name in a kit's
identifier) or has an email address at a domain not kept for examples (`example.com`, `.example`, `.invalid`,
`.test`). Clone into a folder of any name.

To look at the site before it's published, serve the folder under the path it's built for, then open
`http://localhost:8000/NamusKit/`:

```sh
mkdir -p /tmp/site-preview && ln -sfn "$PWD/build/site" /tmp/site-preview/NamusKit
python3 -m http.server --directory /tmp/site-preview 8000
```

The gallery files each sample under the highest level among the components it shows, read from the folders under
`Sources/NamusKitUI/`, so a new sample, or a component that moves level, needs nothing listed by hand. The built site
isn't committed: maintainers publish it to GitHub Pages with each release.

## Cross-check NamusKitNostr with nostr-tools

NamusKitNostr is also checked against an independent Nostr implementation,
[nostr-tools](https://github.com/nbd-wtf/nostr-tools), in both directions: nostr-tools verifies the events, NIP-44
payloads, gift wraps, filters and messages NamusKitNostr writes, and NamusKitNostr verifies the same made by
nostr-tools. Run it after changing NamusKitNostr, with Node.js 20 or later installed:

```sh
Tools/nostr-conformance/run.sh
```

It takes `swift test`'s options, such as `--scratch-path`, and `SWIFT="xcrun swift"` picks Xcode's toolchain. It's a
separate step: `swift test` alone needs no Node, and skips the tests that read nostr-tools' output.
[Tools/nostr-conformance/README.md](Tools/nostr-conformance/README.md) says what it checks and how to move to a newer
nostr-tools. When the check finds a difference, fix it in NamusKitNostr, with a test that fails first.
