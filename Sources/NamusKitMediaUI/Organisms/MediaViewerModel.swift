import Foundation
import NamusKitCore
import NamusKitUI
import Observation

/// The brain of a full-screen media viewer: the pages a person swipes through, the downloads of their files, and
/// saving, sharing and removing what shows.
///
/// The model holds the app's items in the order they page, the one showing, and the state of each download it runs,
/// as NamusKitUI's `TransferState`. It downloads the item that shows by itself when its ``DownloadPolicy`` allows on
/// the ``network`` the device is on, and carries out what the person asks through the app's ``MediaService``. It draws
/// nothing: playing a video, zooming, screenshot protection and editing stay in the app.
///
/// ```swift
/// @State private var viewer = MediaViewerModel(items: gallery, showing: tapped.id, service: media, log: log)
///
/// TabView(selection: $viewer.currentID) {
///     ForEach(viewer.items) { item in
///         MediaPage(item, transfer: viewer.transferState(of: item.id))  // the app's own page view
///             .tag(Optional(item.id))
///     }
/// }
/// .tabViewStyle(.page(indexDisplayMode: .never))
/// .onAppear { viewer.start() }
/// .onDisappear { viewer.stop() }
/// .onChange(of: viewer.items.isEmpty) { _, isEmpty in if isEmpty { dismiss() } }
/// ```
///
/// Offer the bars' buttons by ``allows(_:)``: an item that doesn't allow export can't be saved or shared, a concealed
/// one offers nothing but removing it, and saving and sharing wait for the file to be on the device. Ask before
/// ``remove()``: it can't be undone. When the item shown goes, the next one shows, or the one before when it was the
/// last; when none is left, ``items`` is empty, and the screen closes.
///
/// When the app's media changes while the viewer shows, such as a new photo arriving or one deleted elsewhere, pass
/// the items again with ``update(_:)``: the same item keeps showing.
///
/// Give it the app's NamusKitCore `Log` to see what happens: it writes the pages shown, each download and action, and
/// what it decided, under "media-ui.viewer", with items only as redacted identifiers.
@MainActor
@Observable
public final class MediaViewerModel {
    /// The pages, in the order they're swiped through, each item once.
    public internal(set) var items: [MediaItem]

    /// The latest thing the person asked for that didn't happen, until ``dismissFailure()``.
    public internal(set) var failure: MediaViewerFailure?

    /// The file ``share()`` made ready for the share sheet, until ``endSharing()``.
    public internal(set) var sharingFile: ShareableFile?

    /// What the network the device is on costs, as the app's network monitor tells it, or nil while there's none:
    /// what decides which downloads start by themselves. Set it each time the network changes; an item that waited for
    /// a cheaper network starts then, and one whose automatic download failed tries again.
    public var network: NetworkCost? {
        didSet { networkDidChange(from: oldValue) }
    }

    /// The identifier of the item showing, or nil when there are no pages.
    ///
    /// Bind a pager's selection to it. Setting an identifier that isn't among the ``items`` changes nothing.
    public var currentID: MediaItem.ID? {
        get { shownID }
        set { show(newValue) }
    }

    // MARK: State behind the pages

    /// The item showing.
    var shownID: MediaItem.ID?
    /// Where each item is among the pages.
    var positions: [MediaItem.ID: Int] = [:]
    /// The downloads the viewer started, by item.
    var downloads: [MediaItem.ID: DownloadRecord] = [:]
    /// The actions under way on each item, other than downloading.
    var running: [MediaItem.ID: Set<MediaAction>] = [:]

    // MARK: Settings

    @ObservationIgnored let service: any MediaService
    @ObservationIgnored let downloadPolicy: DownloadPolicy
    @ObservationIgnored let actionPolicy: MediaActionPolicy
    @ObservationIgnored let stopwatch: Stopwatch
    @ObservationIgnored let log: Log
    @ObservationIgnored let tasks = OwnedTasks<MediaItem.ID>()
    /// Whether the viewer shows, between ``start()`` and ``stop()``: only then do downloads start by themselves.
    @ObservationIgnored var isStarted = false
    /// Whether ``stop()`` closed the viewer: a file made ready after then isn't handed to the share sheet.
    @ObservationIgnored var isStopped = false
    /// How many downloads the viewer has started, which numbers each one.
    @ObservationIgnored var downloadCount = 0

