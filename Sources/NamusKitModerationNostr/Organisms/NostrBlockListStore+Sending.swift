import Foundation
import NamusKitCore
import NamusKitModeration
import NamusKitNostr

extension NostrBlockListStore {
    /// What became of a list the store went to send.
    enum Sending {
        /// Sent, held by the relays already, or refused for good: the store is done with it.
        case done
        /// It waits: for the person's word on unreadable items, for a relay that sent its copy, or for the relays to
        /// take it.
        case waiting
        /// A newer version of the list came while it was made: it's made again, once that one is opened.
        case outdated
    }

    /// Sends the newest list saved and not sent yet, and any saved while it's sent, once every relay has sent its copy
    /// and the newest version seen is opened; while a list is being sent, waits for it, as that sending takes the list
    /// saved meanwhile.
    func publishPending() async {
        guard !isPublishing else {
            await withCheckedContinuation { waitingForPublish.append($0) }
            return
        }
        isPublishing = true
        defer {
            isPublishing = false
            let waiting = waitingForPublish
            waitingForPublish = []
            for waiter in waiting {
                waiter.resume()
            }
        }
        while isCaughtUp, pending != nil {
            await openNewestSeen()
            guard unopenedVersion == nil else {
                log.warning("Held the list back: the newest version on the relays isn't opened yet")
                return
            }
            // Read once the newest version is opened, so a list saved meanwhile goes in place of the one before it.
            guard let snapshot = pending else { return }
            switch await publish(snapshot) {
            case .done:
                if pending == snapshot {
                    pending = nil
                }
            case .waiting:
                return
            case .outdated:
                continue
            }
        }
    }

    /// Sends the items of `snapshot` the relays hold, written into the newest list, to the relays that sent their copy.
    ///
    /// `snapshot` is merged with the change last handed to the block list first, as the block list merges it, so a
    /// snapshot taken before the block list merged that change keeps what the change did.
    private func publish(_ snapshot: BlockList.Snapshot) async -> Sending {
        let current = currentVersion
        let isDiscarding = current.map { !$0.isReadable } ?? false
        if let current, isDiscarding, discardable != current.event.id {
            log.warning("Held the list back: the relays' copy holds items the kit can't open")
            return .waiting
        }
        let relays = answeredRelays
        guard !relays.isEmpty else {
            log.warning("Held the list back: no relay sent its copy of the list")
            return .waiting
        }
        let built = handedOut.map { snapshot.merging($0, keepingRemovalsSince: .distantPast) } ?? snapshot
        guard case let (list, published)? = muteList.written(
            built, into: current?.listOrTags, isReadable: !isDiscarding
        ) else {
            log.debug("The relays hold the list already")
            return .done
        }
        let date = max(Self.second(of: now()), current.map { $0.event.createdAt.addingTimeInterval(1) } ?? .distantPast)
        let wiped = wipes
        let event: Event
        do throws(SignerError) {
            let unsigned = try await list.unsigned(
                sealedBy: signer, createdAt: date, discardingUnreadable: isDiscarding
            )
            event = try await unsigned.signed(by: signer)
        } catch .malformed(.invalidPlaintextLength) {
            log.error("The list is too long to seal: it stays on the device")
            return .done
        } catch {
            log.warning("Couldn't seal or sign the list: \(error); it goes with the next save")
            return .waiting
        }
        guard wipes == wiped else { return .done }
        guard seen.version(for: signer.publicKey)?.event.id == current?.event.id else {
            log.notice("A newer version of the list came while this one was made: it's made again on that one")
            return .outdated
        }
        return await send(event, holding: published, of: built, to: relays)
    }

    /// Sends `event`, the list `published` of `snapshot`'s items, to `relays`, and takes their verdict: a list they
    /// hold becomes the relays' copy last seen.
    private func send(
        _ event: Event,
        holding published: ListEvent,
        of snapshot: BlockList.Snapshot,
        to relays: Set<URL>
    ) async -> Sending {
        let wiped = wipes
        inFlight = event.id
        let result = await pool.publish(event, plan: PublishPlan(relays: relays))
        inFlight = nil
        guard wipes == wiped else { return .done }
        switch result.verdict {
        case .accepted, .held:
            if isNewest(ListVersion(event: event, list: published)) {
                let named = muteList.named(published.publicItems + published.privateItems)
                let date = event.createdAt
                await keepBase(BlockList.Snapshot(
                    items: Dictionary(named.map { ($0, snapshot.items[$0] ?? date) }) { first, _ in first },
                    updatedDate: date
                ))
            }
            discardable = nil
            let count = published.publicItems.count + published.privateItems.count
            log.info("Sent the list of \(count) items: \(public: result.verdict)")
            return .done
        case .retry, .remake(.tooOld):
            log.warning("The relays didn't take the list now: \(public: result.verdict); it goes with the next save")
            return .waiting
        case .remake(.moreWork), .refused, .refusedLocally:
            log.error("The relays refused the list: \(public: result.verdict)")
            return .done
        }
    }

    /// `date` to the whole second before it, as an event's date is.
    private static func second(of date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }
}
