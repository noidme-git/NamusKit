import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitListings
import NamusKitNostr

extension NostrListingService {
    // MARK: Where each listing went

    /// The relays recorded as having taken a version of the listing at `address`; none when its record can't be read.
    func recordedRelays(of address: Event.Address) -> Set<URL> {
        loadRecord(of: address)?.relays ?? []
    }

    /// The version a deletion under way ends, for the listing at `address`; nil when none is under way.
    func recordedEnding(of address: Event.Address) -> Event? {
        guard let record = loadRecord(of: address), record.deletion != nil else { return nil }
        return record.endedVersion
    }

    /// Records that the relays `took` have a version of the listing at `address`.
    func record(_ took: Set<URL>, for address: Event.Address) {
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
        _ address: Event.Address,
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
        do throws(SignerError) {
            deletion = try await unsigned.signed(by: signer)
        } catch .invalidAnswer {
            log.error("The signer signed another event than the deletion of \(redacted: address.tagValue)")
            throw .unexpected
        } catch {
            log.error("The signer didn't sign the deletion of \(redacted: address.tagValue)")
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
    ///   the deletion when it's sent again hasn't; and the photo host's failure, as ``deletePhotos(_:of:)`` gives it,
    ///   while a photo is left: each sent again when the change is. When the app's relay refuses the deletion for
    ///   good, it's forgotten with its photos, so the next attempt signs one afresh.
    func sendDeletion(
        of address: Event.Address,
        recorded: RelayRecords.Record? = nil
    ) async throws(ListingsError) {
        guard let record = recorded ?? loadRecord(of: address), let deletion = record.deletion else { return }
        let (done, refusal) = await send(deletion, to: record.relays)
        var gone: Set<URL> = []
        var photoFailure: ListingsError?
        if refusal == nil, !record.photos.isEmpty {
            (gone, photoFailure) = await deletePhotos(record.photos, of: address)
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
    /// refused it or wasn't sent it. A relay is done with it once it holds it; so is one other than the app's that
    /// wasn't sent it, or refused it in a way sending it again won't change, which is left out. One the pool deferred
    /// it at for its health isn't done, and is sent it again when the change is.
    private func send(_ deletion: Event, to urls: Set<URL>) async -> (done: Set<URL>, refusal: ListingsError?) {
        let publication = urls.isEmpty ? Publication() : await relays.publish(deletion, to: urls)
        var done: Set<URL> = []
        var refusal: ListingsError?
        for url in urls.sorted(by: { $0.absoluteString < $1.absoluteString }) {
            if url == configuration.relay {
                do throws(ListingsError) {
                    _ = try RelayAnswer(publication, from: url, heldPrefix: configuration.heldReasonPrefix)
                    done.insert(url)
                } catch {
                    refusal = error
                }
                continue
            }
            let host = Self.host(of: url)
            if publication.deferred.contains(url) {
                log.notice("\(public: host) was deferred for its health: it's sent the deletion again later")
                continue
            }
            guard let outcome = publication.outcomes[url] else {
                log.notice("\(public: host) wasn't sent a deletion: it's left out")
                done.insert(url)
                continue
            }
            if outcome.isWorthSendingAgain {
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

    /// Deletes each of `photos`, the deleted listing's at `address`, from the photo host, one after another, each with
    /// an authorization of its own, and gives those that are gone and the failure that leaves the rest for the change's
    /// next attempt. A photo whose blob another of the person's listings on the app's relay shows stays on the host,
    /// and counts as gone; while those listings can't be read for now, every photo stays for the next attempt. A photo
    /// that isn't a blob on one of the photo hosts, or that the host refuses to delete for good, is left to the host's
    /// own clean-up, so it counts as gone; so does every photo when the service has no photo host now, or when the
    /// app's relay won't let the person's listings be read.
    func deletePhotos(
        _ photos: Set<URL>,
        of address: Event.Address
    ) async -> (gone: Set<URL>, failure: ListingsError?) {
        guard let client = self.photos else {
            log.notice("No photo host to delete \(photos.count) photo(s) from: they're left to it")
            return (photos, nil)
        }
        let shown: Set<URL>
        do throws(ListingsError) {
            shown = try await blobsShown(besides: address, on: client)
        } catch {
            guard error.isRetryable else {
                log.warning("The person's listings can't be read, so their photos are left to the photo host: \(error)")
                return (photos, nil)
            }
            log.warning("The person's listings can't be read now, so the photos of \(redacted: address.tagValue) wait")
            return ([], error)
        }
        var gone: Set<URL> = []
        var kept = 0
        var failure: ListingsError?
        for url in photos.sorted(by: { $0.absoluteString < $1.absoluteString }) {
            if let blob = client.canonicalURL(of: url), shown.contains(blob) {
                kept += 1
                gone.insert(url)
                continue
            }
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
        if kept > 0 {
            log.info("\(kept) photo(s) of the listing \(redacted: address.tagValue) stay: another listing shows them")
        }
        return (gone, failure)
    }

    /// The canonical URLs of the blobs on `client`'s hosts that the person's listings on the app's relay show, besides
    /// the listing at `address`.
    ///
    /// - Throws: The relay's refusal of the read.
    private func blobsShown(
        besides address: Event.Address,
        on client: BlossomClient
    ) async throws(ListingsError) -> Set<URL> {
        let filter = Filter(authors: [signer.publicKey], kinds: [codec.format.kind])
        let events = try await relays.events(matching: [filter], on: [configuration.relay])
        var shown: Set<URL> = []
        for event in events where filter.matches(event) && event.address != address {
            for photo in codec.listing(from: event)?.content.photos ?? [] {
                if let blob = photo.url.flatMap(client.canonicalURL(of:)) {
                    shown.insert(blob)
                }
            }
        }
        return shown
    }

    /// The host of a relay's URL, the only part of it the log shows.
    static func host(of url: URL) -> String {
        url.host() ?? "a relay"
    }

    // MARK: The record's file

    /// The record of the listing at `address`; nil when it can't be read now.
    private func loadRecord(of address: Event.Address) -> RelayRecords.Record? {
        do {
            return try records.load(address)
        } catch {
            log.warning("Couldn't read where the listing \(redacted: address.tagValue) went: \(error)")
            return nil
        }
    }

    /// Keeps `record` for the listing at `address`.
    private func saveRecord(_ record: RelayRecords.Record, for address: Event.Address) {
        do {
            try records.save(record, for: address)
        } catch {
            log.error("Couldn't record where the listing \(redacted: address.tagValue) went: \(error)")
        }
    }
}