    /// Creates a viewer. It downloads nothing by itself until ``start()``.
    ///
    /// - Parameters:
    ///   - items: The pages, in order. An item whose identifier repeats an earlier one's is left out.
    ///   - id: The item to show first; the first page when it's nil or not among `items`.
    ///   - service: What carries out the downloads and the actions.
    ///   - downloadPolicy: Which items download by themselves as they show; ``DownloadPolicy/standard`` by default.
    ///   - actions: The actions the viewer offers, as far as each item allows; all of them by default.
    ///   - network: What the network the device is on costs, or nil for none; metered by default, until the app
    ///     tells otherwise.
    ///   - clock: The clock downloads are timed by, for the log.
    ///   - log: Where the viewer writes what it does, under "media-ui.viewer".
    public init(
        items: [MediaItem],
        showing id: MediaItem.ID? = nil,
        service: some MediaService,
        downloadPolicy: DownloadPolicy = .standard,
        actions: Set<MediaAction> = Set(MediaAction.allCases),
        network: NetworkCost? = .metered,
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) {
        var log = log
        log.category = "media-ui.viewer"
        let (unique, duplicateCount) = Self.unique(items)
        let positions = Self.positions(of: unique)
        self.items = unique
        self.positions = positions
        if let id, positions[id] != nil {
            shownID = id
        } else {
            shownID = unique.first?.id
            if let id {
                log.warning("Item \(redacted: id) isn't among the \(unique.count) items: showing the first")
            }
        }
        if duplicateCount > 0 {
            log.warning("Left out items that repeat another's identifier: \(duplicateCount)")
        }
        self.service = service
        self.downloadPolicy = downloadPolicy
        actionPolicy = MediaActionPolicy(enabled: actions)
        self.network = network
        stopwatch = Stopwatch(clock)
        self.log = log
    }

    // MARK: Showing

    /// Starts showing: logs the page that shows, and downloads it if the policy allows. Call it as the viewer appears.
    public func start() {
        guard !isStarted else {
            log.debug("The viewer shows already")
            return
        }
        isStarted = true
        isStopped = false
        log.notice("The viewer shows \(public: pageDescription)")
        considerAutomaticDownload()
    }

    /// Stops showing: cancels the downloads under way, which show as not started again. Call it as the viewer goes.
    public func stop() {
        guard !isStopped else {
            log.debug("The viewer is closed already")
            return
        }
        isStarted = false
        isStopped = true
        let stopped = downloads.filter(\.value.isRunning).map(\.key)
        for id in stopped {
            downloads[id] = nil
        }
        tasks.cancelAll()
        log.notice("The viewer closed; downloads stopped: \(stopped.count)")
    }

    /// The position of the item showing among the pages, from 0; nil when there are no pages.
    public var currentIndex: Int? {
        shownID.flatMap { positions[$0] }
    }

    /// The item showing; nil when there are no pages.
    public var currentItem: MediaItem? {
        currentIndex.map { items[$0] }
    }

    /// Shows the next page, if there's one.
    public func showNext() {
        guard let index = currentIndex, index + 1 < items.count else {
            log.debug("No page follows \(public: pageDescription)")
            return
        }
        show(items[index + 1].id)
    }

    /// Shows the page before, if there's one.
    public func showPrevious() {
        guard let index = currentIndex, index > 0 else {
            log.debug("No page comes before \(public: pageDescription)")
            return
        }
        show(items[index - 1].id)
    }

    /// Shows the item with `id`, if it's among the pages.
    func show(_ id: MediaItem.ID?) {
        guard id != shownID else { return }
        guard let id, positions[id] != nil else {
            log.warning("No page shows the item asked for: staying on \(public: pageDescription)")
            return
        }
        shownID = id
        log.debug("Showing item \(redacted: id), \(public: pageDescription)")
        considerAutomaticDownload()
    }

