# Security

NamusKit's kits protect people's data. They sign and seal it (NamusKitIdentity), encrypt private messages with NIP-44
and NIP-59 gift wraps (NamusKitNostr), keep group keys by epoch (NamusKitGroups) and sign mesh packets (NamusKitMesh),
and they read untrusted input: links, pushes and wire formats. A way around any of that is a vulnerability.

The relay modules in `relay/` are in scope too: name the package, as in `relay/gate`;
[their README](relay/README.md#security-of-the-relay-modules) gives their rules for secrets and logs.

## Supported versions

The latest minor version is supported: while that's 0.1, fixes come in 0.1.x. A fix lands on `main` first and goes out
in a patch version, and [CHANGELOG.md](CHANGELOG.md) lists it under Security. An earlier minor version gets no fixes, so
update to the latest one to have them.

## Reporting a vulnerability

Please don't report a vulnerability in a public issue, pull request or discussion. Report it privately through GitHub's
private vulnerability reporting: on the repository's Security tab, choose Report a vulnerability, or open
[the form](https://github.com/noidme-git/NamusKit/security/advisories/new) directly.

Say which kit and which type or function it's in, and the version or commit you found it on; what someone could do
with it, and what they would need first; and the steps that show it, best of all a failing test. Please keep it private
until a version with the fix is out.
