/// Which of a ``MediaViewerModel``'s actions an item allows now: those the app turned on, as far as the item and the
/// work under way on it let them.
struct MediaActionPolicy: Sendable, Hashable {
    /// Why an action isn't offered.
    enum Refusal: Sendable, Hashable {
        /// The app didn't turn it on.
        case turnedOff
        /// The person may not see the item yet.
        case concealed
        /// Its sender asked to keep it inside the app.
        case protected
        /// Its file isn't on the device yet.
        case notOnDevice
        /// Its file is on the device already.
        case onDevice
        /// The same action, or a delete, is under way on it.
        case running

        /// The refusal's name, for logs.
        var logName: String {
            switch self {
            case .turnedOff: "turned off"
            case .concealed: "concealed"
            case .protected: "protected"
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
        guard !running.contains(.delete) else { return .running }
        switch action {
        case .download:
            if item.isConcealed { return .concealed }
            if item.isOnDevice { return .onDevice }
            if download?.isRunning == true { return .running }
        case .save, .share:
            if item.isConcealed { return .concealed }
            if item.isProtected { return .protected }
            if !item.isOnDevice { return .notOnDevice }
            if running.contains(action) { return .running }
        case .delete:
            break
        }
        return nil
    }
}
