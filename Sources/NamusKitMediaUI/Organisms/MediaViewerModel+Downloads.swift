import Foundation
import NamusKitCore

extension MediaViewerModel {
    /// The smallest change in a download's progress that shows: a percent, so a fast download doesn't redraw the page
    /// for every few bytes.
    static let progressStep = 0.01

    /// How far, in pages, from the page showing a download the viewer started by itself goes on: the pages beside it,
    /// which a person swiping back and forth sees again. Farther ones stop, and start again if their page shows.
    static let automaticDownloadReach = 1

    // MARK: Asked for

    /// Downloads the file of the item showing, as the person asked, if it allows ``MediaAction/download``: not on the
    /// device, not concealed, and not downloading already.
    ///
    /// The download goes on while other pages show, however far the person swipes, until the viewer stops. Its
    /// progress shows in ``transferState(of:)``, and when it fails, ``failure`` says why.
    public func download() {
        guard let item = permittedItem(for: .download) else { return }
        log.info("Downloading item \(redacted: item.id)")
        startDownload(of: item, isAutomatic: false)
    }

    /// Cancels the download of the item showing, if one is under way: it shows as cancelled, and the viewer doesn't
    /// start it again by itself.
    public func cancelDownload() {
        guard let id = currentItem?.id else {
            log.warning("No page shows: there's no download to cancel")
            return
        }
        guard var record = downloads[id], record.isRunning else {
            log.warning("Item \(redacted: id) has no download under way to cancel")
            return
        }
        record.phase = .cancelled
        downloads[id] = record
        tasks.cancel(id)
        log.info("Cancelled the download of item \(redacted: id)")
    }

    // MARK: By itself

    /// Downloads the item showing if the policy allows it on the network the device is on, unless it has a download
    /// already: under way, done, cancelled by the person, or failed. With `retryingFailures`, a download the viewer
    /// started by itself that failed starts again, as when the network changes.
    func considerAutomaticDownload(retryingFailures: Bool = false) {
        guard isStarted, let item = currentItem else { return }
        if let record = downloads[item.id] {
            guard retryingFailures, record.isAutomatic, record.phase == .failed else { return }
        }
        guard actionPolicy.enabled.contains(.download) else {
            log.debug("Item \(redacted: item.id) doesn't download: downloads are turned off")
            return
        }
        guard let network else {
            log.debug("Item \(redacted: item.id) waits for a network")
            return
        }
        switch downloadPolicy.decision(for: item, over: network) {
        case .download:
            let kind = item.kind
            let cost = network.logName
            log.debug("The policy downloads \(public: kind) item \(redacted: item.id): the network is \(public: cost)")
            log.info("Downloading item \(redacted: item.id) by itself")
            startDownload(of: item, isAutomatic: true)
        case .wait(let reason):
            log.debug("Item \(redacted: item.id) doesn't download by itself: \(public: reason.logName)")
        }
    }

    /// Stops the downloads the viewer started by itself for pages more than ``automaticDownloadReach`` from the one
    /// showing, and forgets them, so each starts again, as the policy allows, if its page shows again. Those the person
    /// asked for go on.
    func stopDistantAutomaticDownloads() {
        guard let current = currentIndex else { return }
        for (id, record) in downloads where record.isAutomatic && record.isRunning {
            guard let index = positions[id] else { continue }
            let distance = abs(index - current)
            guard distance > Self.automaticDownloadReach else { continue }
            tasks.cancel(id)
            downloads[id] = nil
            log.debug("Stopped the automatic download of item \(redacted: id): its page is \(distance) pages away")
        }
    }

    /// Takes the network the app reports: a change looks again at the item showing.
    func networkDidChange(from previous: NetworkCost?) {
        guard network != previous else { return }
        log.debug("The network is \(public: network?.logName ?? "unavailable") now")
        considerAutomaticDownload(retryingFailures: network != nil)
    }

    // MARK: Running

