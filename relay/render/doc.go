// Package render renders the files that run an instance (package instance) on its host, from the instance and the
// profiles it names. Render gives each file with the path it goes to under the folder a render is written to: under
// host/, the files the instance's host runs it with, each at its own path on the host, so the folder holds what the
// host's root gains; and under tunnel/, the routes its tunnel takes. The render never writes, copies or starts
// anything itself.
//
// It renders, for an instance that runs a relay, the relay's configuration, strfry.conf, and, when the instance runs
// a write policy, the plugin strfry runs it through: a script that runs relay-policy, as strfry runs a plugin by its
// path alone, with the policy's profile, its state folder, the relay's ban list, when the policy module names one, the
// catalogue in force (instance.Module.Catalogue), and, when the instance runs the moderation worker, the spool the
// worker takes ticket drafts from. The render builds the policy's profile as relay-policy does, with the same rules
// (package rules) and that catalogue, and refuses one relay-policy couldn't build, each fault at its path in the
// profile: a rule relay-policy has none of, a catalogue or price rule, or a quota's cap that binds listings in a
// category, with no catalogue in force, and a content rule that flags, with no moderation worker to take the drafts of
// its tickets. So strfry never runs a plugin that can't start, which would have it refuse every event a client sends.
//
// Each module listens on its port on the host's IPv6 loopback alone (instance.Loopback), where the tunnel's routes
// reach it. strfry.conf binds the relay there, and the search relay listens there and reads its relay there. Each
// other command's configuration must bind the command there too, on [::1]:<port>: the render doesn't write those
// configurations yet, so that's a contract they keep, as they keep the path each unit's -config names. A unit lets its
// command bind its own port alone, but on any address.
//
// So every client reaches the relay from the host's loopback, through its front: the gate, or the tunnel where the
// relay has a route. strfry gives its write policy each event's client address, by which the policy counts a
// network's writes, and reads it from the header the relay module names as the one its front gives it in
// (instance.Module.ClientAddressHeader), which strfry.conf names. An instance that names none has every client at the
// loopback, so its write policy counts every client behind the front as one network: a network's bucket paces them
// all together.
//
// When the instance gives the relay's NIP-11 text, it renders the relay's NIP-11 document,
// /opt/relay/<name>/nip11.json, through package nip11, for the gate to serve in front of strfry: the text, and the
// limitation the relay keeps, from the same values that set strfry.conf. Its caps on a read are the gate budget's, as
// package budget publishes them, or strfry's own where the budget leaves one off; its bounds on an event's age and
// tags and on a message are strfry's, which are the write policy's where it bounds every kind it takes; its bound on
// content is the policy's, where it bounds every kind it takes; and its write buckets are those of the policy's rates
// that pace every event a client sends, from any kind it takes and over IPv4 and IPv6, the stricter of each where two
// do: a key's, and a network's only where the instance names its front's client-address header, as without one a
// network's bucket paces every client together. An instance that leaves the text out keeps the relay's own document:
// the render writes none, and leaves strfry's text empty.
//
// It renders a systemd unit for each module the instance runs, but the write policy, which runs in the relay's:
// <name>-<module>.service, which runs the module's program within the resources the instance gives it, and hardened as
// a service that only listens on its port and talks to the network. The relay's unit runs strfry. The search relay's
// runs search-relay with the flags it takes: the instance file; its control socket, /run/<name>-search/control.sock;
// the relay's ban list; the relay's longest message, as strfry.conf sets it; the relay's scan, strfry's of its
// database, which gives a second's events whole, however many an author dates into it, where a read over the relay's
// socket stops at its cap; and the header the search module's front gives each client's address in, which the instance
// requires of a search module. Each other unit runs one of these packages' commands with -config and its
// configuration, /opt/relay/<name>/<module>.json, in the command's own format, which the render doesn't write yet.
//
// When the relay prunes kinds of event, it renders <name>-prune.service, which has strfry delete, off the network, the
// events of each prune's kinds older than its age, one prune after another; and <name>-prune.timer, which starts it
// each hour. systemd gives each prune 45 minutes: it ends one still running then, leaves the rest of that run undone,
// marks the service failed, and starts it again at its next hour. A relay that prunes nothing gets neither.
//
// Beside the host's files it renders tunnel/routes.json, the routes the instance's tunnel takes, as data a tunnel's
// own configuration is made from: each module the instance routes, by its hostname and path, the blob server on its
// own hostname among them, and its origin on the host's IPv6 loopback; by hostname, and each hostname's longest path
// first, so the first route that matches a request is its module's. It names no account, tunnel or token, which are
// the tunnel's own and its operator's.
//
// Every instance's files sit in one layout on its host, the render's own, with the instance's name in each path but
// the last:
//
//   - /opt/relay/<name>/bin holds the programs, strfry and these packages' commands, which the build step puts there;
//   - /opt/relay/<name> holds the files the render writes for the programs, such as strfry.conf, and the commands'
//     configurations;
//   - /etc/systemd/system, /etc/sysusers.d and /etc/tmpfiles.d hold the units, the users and the folders;
//   - /etc/relay/<name> is the instance's folder as its operator keeps it: the instance file, as <name>.json, its
//     profiles and their lists, and the catalogue in force, which the deploy step puts there, so each sits at
//     /etc/relay/<name>/<its path in the instance>;
//   - /run/<name>-<module> is the runtime folder of a module that serves a socket, as the search relay, the blob server
//     and the moderation worker do;
//   - /etc/relay/secrets, the secrets' folder, holds the files of every secret of every instance on the host, and
//     nothing else (ErrSecretsFolder).
//
// Where each module keeps its state is the instance's to say: its data folder. The render takes one of plain names
// joined by slashes alone (ErrDataFolderNotPlain), as systemd's units and tmpfiles.d's lines read it as written.
//
// The relay keeps no less than its profiles publish, and refuses nothing its write policy takes. So its caps on a read
// are the gate's budget's (the most events a filter is served, subscriptions a connection holds and filters a request
// holds), or strfry's own where the instance runs no gate or the budget leaves one off. And its bounds on an event (how
// old and how far ahead it is dated, its tags, the size of its tag values and its own) are the loosest the write
// policy gives the kinds it takes, where it bounds every one of them; where it leaves a kind unbounded, the larger of
// strfry's own bound and the loosest it gives, so the relay refuses no event the policy would take within a bound it
// gives. strfry bounds how old an ephemeral kind's event is apart from the rest, so each of those two is the bound of
// the kinds of its class the policy takes. A kind is taken when every kinds rule takes it, and every kind when the
// policy has none; a kind's bound is the strictest of those its rules give it. A message may be twice the largest
// event, as strfry's own sizes have it, and never less than strfry's own. The relay logs no event and no request.
//
// A render is the same, byte for byte, each time an instance is rendered from the same profiles, so a dry run that
// compares it with the files a host runs shows only what changed: Diff gives how a render differs from files as they
// are, as a unified diff for a person to read, and nothing when it doesn't. It writes no time and follows no map's
// order, and it writes the instance's sets, lists whose order means nothing, in one order of its own, whatever order
// the instance's file lists them in: its modules by name, each module's prunes by their kinds and then their age, and
// each prune's kinds by number.
//
// It reads the profiles and the catalogue in force through the folder it's given, and works on values: no other I/O,
// no clock and no logging.
//
// # Who runs as whom
//
// The modules that share the relay's files run as one user, the services' user, <name>-services: the relay, with its
// write policy, its prune, the search relay, the blob server and the moderation worker. The packages they share those
// files through are written for one user: only its owner may read the ban list (package banfile) or a ticket's draft
// (package spool), and a control socket (package control) answers its owner's programs alone. A module that shares
// nothing, as the gate and the push relay today, runs as a user of its own, <name>-<module>. A module's user is the
// same whichever others the instance runs, so turning one on changes no other's.
//
// Each folder is its user's alone, and each service may write in no other than those its own command writes in:
//
//   - each module's data folder, which that module alone opens, but for the relay's; the write policy's is written in
//     the relay's service, which runs it;
//   - the relay's database, in the db folder of the relay's data folder: strfry writes it, as the relay and as its
//     prune, and as the moderation worker's store, which its configuration names, to delete events and put them back;
//     and the search relay, the blob server and the moderation worker read the relay's stored events through its scan,
//     which writes there too, as strfry opens its database to write whichever of its commands it runs, and marks each
//     reader in the database's lock file;
//   - the relay's ban list, bans.jsonl, in the bans folder beside the database, which holds nothing else: the
//     moderation worker appends to it, under a lock it makes beside it, and the write policy, the search relay and the
//     blob server read it;
//   - the spool of ticket drafts, in the drafts folder beside them, when the instance runs the moderation worker: the
//     write policy and the blob server put drafts in, and the worker removes each as it takes it;
//   - each runtime folder, where one module makes the sockets it serves: the search relay's and the blob server's take
//     the moderation worker's orders, which the worker needs no write to their folders to give, and the worker's own
//     takes those of the operator's staff;
//   - the secrets' folder, which alone is root's: a service passes through it to a secret of its own user's, but can't
//     list it. The moderation worker and the push relay read their keys there. Each secret is a file of the user's
//     whose service reads it, as package keyfile takes one, and not a link to one kept elsewhere, as the units hide
//     this folder alone.
//
// A sysusers.d file makes the users and a tmpfiles.d file the folders, with the ban list, empty until the moderation
// worker bans anything. The deploy step applies them (systemd-sysusers, then systemd-tmpfiles --create), and puts each
// secret in its folder, before it starts the units, and the host makes the runtime folders again each time it starts.
// The instance's name must name those users: a lower-case letter, then lower-case letters, digits, "_" and "-", 20 at
// most.
//
// What no unit runs, but opens what the services keep, runs as the services' user too, with no unit's walls around it:
//
//   - the bridge that carries a member of staff's session to the moderation worker, so SSH must let a member's key run
//     that alone, as its documentation says (cmd/mod-worker). SSH runs it in the user's login shell, and sysusers.d
//     gives the user none, so an operator whose staff use the bridge gives the user one;
//   - relay-backup, which copies the ban list and the case journal, reads the backup's secrets and exports the relay's
//     database through strfry, and whose restore leaves each file it puts back to the user it runs as;
//   - a monitor that asks a service how it is, on its control socket.
//
// # What keeps them apart
//
// The services' user could open all of that, so each unit, the prune's too, keeps its service to its own part, the
// relay's above all, which reads what strangers send:
//
//   - It may write only the folders it writes in (ReadWritePaths=), and can't see one it doesn't open
//     (InaccessiblePaths=): so the relay's service sees neither the moderation worker's cases, evidence and keys nor
//     any socket, and the gate and the push relay see nothing the relay keeps. A unit whose folder to hide isn't there
//     doesn't start, rather than start without that wall, and tmpfiles.d makes the runtime folders, rather than each
//     unit (RuntimeDirectory=), so they're there before any service starts and stay when one stops. Both settings came
//     with systemd 231.
//   - It has a user namespace of its own (PrivateUsers=, systemd 232), so none of the others, though one runs as the
//     same user, can trace it, read its memory or reach what it sees through /proc. Its unit refuses the calls that
//     would too (SystemCallFilter=): a command's takes them out of the list of those the command may make, and
//     strfry's refuses only them, as the rest of what strfry calls is strfry's own to say.
//   - It has process IDs of its own (PrivatePIDs=, systemd 257), so it can't signal another service, unless it writes
//     the relay's database or the spool. Those tell the processes that use them apart by process ID, the one by the
//     byte of its lock file each process locks and the other by its temporary files' names, so each of those services
//     counts processes as the host does: beside a relay, every one that runs as the services' user. That leaves the
//     gate and the push relay with their own. An older systemd logs that it doesn't know the setting, and starts the
//     service without it (systemd.unit(5)).
//
// systemd 249 has every other setting of the units.
//
// What the walls leave is what a user's services may do to each other all the same:
//
//   - One can change or remove what another put in a folder both write in. The search relay and the blob server write
//     the relay's database, for their scans, so either of them, once someone has taken it over, could change or delete
//     the events the relay holds, the blob server even where its configuration names no relay.
//   - Whoever may write the database's folder can do more than that. LMDB, which strfry keeps the events in, opens
//     lock.mdb by its name and follows a link there, so a link put in its place has the strfry another service then
//     runs write over the start of the file the link names, if that service may write it. So the relay, the search
//     relay or the blob server, once someone has taken it over, could damage the ban list, and the moderation worker's
//     case journal, which then keeps the worker from starting. relay-backup's copies of both are the way back.
//   - One that reads the ban list can hold the lock the list's writer waits for, as a lock takes no write.
//   - One can signal another, as each has the host's process IDs. A service that a signal ends, systemd starts again,
//     the prune at its timer's next hour; but one that a signal freezes (SIGSTOP) stays frozen, while systemd shows it
//     as running, until someone restarts it, but for the prune, whose time limit ends it. So a monitor should ask each
//     service how it is, rather than systemd: relay-monitor asks those the instance routes, and the moderation worker,
//     which takes no route, answers only its staff's sessions (cmd/modctl).
//
// # What the configurations name
//
// The configurations the render doesn't write yet name what their units let the commands open, and nothing else. Two of
// them name strfry, which is /opt/relay/<name>/bin/strfry with --config=/opt/relay/<name>/strfry.conf, and the relay's
// scan, which is the same with scan after them, as the search relay's -scan is:
//
//   - blob.json gives each app a store in the module's data folder; as bans, the relay's ban list; as drafts, the
//     spool; as control, a socket of its own, /run/<name>-blob/<app>.sock; and as its relay's scan, when it names the
//     instance's relay, the relay's scan, never socketOnly, which is for a relay that has none (package relaylink).
//     With no relay in the instance there's no ban list to name, and with no moderation worker no spool: bans is then
//     a file its operator makes, empty, in the module's data folder, and drafts a folder in it, where each draft stays;
//   - moderation.json gives as instance the instance file, which names the module's data folder and the files of the
//     keys its profile names by their secrets; as bans, the relay's ban list; as drafts, the spool; as store, strfry;
//     as its relay's scan, the relay's scan; as search, in an instance that runs the search relay, its control socket,
//     /run/<name>-search/control.sock; and as control's socket, /run/<name>-moderation/staff.sock;
//   - gate.json and push.json name nothing another module keeps: only what's in their own module's data folder, and the
//     push relay's keys, in the secrets' folder.
//
// Level: molecule.
package render
