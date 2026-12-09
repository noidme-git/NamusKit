import Foundation
import NamusKitCore
import Testing
@testable import NamusKitMediaUI

/// The kit's types, by whether they log: the models write under their categories, and every other type is a value,
/// a pure rule or an adapter whose callers log, or the app's to implement.
enum LogCoverage {
    /// The types that log, and the category each writes under.
    static let categories: [String: String] = [
        "MediaViewerModel": "media-ui.viewer",
        "MediaPickerModel": "media-ui.picker"
    ]

    /// The public types that don't log, and why.
    static let silent: [String: String] = [
        "MediaItem": "a value the app makes",
        "MediaAction": "a value: the viewer logs each action it carries out or refuses",
        "MediaService": "the app's seam: the viewer logs each call and its outcome",
        "NetworkCost": "a value the app reports: the viewer logs each change",
        "SelectionRefusal": "a value: the picker logs each refusal",
        "MediaViewerFailure": "a value: the viewer logs the failure as it keeps one",
        "ShareableFile": "a value: the viewer logs sharing starting and ending",
        "GallerySection": "a value GalleryGrouping makes",
        "GalleryGrouping": "pure value code: grouping dates does no I/O and changes no state",
        "DownloadPolicy": "a pure rule: the viewer logs each decision and its reason",
        "SelectionLimits": "a pure rule: the picker logs each refusal and limits change"
    ]

    /// The internal types that don't log, and why.
    static let silentInternal: [String: String] = [
        "MediaActionPolicy": "a pure rule: the viewer logs each refusal with its reason",
        "DownloadRecord": "a value the viewer keeps: the viewer logs each change to it",
        "GalleryHeading": "a value GalleryGrouping makes",
        "OwnedTasks": "a box of task handles: the viewer logs what each task does",
        "Words": "the kit's strings",
        "the adapters to ContentKind, ImageReference, TransferState and ImagePlaceholder.Reason": "pure value code"
    ]
}

