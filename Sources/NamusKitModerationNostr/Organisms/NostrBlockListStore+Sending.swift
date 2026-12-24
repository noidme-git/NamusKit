import Foundation
import NamusKitCore
import NamusKitModeration
import NamusKitNostr

extension NostrBlockListStore {
    /// Sends the list saved and not sent yet, and any saved while it's sent, once the relays have sent their copy;
    /// while a list is being sent, waits for it, as that sending takes the list saved meanwhile.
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
        while isCaughtUp, let snapshot = pending {
            guard await publish(snapshot) else { return }
            if pending == snapshot {
                pending = nil
            }
        }
    }

    /// Sends the items of `snapshot` the relays hold, written into the newest list, and gives whether the store is
    /// done with it: sent, held by the relays already, or refused for good; false when it waits, for the person's word
    /// on unreadable items or for the relays to take it.
    private func publish(_ snapshot: BlockList.Snapshot) async -> Bool {
        let current = currentVersion
        let isDiscarding = current.map { !$0.isReadable } ?? false
        if let current, isDiscarding, discardable != current.event.id {
            log.warning("Held the list back: the relays' copy holds items the kit can't open")
            return false
        }
        guard case let (list, published)? = muteList.written(
            snapshot, into: current?.listOrTags, isReadable: !isDiscarding
        ) else {
            log.debug("The relays hold the list already")
            return true
        }
        let date = max(Self.second(of: now()), current.map { $0.event.createdAt.addingTimeInterval(1) } ?? .distantPast)
        let wiped = wipes
        let event: Event
        do throws(SignerError) {
            let unsigned = try await list.event(sealedBy: signer, createdAt: date, discardingUnreadable: isDiscarding)
            event = try await unsigned.signed(by: signer)
        } catch .malformed(.invalidPlaintextLength) {
            log.error("The list is too long to seal: it stays on the device")
            return true
        } catch {
            log.warning("Couldn't seal or sign the list: \(error); it goes with the next save")
            return false
        }
        inFlight = event.id
        let result = await pool.publish(event, plan: PublishPlan())
        inFlight = nil
        guard wipes == wiped else { return true }
        switch result.verdict {
        case .accepted, .held:
            if isNewest(ListVersion(event: event, list: published)) {
                let named = muteList.named(published.publicItems + published.privateItems)
                await keepBase(BlockList.Snapshot(
                    items: Dictionary(named.map { ($0, snapshot.items[$0] ?? date) }) { first, _ in first },
                    updatedDate: date
                ))
            }
            discardable = nil
            let count = published.publicItems.count + published.privateItems.count
            log.info("Sent the list of \(count) items: \(public: result.verdict)")
            return true
        case .retry, .remake(.tooOld):
            log.warning("The relays didn't take the list now: \(public: result.verdict); it goes with the next save")
            return false
        case .remake(.moreWork), .refused, .refusedLocally:
            log.error("The relays refused the list: \(public: result.verdict)")
            return true
        }
    }

    /// `date` to the whole second before it, as an event's date is.
    private static func second(of date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }
}
