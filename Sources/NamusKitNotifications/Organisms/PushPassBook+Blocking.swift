import Foundation
import NamusKitCore

// Blocking: the lines that deny the passes made for the people the app blocks, and lift the denial when it stops.

extension PushPassBook {
    /// The most audiences the relay is asked to block: as many lines as one of its requests takes, so a change to the
    /// blocks goes at once.
    static let blockLimit = 64

    /// Asks the relay to deny every pass made for each of `audiences`, the people the app blocks, and to stop denying
    /// those of every audience blocked before and not among them.
    ///
    /// Give the whole list each time it changes, most recently blocked first: the relay is asked to block the first 64,
    /// and a block further down the list, or no longer in it, is lifted, so an empty list lifts every block. The relay
    /// answers a push it drops for a block as it answers one it sends, so the blocked never learn of it.
    ///
    /// A block covers the passes made for one person. People who wake the device on the public pass can't be told
    /// apart by the relay, so ``PassAudience/everyone`` is left out: block them on the device, in the app's
    /// notification service extension.
    ///
    /// Blocking leaves revoked audiences as they are: they stay denied, blocked or not, and lifting their block gives
    /// them nothing back. A blocked audience may still be given a pass, which the relay denies while the block lasts.
    /// Lines the relay didn't take wait for the next request, and a block goes again before the relay would drop it,
    /// for as long as it lasts.
    ///
    /// - Parameter audiences: The audiences of the people the app blocks, most recently blocked first.
    public func setBlocked(_ audiences: [PassAudience]) async {
        var kept: [PassAudience] = []
        var seen: Set<PassAudience> = [.everyone]
        for audience in audiences where seen.insert(audience).inserted {
            kept.append(audience)
        }
        if audiences.contains(.everyone) {
            log.notice("Left the public pass out of the blocks: its holders are blocked on the device")
        }
        if kept.count > Self.blockLimit {
            log.notice("Left \(kept.count - Self.blockLimit) blocks past the first \(Self.blockLimit) to the device")
            kept.removeLast(kept.count - Self.blockLimit)
        }
        let blocked = Set(kept)
        var state = currentState()
        var added = 0
        for audience in kept {
            switch state.lines[audience]?.kind {
            case nil, .released?:
                state.lines[audience] = Line(kind: .blocked, until: state.lines[audience]?.until, isPending: true)
                added += 1
            case .blocked?, .revoked?:
                break
            }
        }
        var lifted = 0
        for (audience, line) in state.lines where line.kind == .blocked && !blocked.contains(audience) {
            state.lines[audience] = Line(kind: .released, until: line.until, isPending: true)
            lifted += 1
        }
        if added + lifted > 0 {
            save(state)
            log.info("Blocked \(added) audiences and lifted \(lifted) blocks")
        } else {
            log.debug("The blocks are the ones the push relay was asked for")
        }
        await sendLines()
    }
}