/// Every operation of the viewer and the picker that changes what shows, decides, does I/O, is told something or
/// fails writes to the log it's given: under "media-ui.viewer" or "media-ui.picker", at the level docs/KITS.md sets,
/// and never with an identifier in the clear or a file's address.
///
/// The tests write "zebra" into every item's identifier and the shared file's address, and check that no entry shows
/// it, or a run of hex digits as long as part of an identifier in the clear. They drive the models, organisms, so they
/// sit with the organisms.
@MainActor
@Suite("What the kit logs", .timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let viewer = "media-ui.viewer"
    let picker = "media-ui.picker"

    /// The log every logged part is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    /// The token an identifier is written as.
    func token(_ item: MediaItem) -> String {
        redactor.redact(item.id)
    }

    /// Expects an entry at `level` under `category` whose message holds `fragment`.
    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(
            found,
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// Expects the test to have logged, every entry to be under one of the kit's categories, and no message to show an
    /// identifier or an address, or a run of hex digits as long as part of an identifier in the clear.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        let categories = Set(LogCoverage.categories.values)
        for entry in entries {
            #expect(categories.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            let isPersonal = entry.message.lowercased().contains("zebra") || entry.message.contains("/tmp")
            #expect(isPersonal == false, "\(entry.message)", sourceLocation: sourceLocation)
            let showsIdentifier = entry.message.matches(of: /[0-9a-fA-F]{8,}/).contains { run in
                run.output.contains(where: \.isLetter)
            }
            #expect(showsIdentifier == false, "\(entry.message)", sourceLocation: sourceLocation)
        }
    }

    // MARK: The viewer

    @Test("Opening, paging and closing write at notice and debug, and odd input at warning")
    func viewerPaging() {
        let first = makeItem("a")
        let second = makeItem("b")
        let app = ViewerHarness(items: [first, second, first], showing: "zebra-gone", log: log)
        let model = app.model
        model.start()
        model.start()
        model.showPrevious()
        model.showNext()
        model.showNext()
        model.currentID = "zebra-gone"
        model.update([second, makeItem("c"), second])
        model.update([first])
        model.update([])
        model.stop()
        model.stop()

        expectEntry(.warning, viewer, "isn't among the 2 items: showing the first")
        expectEntry(.warning, viewer, "Left out items that repeat another's identifier: 1")
        expectEntry(.notice, viewer, "The viewer shows page 1 of 2")
        expectEntry(.debug, viewer, "The viewer shows already")
        expectEntry(.debug, viewer, "No page comes before page 1 of 2")
        expectEntry(.debug, viewer, "Showing item \(token(second)), page 2 of 2")
        expectEntry(.debug, viewer, "No page follows page 2 of 2")
        expectEntry(.warning, viewer, "No page shows the item asked for: staying on page 2 of 2")
        expectEntry(.debug, viewer, "The items changed: 2 pages")
        expectEntry(.debug, viewer, "Showing item \(token(first)) in place of the one that went, page 1 of 1")
        expectEntry(.notice, viewer, "No page is left to show")
        expectEntry(.notice, viewer, "The viewer closed; downloads stopped: 0")
        expectEntry(.debug, viewer, "The viewer is closed already")
        expectNothingPersonal()
    }

    @Test("Downloads write what the policy decided at debug, each start and end at info, and failures by who asked")
    func viewerDownloads() async {
        let photo = makeItem("photo")
        let video = makeItem("video", kind: .video)
        let app = ViewerHarness(items: [photo, video], downloadPolicy: .standard, network: .metered, log: log)
        let model = app.model
        model.start()
        #expect(await app.waitForDownload(of: photo.id))
        app.service.reportProgress(0.5, for: photo.id)
        #expect(await app.waitForState(.transferring(progress: 0.5), of: photo.id))
        app.clock.advance(by: .seconds(2))
        app.service.finishDownload(photo.id)
        #expect(await app.waitForState(.complete, of: photo.id))

        model.showNext()
        model.network = nil
        model.network = .unmetered
        #expect(await app.waitForDownload(of: video.id))
        app.service.failDownload(video.id, with: TestError.offline)
        #expect(await app.waitForState(.failed, of: video.id))

        model.download()
        #expect(await app.waitForDownload(of: video.id))
        app.service.failDownload(video.id, with: TestError.offline)
        #expect(await app.waitForState(.failed, of: video.id))

        let photoToken = token(photo)
        let videoToken = token(video)
        expectEntry(.debug, viewer, "The policy downloads photo item \(photoToken): the network is metered")
        expectEntry(.info, viewer, "Downloading item \(photoToken) by itself")
        expectEntry(.debug, viewer, "Item \(photoToken) is arriving")
        expectEntry(.debug, viewer, "Item \(photoToken) is 50% downloaded")
        expectEntry(.info, viewer, "Downloaded item \(photoToken) in 2.0 seconds")
        expectEntry(.debug, viewer, "Item \(videoToken) doesn't download by itself: a metered network")
        expectEntry(.debug, viewer, "The network is unavailable now")
        expectEntry(.debug, viewer, "The network is unmetered now")
        let failedByItself = "Couldn't download item \(videoToken) by itself after 0.0 seconds: TestError.offline"
        expectEntry(.warning, viewer, failedByItself)
        expectEntry(.info, viewer, "Downloading item \(videoToken)")
        expectEntry(.error, viewer, "Couldn't download item \(videoToken) after 0.0 seconds: TestError.offline")
        expectNothingPersonal()
    }

    @Test("Cancelling and stopping downloads write at info, what follows at debug, and odd requests at warning")
    func viewerCancelling() async {
        let photo = makeItem("photo", isOnDevice: true)
        let video = makeItem("video", kind: .video)
        let app = ViewerHarness(items: [photo, video], showing: video.id, log: log)
        let model = app.model
        model.download()
        #expect(await app.waitForDownload(of: video.id))
        model.cancelDownload()
        model.cancelDownload()
        await settle()
        model.download()
        #expect(await app.waitForDownload(of: video.id))
        app.service.failDownload(video.id, with: CancellationError())
        #expect(await app.waitForState(.cancelled, of: video.id))
        model.download()
        #expect(await app.waitForDownload(of: video.id))
        model.update([photo])
        model.download()

        let videoToken = token(video)
        expectEntry(.info, viewer, "Cancelled the download of item \(videoToken)")
        expectEntry(.warning, viewer, "Item \(videoToken) has no download under way to cancel")
        expectEntry(.debug, viewer, "The cancelled download of item \(videoToken) stopped after")
        expectEntry(.info, viewer, "The download of item \(videoToken) was cancelled after")
        expectEntry(.debug, viewer, "Stopped the download of item \(videoToken): it's no longer among the pages")
        expectEntry(.warning, viewer, "Item \(token(photo)) doesn't allow download: on the device already")
        expectNothingPersonal()
    }

    @Test("Waiting for a network, and downloads turned off, write at debug")
    func viewerNoDownloads() {
        let photo = makeItem("photo")
        let offline = ViewerHarness(items: [photo], downloadPolicy: .standard, network: nil, log: log)
        offline.model.start()
        let off = ViewerHarness(items: [photo], downloadPolicy: .standard, actions: [.save], log: log)
        off.model.start()
        off.model.download()
        let empty = ViewerHarness(items: [], log: log)
        empty.model.cancelDownload()

        expectEntry(.debug, viewer, "Item \(token(photo)) waits for a network")
        expectEntry(.debug, viewer, "Item \(token(photo)) doesn't download: downloads are turned off")
        expectEntry(.warning, viewer, "Item \(token(photo)) doesn't allow download: turned off")
        expectEntry(.warning, viewer, "No page shows: there's no download to cancel")
        expectNothingPersonal()
    }

    @Test("Saving, sharing and removing write each step at info, failures at error, and refusals at warning")
    func viewerActions() async {
        let first = makeItem("a", isOnDevice: true)
        let second = makeItem("b", isOnDevice: true)
        let keptInApp = makeItem("kept", isOnDevice: true, allowsExport: false)
        let app = ViewerHarness(items: [first, second, keptInApp], log: log)
        let model = app.model
        await model.save()
        app.service.setError(TestError.notAllowed, for: .save)
        await model.save()
        app.service.setError(CancellationError(), for: .save)
        await model.save()
        model.dismissFailure()
        await model.share()
        model.endSharing()
        model.endSharing()
        app.service.setError(TestError.offline, for: .share)
        await model.share()
        app.service.setError(nil, for: .share)
        app.service.hold(.share)
        let sharing = Task { await model.share() }
        #expect(await eventually { app.service.isWaiting(.share) })
        model.stop()
        app.service.release(.share)
        await sharing.value
        await model.remove()
        model.showNext()
        await model.save()
        app.service.setError(TestError.offline, for: .remove)
        await model.remove()

        let none = ViewerHarness(items: [], log: log)
        await none.model.save()

        let firstToken = token(first)
        expectEntry(.info, viewer, "Saving a copy of item \(firstToken)")
        expectEntry(.info, viewer, "Saved a copy of item \(firstToken)")
        expectEntry(.error, viewer, "Couldn't save item \(firstToken): TestError.notAllowed")
        expectEntry(.info, viewer, "Stopped the save of item \(firstToken): its task was cancelled")
        expectEntry(.debug, viewer, "The failure was dismissed")
        expectEntry(.info, viewer, "Sharing item \(firstToken)")
        expectEntry(.debug, viewer, "The file of item \(firstToken) is ready to share")
        expectEntry(.debug, viewer, "Sharing item \(firstToken) ended")
        expectEntry(.debug, viewer, "Nothing is being shared")
        expectEntry(.error, viewer, "Couldn't share item \(firstToken): TestError.offline")
        expectEntry(.debug, viewer, "The viewer closed before the file of item \(firstToken) was ready to share")
        expectEntry(.info, viewer, "Removing item \(firstToken) from this device")
        expectEntry(.info, viewer, "Removed item \(firstToken) from this device; pages left: 2")
        expectEntry(.warning, viewer, "Item \(token(keptInApp)) doesn't allow save: export restricted")
        expectEntry(.error, viewer, "Couldn't remove item \(token(keptInApp)): TestError.offline")
        expectEntry(.warning, viewer, "No page shows to save")
        expectNothingPersonal()
    }

    // MARK: Accounting

    @Test("Every public type either logs under a category of the kit's, or is listed with why it doesn't")
    func everyTypeAccounted() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitMediaUI")
        let accounted = Set(LogCoverage.categories.keys).union(LogCoverage.silent.keys)
        #expect(declared == accounted)
        for category in LogCoverage.categories.values {
            #expect(category.hasPrefix("media-ui."))
            #expect(category == category.lowercased())
        }
    }
}