    /// "page 3 of 12", or "no page".
    var pageDescription: String {
        guard let index = currentIndex else { return "no page" }
        return "page \(index + 1) of \(items.count)"
    }

    // MARK: Items

    /// Takes the app's items again, after they changed: a new item arrived, one went, or one's file came.
    ///
    /// The item showing keeps showing. When it's gone, the one that took its place shows, or the last page when it
    /// was the last; downloads of the items that went stop. An item the viewer downloaded stays on the device, whatever
    /// `items` says.
    ///
    /// - Parameter items: The pages, in order. An item whose identifier repeats an earlier one's is left out.
    public func update(_ items: [MediaItem]) {
        let (unique, duplicateCount) = Self.unique(items)
        if duplicateCount > 0 {
            log.warning("Left out items that repeat another's identifier: \(duplicateCount)")
        }
        log.debug("The items changed: \(unique.count) pages")
        replaceItems(with: unique)
    }

    /// Shows `newItems` as the pages, keeping the item showing where it can.
    func replaceItems(with newItems: [MediaItem]) {
        let previousIndex = currentIndex
        let previousID = shownID
        items = newItems.map { item in
            var item = item
            if downloads[item.id]?.phase == .complete {
                item.isOnDevice = true
            }
            return item
        }
        positions = Self.positions(of: items)
        let gone = downloads.keys.filter { positions[$0] == nil }
        for id in gone {
            if downloads[id]?.isRunning == true {
                tasks.cancel(id)
                log.debug("Stopped the download of item \(redacted: id): it's no longer among the pages")
            }
            downloads[id] = nil
        }
        if let previousID, positions[previousID] != nil {
            // The item showing is still among the pages.
        } else if items.isEmpty {
            shownID = nil
            log.notice("No page is left to show")
        } else {
            let index = min(previousIndex ?? 0, items.count - 1)
            shownID = items[index].id
            let id = items[index].id
            log.debug("Showing item \(redacted: id) in place of the one that went, \(public: pageDescription)")
        }
        considerAutomaticDownload()
    }

    // MARK: State of the items

    /// Where an item's file is: on the device, not started, or how far its download has got.
    ///
    /// - Parameter id: The item's identifier.
    /// - Returns: The state; not started, with no size, for an item that isn't among the pages.
    public func transferState(of id: MediaItem.ID) -> TransferState {
        guard let index = positions[id] else { return .notStarted(byteCount: nil) }
        return TransferState(items[index], download: downloads[id])
    }

    /// Whether the item showing allows `action` now: the app turned it on, the item allows it, and it isn't under way
    /// already. False when there are no pages.
    public func allows(_ action: MediaAction) -> Bool {
        guard let item = currentItem else { return false }
        return refusal(of: action, for: item) == nil
    }

    /// Whether `action` is under way on the item showing, such as a download arriving or a copy being saved.
    public func isRunning(_ action: MediaAction) -> Bool {
        guard let id = currentItem?.id else { return false }
        switch action {
        case .download:
            return downloads[id]?.isRunning ?? false
        case .save, .share, .remove:
            return running[id]?.contains(action) ?? false
        }
    }

    /// Why `item` doesn't allow `action` now; nil when it does.
    func refusal(of action: MediaAction, for item: MediaItem) -> MediaActionPolicy.Refusal? {
        actionPolicy.refusal(of: action, for: item, download: downloads[item.id], running: running[item.id] ?? [])
    }

    // MARK: Helpers

    /// `items` without those whose identifier repeats an earlier one's, and how many were left out.
    static func unique(_ items: [MediaItem]) -> (items: [MediaItem], duplicateCount: Int) {
        var seen = Set<MediaItem.ID>()
        let unique = items.filter { seen.insert($0.id).inserted }
        return (unique, items.count - unique.count)
    }

    /// Where each item is among `items`.
    static func positions(of items: [MediaItem]) -> [MediaItem.ID: Int] {
        Dictionary(uniqueKeysWithValues: items.enumerated().map { ($0.element.id, $0.offset) })
    }
}