    /// Starts downloading `item`, numbered after the viewer's earlier downloads, so the end of one it replaces is
    /// ignored.
    func startDownload(of item: MediaItem, isAutomatic: Bool) {
        downloadCount += 1
        let run = downloadCount
        downloads[item.id] = DownloadRecord(phase: .waiting, run: run, isAutomatic: isAutomatic)
        let startedAt = stopwatch.elapsed
        let service = service
        tasks.run(item.id, Task { [weak self] in
            let (progress, reporter) = AsyncStream.makeStream(of: Double.self, bufferingPolicy: .bufferingNewest(1))
            async let outcome = Self.download(item, with: service, reportingTo: reporter)
            for await fraction in progress {
                self?.downloadProgressed(item.id, run: run, to: fraction)
            }
            let result = await outcome
            self?.downloadEnded(item.id, run: run, with: result, startedAt: startedAt)
        })
    }

    /// Runs the app's download of `item`, passing its progress on to `reporter` and ending it when the download ends.
    private nonisolated static func download(
        _ item: MediaItem,
        with service: any MediaService,
        reportingTo reporter: AsyncStream<Double>.Continuation
    ) async -> Result<Void, any Error> {
        defer { reporter.finish() }
        do {
            try await service.download(item) { fraction in
                reporter.yield(fraction)
            }
            return .success(())
        } catch {
            return .failure(error)
        }
    }

    /// Shows how far download `run` of `id` has got: kept inside 0 to 1, a number, and in steps of a percent or more.
    /// The log hears when it starts arriving and as it passes each quarter, not of every step.
    func downloadProgressed(_ id: MediaItem.ID, run: Int, to fraction: Double) {
        guard var record = downloads[id], record.run == run, record.isRunning, fraction.isFinite else { return }
        let fraction = min(max(fraction, 0), 1)
        var shown = 0.0
        if case .transferring(let progress) = record.phase {
            shown = progress
            let isStep = abs(fraction - shown) >= Self.progressStep || (fraction == 1 && shown != 1)
            guard isStep else { return }
        } else {
            log.debug("Item \(redacted: id) is arriving")
        }
        record.phase = .transferring(progress: fraction)
        downloads[id] = record
        let quarter = Self.quarter(of: fraction)
        if quarter > Self.quarter(of: shown) {
            log.debug("Item \(redacted: id) is \(quarter * 25)% downloaded")
        }
    }

    /// How many whole quarters of a download `fraction` is: 0 to 4.
    private static func quarter(of fraction: Double) -> Int {
        Int((fraction * 4).rounded(.down))
    }

    /// Ends download `run` of `id`: its file is on the device, it was cancelled, or it failed. The end of a download
    /// another replaced, or of one whose item went, changes nothing.
    func downloadEnded(_ id: MediaItem.ID, run: Int, with result: Result<Void, any Error>, startedAt: Duration) {
        guard var record = downloads[id], record.run == run else { return }
        let elapsed = stopwatch.elapsed - startedAt
        switch result {
        case .success:
            record.phase = .complete
            downloads[id] = record
            if let index = positions[id] {
                items[index].isOnDevice = true
            }
            log.info("Downloaded item \(redacted: id) in \(elapsed)")
        case .failure where record.phase == .cancelled:
            log.debug("The cancelled download of item \(redacted: id) stopped after \(elapsed)")
        case .failure(let error) where error is CancellationError:
            record.phase = .cancelled
            downloads[id] = record
            log.info("The download of item \(redacted: id) was cancelled after \(elapsed)")
        case .failure(let error):
            record.phase = .failed
            downloads[id] = record
            if record.isAutomatic {
                log.warning("Couldn't download item \(redacted: id) by itself after \(elapsed): \(error)")
            } else {
                log.error("Couldn't download item \(redacted: id) after \(elapsed): \(error)")
                failure = MediaViewerFailure(operation: .download, itemID: id, error: error)
            }
        }
    }
}
