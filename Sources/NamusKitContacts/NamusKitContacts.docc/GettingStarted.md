# Getting started

Keep contacts, share an invite, ask and answer, and check each other's keys.

## Create the store

A ``ContactStore`` needs the app's identity, which signs and opens its messages, and a file store for its state. Give
it the profile your requests and acceptances carry: your name, and any data of the app's own, such as where to reach
you.

```swift
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity

let identity = try await IdentityStore(secrets: keychain).loadOrCreate(named: "main")
let contacts = ContactStore(
    identity: identity,
    profile: try Profile(name: "Ada", appData: mailboxAddress),
    files: DiskFileStore(directory: dataDirectory, protection: .completeUntilFirstUserAuthentication),
    log: log // optional: notes what the store does under "contacts", never a name or an identity in the clear
)

var registry = Registry()
contacts.register(into: &registry) // the app's data wipe empties the store
```

Keep one store per file, in the app's process. An extension that receives messages hands them to the app rather than
opening the store too, or the two would overwrite each other's changes.

Show the contacts and requests, and keep showing them as they change:

```swift
for await snapshot in try await contacts.updates() {
    model.contacts = snapshot.contacts
    model.requests = snapshot.requests.filter { $0.direction == .incoming }
}
```

## Share an invite

An invite carries your public identity and profile, signed. Give it the life it needs: minutes for a code on your
screen, days for a link sent to one person.

```swift
let links = InviteLinkFormat(scheme: "https", host: "example.com", path: "/invite")
let invite = try Invite(signedBy: identity, profile: profile, expirationDate: .now + 10 * 60)
let url = links.encode(invite)
let code = try QRCode(url).image(moduleSize: 10)
```

The invite rides after the `#`, which browsers never send to a server. Scripts on the page an `https` link opens
can still read it, so a web page at the links' address must load no script from anyone else.

## Open an invite and ask

Reading a link checks the inviter's signature and the expiration date. Send a request with the invite, and deliver the
message the store returns. If you scanned the code from their screen, say so: the contact the request makes is
verified.

```swift
let invite = try links.decode(url, at: .now)
let request = try await contacts.makeRequest(using: invite, inPerson: true)
try await transport.send(request.data, to: request.recipient)
```

To ask someone you know only by their public identity, such as a group member, use
``ContactStore/makeRequest(to:knownProfile:)``.

## Receive and answer

Pass every message that arrives to the store. A request waits for your answer; an acceptance, or a request from
someone you were asking, makes a contact. Deliver every reply the store hands back.

```swift
switch try await contacts.receive(data) {
case .requestReceived(let request):
    if let invite = request.invite, honouredInvites.contains(invite.id) {
        // They used an invite you still honour: accept without asking.
        let (_, reply) = try await contacts.acceptRequest(from: request.id)
        try await transport.send(reply.data, to: reply.recipient)
    } else {
        notify(request)
    }
case .contactAdded(let contact, let reply):
    notify(contact)
    if let reply { try await transport.send(reply.data, to: reply.recipient) }
case .contactAskedAgain(_, let reply):
    try await transport.send(reply.data, to: reply.recipient)
case .ignored:
    break
}
```

An invite works for anyone who holds it, as often as they like, until it expires, and a link can be forwarded or
posted. So accept without asking only requests whose invite your app still honours: keep the IDs of the invites you
made, mark one meant for a single use as used once it's been, and drop any the person takes back.

A message that changed nothing comes back as `.ignored`, with the reason: a copy of one already handled, or sent before
the newest from that person; from someone you blocked; dated too long ago, or too far ahead of the device's clock; or
an acceptance of a request you never sent.

A request that expires goes at the store's next call. Each snapshot's `nextExpirationDate` says when to call it, for
example to refresh the list, so an expired request isn't shown.

Answer a request with ``ContactStore/acceptRequest(from:)``, or ``ContactStore/declineRequest(from:)``, which the
sender isn't told about. To hear from someone no more, block them in the app's block list, the one the store's
`isBlocked` asks: their messages are ignored from then on, and a request waiting with them ends.

## Check each other's keys

Compare your safety number with a contact's, side by side or on a call where you know their voice. If it matches, mark
them verified:

```swift
let number = SafetyNumber(between: identity.publicIdentity, and: contact.publicIdentity)
Text(number.formatted())

try await contacts.update(contact.id) { $0.isVerified = true }
```

Scanning a contact's invite from their screen checks their keys too: compare `invite.publicIdentity` with
`contact.publicIdentity`.
