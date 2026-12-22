# Security

NamusKit's kits protect people's data. They sign and seal it (NamusKitIdentity), encrypt private messages with NIP-44
and NIP-59 gift wraps (NamusKitNostr), keep group keys by epoch (NamusKitGroups) and sign mesh packets (NamusKitMesh),
and they read untrusted input: links, pushes and wire formats. A way around any of that is a vulnerability.

## Supported versions

NamusKit has no tagged release yet. The latest commit on `main` is the one supported version, and fixes land there.

## Reporting a vulnerability

Please don't report a vulnerability in a public issue, pull request or discussion. Report it privately through GitHub's
private vulnerability reporting: on the repository's Security tab, choose Report a vulnerability, or open
[the form](https://github.com/noidme-git/NamusKit/security/advisories/new) directly.

Say which kit and which type or function it's in, and the commit you found it on; what someone could do with it, and
what they would need first; and the steps that show it, best of all a failing test. Please keep it private until a fix
is on `main`.
