/// Which of a ``MediaViewerModel``'s actions an item allows now: those the app turned on, as far as the item and the
/// work under way on it let them.
struct MediaActionPolicy: Sendable, Hashable {
    /// Why an action isn't offered.
    enum Refusal: Sendable, Hashable {
        /// The app didn't turn it on.
        case turnedOff
        /// The person may not see the item yet.
        case concealed
        /// Its sender asked to keep it inside the app: it doesn't allow export.
        case exportRestricted
        /// Its file isn't on the device yet.
        case notOnDevice
        /// Its file is on the device already.
        case onDevice
        /// The same action, or removing it, is under way on it.
        case running

        /// The refusal's name, for logs.
        var logName: String {
            switch self {
            case .turnedOff: "turned off"
            case .concealed: "concealed"
            case .exportRestricted: "export restricted"
            case .notOnDevice: "not on the device"
            case .onDevice: "on the device already"
            case .running: "under way"
            }
        }
    }

    /// The actions the app turned on.
    let enabled: Set<MediaAction>

    /// Why `item` doesn't allow `action` now; nil when it does.
    ///
    /// - Parameters:
    ///   - action: The action.
    ///   - item: The item, as the viewer shows it.
    ///   - download: The viewer's download of it, if there's one.
    ///   - running: The other actions under way on it.
    func refusal(
        of action: MediaAction,
        for item: MediaItem,
        download: DownloadRecord?,
        running: Set<MediaAction>
    ) -> Refusal? {
        guard enabled.contains(action) else { return .turnedOff }
        // An item on its way out takes nothing more.
        guard !running.contains(.remove) else { return .running }
        switch action {
        case .download:
            return downloadRefusal(for: item, download: download)
        case .save, .share:
            return exportRefusal(of: action, for: item, running: running)
        case .remove:
            return nil
        }
    }

    /// Why `item` can't download now: it's concealed, on the device already, or downloading.
    private func downloadRefusal(for item: MediaItem, download: DownloadRecord?) -> Refusal? {
        if item.isConcealed { return .concealed }
        if item.isOnDevice { return .onDevice }
        if download?.isRunning == true { return .running }
        return nil
    }

    /// Why `item`'s file can't leave the app now, saved or shared: it's concealed or doesn't allow export, isn't on the
    /// device, or `action` is under way on it.
    private func exportRefusal(of action: MediaAction, for item: MediaItem, running: Set<MediaAction>) -> Refusal? {
        if item.isConcealed { return .concealed }
        if !item.allowsExport { return .exportRestricted }
        if !item.isOnDevice { return .notOnDevice }
        if running.contains(action) { return .running }
        return nil
    }
}
