import Foundation
import NamusKitAPI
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
    /// version, dated no earlier, records it with every relay that may have the listing and the photos to delete
    /// after it, and sends it to them.
    ///
    /// - Parameters:
    ///   - address: The listing's address.
    ///   - version: Its newest version.
    ///   - photos: The photos to delete from the photo host once the app's relay has taken the deletion: a deleted
    ///     listing's, and none for a sold one. Left out when the service has no photo host.
    /// - Throws: As ``sendDeletion(of:recorded:)`` does, and ``ListingsError/unexpected`` when the signer doesn't sign
    ///   it.
    func end(
        _ address: EventAddress,
        after version: Event,
        deletingPhotos photos: [Listing.Photo]
    ) async throws(ListingsError) {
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
        if self.photos != nil {
            record.photos = Set(photos.compactMap(\.url))
        }
        if loaded != nil {
            saveRecord(record, for: address)
        }
        try await sendDeletion(of: address, recorded: record)
    }

    /// Sends the recorded deletion of the listing at `address` to each relay that may still have the listing, and
    /// forgets each that's done with it; once the app's relay has taken it, deletes the recorded photos from the photo
    /// host, and forgets each that goes; and forgets the record once nothing is left. A relay nothing reaches is left
    /// out, and so is one other than the app's that refuses the deletion for good. A record that can't be read now
    /// isn't written over: `recorded`, when given, is the one to send.
    ///
    /// - Throws: As the app's relay answers; ``ListingsError/serverUnavailable`` while another relay that might take
    ///   the deletion when it's sent again hasn't; and the photo host's failure, as ``deletePhotos(_:)`` gives it,
    ///   while a photo is left: each sent again when the change is. When the app's relay refuses the deletion for
    ///   good, it's forgotten with its photos, so the next attempt signs one afresh.
    func sendDeletion(
        of address: EventAddress,
        recorded: RelayRecords.Record? = nil
    ) async throws(ListingsError) {
        guard let record = recorded ?? loadRecord(of: address), let deletion = record.deletion else { return }
        let (done, refusal) = await send(deletion, to: record.relays)
        var gone: Set<URL> = []
        var photoFailure: ListingsError?
        if refusal == nil, !record.photos.isEmpty {
            (gone, photoFailure) = await deletePhotos(record.photos)
        }
        let reloaded = loadRecord(of: address)
        var current = reloaded ?? record
        current.relays.subtract(done)
        current.photos.subtract(gone)
        if let refusal, !refusal.isRetryable {
            current.deletion = nil
            current.endedVersion = nil
            current.photos = []
        }
        if reloaded != nil {
            saveRecord(current, for: address)
        }
        if let refusal {
            log.warning("The relay didn't take the deletion of \(redacted: address.tagValue): \(refusal)")
            throw refusal
        }
        if !gone.isEmpty {
            log.info("Deleted \(gone.count) photo(s) of the listing \(redacted: address.tagValue)")
        }
        guard current.relays.isEmpty else {
            log.warning("\(current.relays.count) relay(s) haven't taken the deletion of \(redacted: address.tagValue)")
            throw .serverUnavailable
        }
        if let photoFailure, !current.photos.isEmpty {
            log.warning("\(current.photos.count) photo(s) of \(redacted: address.tagValue) are left: \(photoFailure)")
            throw photoFailure
        }
        log.info("Every relay took the deletion of \(redacted: address.tagValue)")
    }

    /// Sends `deletion` to the relays at `urls`, and gives those done with it and the app's relay's refusal, when it
    /// refused it. A relay is done with it once it holds it; so is one nothing reaches, and one other than the app's
    /// that refused it in a way sending it again won't change, which is left out.
    private func send(_ deletion: Event, to urls: Set<URL>) async -> (done: Set<URL>, refusal: ListingsError?) {
        let outcomes = urls.isEmpty ? [:] : await relays.publish(deletion, to: urls)
        var done: Set<URL> = []
        var refusal: ListingsError?
        for url in urls.sorted(by: { $0.absoluteString < $1.absoluteString }) {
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
            } else if outcome.isWorthSendingAgain {
                log.warning("\(public: host) didn't take a deletion: \(public: outcome.description)")
            } else {
                if !outcome.mayHoldEvent {
                    log.warning("\(public: host) won't take a deletion: \(public: outcome.description); it's left out")
                }
                done.insert(url)
            }
        }
        return (done, refusal)
    }

    /// Deletes each of `photos` from the photo host, one after another, each with an authorization of its own, and
    /// gives those that are gone and the failure that leaves the rest for the change's next attempt. A photo that
    /// isn't a blob on one of the photo hosts, or that the host refuses to delete for good, is left to the host's own
    /// clean-up, so it counts as gone; so does every photo when the service has no photo host now.
    func deletePhotos(_ photos: Set<URL>) async -> (gone: Set<URL>, failure: ListingsError?) {
        guard let client = self.photos else {
            log.notice("No photo host to delete \(photos.count) photo(s) from: they're left to it")
            return (photos, nil)
        }
        var gone: Set<URL> = []
        var failure: ListingsError?
        for url in photos.sorted(by: { $0.absoluteString < $1.absoluteString }) {
            do throws(APIError) {
                try await client.delete(url, signedBy: signer)
                gone.insert(url)
            } catch {
                let mapped = Self.error(error)
                if mapped.isRetryable {
                    failure = failure ?? mapped
                } else {
                    log.warning("A photo of a deleted listing is left to the photo host: \(error)")
                    gone.insert(url)
                }
            }
        }
        return (gone, failure)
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
