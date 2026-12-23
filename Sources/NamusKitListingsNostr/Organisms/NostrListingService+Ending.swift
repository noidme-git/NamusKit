import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitNostr

extension NostrListingService {
    // MARK: Where each listing went

    /// The relays recorded as having taken a version of the listing at `address`; none when its record can't be read.
    func recordedRelays(of address: EventAddress) -> Set<URL> {
        loadRecord(of: address)?.relays ?? []
    }

    /// The version a deletion under way ends, for the listing at `address`; nil when none is under way.
    func recordedEnding(of address: EventAddress) -> Event? {
        guard let record = loadRecord(of: address), record.deletion != nil else { return nil }
        return record.endedVersion
    }

    /// Records that the relays `took` have a version of the listing at `address`.
    func record(_ took: Set<URL>, for address: EventAddress) {
        guard var record = loadRecord(of: address) else { return }
        record.relays.formUnion(took)
        saveRecord(record, for: address)
    }

    // MARK: Endings

    /// Ends the listing at `address`, whose newest version is `version`: signs a deletion of the address and that
    /// version, dated no earlier, records it with every relay that may have the listing, and sends it to them.
    ///
    /// - Throws: As ``sendDeletion(of:)`` does, and ``ListingsError/unexpected`` when the signer doesn't sign it.
    func end(_ address: EventAddress, after version: Event) async throws(ListingsError) {
        let date = max(Self.second(of: now()), version.createdAt)
        let unsigned: UnsignedEvent
        do {
            unsigned = try UnsignedEvent.deletion(
                of: [version.id], addresses: [address], by: signer.publicKey, createdAt: date
            )
        } catch {
            throw .unexpected
        }
        let deletion: Event
        do {
            deletion = try await signer.sign(unsigned)
        } catch {
            log.error("The signer didn't sign the deletion of \(redacted: address.tagValue)")
            throw .unexpected
        }
        guard deletion.id == unsigned.id else {
            log.error("The signer signed another event than the deletion of \(redacted: address.tagValue)")
            throw .unexpected
        }
        let loaded = loadRecord(of: address)
        var record = loaded ?? RelayRecords.Record()
        record.relays.formUnion(configuration.mirrorRelays.union([configuration.relay]))
        record.deletion = deletion
        record.endedVersion = version
        if loaded != nil {
            saveRecord(record, for: address)
        }
        try await sendDeletion(of: address, recorded: record)
    }

    /// Sends the recorded deletion of the listing at `address` to each relay that may still have the listing, and
    /// forgets each that takes it, and the record once none is left. A relay nothing reaches is left out. A record
    /// that can't be read now isn't written over: `recorded`, when given, is the one to send.
    ///
    /// - Throws: As the app's relay answers; and ``ListingsError/serverUnavailable`` while another relay hasn't taken
    ///   the deletion, which the change sends again. When the app's relay refuses it for good, the deletion is
    ///   forgotten, so the next attempt signs one afresh.
    func sendDeletion(
        of address: EventAddress,
        recorded: RelayRecords.Record? = nil
    ) async throws(ListingsError) {
        guard let record = recorded ?? loadRecord(of: address), let deletion = record.deletion else { return }
        let outcomes = await relays.publish(deletion, to: record.relays)
        var done: Set<URL> = []
        var refusal: ListingsError?
        for url in record.relays.sorted(by: { $0.absoluteString < $1.absoluteString }) {
            let host = Self.host(of: url)
            guard let outcome = outcomes[url] else {
                log.notice("Nothing reaches \(public: host) to take a deletion: it's left out")
                done.insert(url)
                continue
            }
            if url == configuration.relay {
                do throws(ListingsError) {
                    _ = try RelayAnswer(outcome, heldPrefix: configuration.heldReasonPrefix)
                    done.insert(url)
                } catch {
                    refusal = error
                }
            } else if outcome.isAccepted {
                done.insert(url)
            } else {
                log.warning("\(public: host) didn't take a deletion: \(public: outcome.description)")
            }
        }
        let reloaded = loadRecord(of: address)
        var current = reloaded ?? record
        current.relays.subtract(done)
        if let refusal, !refusal.isRetryable {
            current.deletion = nil
            current.endedVersion = nil
        }
        if reloaded != nil {
            saveRecord(current, for: address)
        }
        if let refusal {
            log.warning("The relay didn't take the deletion of \(redacted: address.tagValue): \(refusal)")
            throw refusal
        }
        guard current.relays.isEmpty else {
            log.warning("\(current.relays.count) relay(s) haven't taken the deletion of \(redacted: address.tagValue)")
            throw .serverUnavailable
        }
        log.info("Every relay took the deletion of \(redacted: address.tagValue)")
    }

    /// The host of a relay's URL, the only part of it the log shows.
    static func host(of url: URL) -> String {
        url.host() ?? "a relay"
    }

    // MARK: The record's file

    /// The record of the listing at `address`; nil when it can't be read now.
    private func loadRecord(of address: EventAddress) -> RelayRecords.Record? {
        do {
            return try records.load(address)
        } catch {
            log.warning("Couldn't read where the listing \(redacted: address.tagValue) went: \(error)")
            return nil
        }
    }

    /// Keeps `record` for the listing at `address`.
    private func saveRecord(_ record: RelayRecords.Record, for address: EventAddress) {
        do {
            try records.save(record, for: address)
        } catch {
            log.error("Couldn't record where the listing \(redacted: address.tagValue) went: \(error)")
        }
    }
}
