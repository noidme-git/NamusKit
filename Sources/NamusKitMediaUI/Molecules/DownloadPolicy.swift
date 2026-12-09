import NamusKitMedia

/// Which media downloads without the person asking: by its kind, its size, and what the network costs.
///
/// Each kind has a ``Rule``: always, only on networks the person doesn't pay for by the amount, or never. On a
/// ``NetworkCost/constrained`` network, where the person turned on Low Data Mode, nothing downloads by itself, and
/// with a ``maximumByteCount``, neither does anything larger, nor anything whose size isn't known. What doesn't
/// download by itself waits for the person to ask.
///
/// ```swift
/// var policy = DownloadPolicy.standard
/// policy.videos = .never
/// policy.maximumByteCount = 16_000_000
/// let viewer = MediaViewerModel(items: items, showing: tapped.id, service: media, downloadPolicy: policy)
/// ```
///
/// A concealed item never downloads by itself, and one on the device already needs no download.
///
/// It's the person's setting, so it's `Codable`, to keep in the app's settings store as it is, and each ``Rule`` is
/// stored by a name that stays the same from one version to the next.
public struct DownloadPolicy: Sendable, Hashable, Codable {
    /// When media of one kind downloads without the person asking. Its raw value is the name it's stored by.
    public enum Rule: String, Sendable, Hashable, CaseIterable, Codable {
        /// On any network, but a constrained one.
        case always
        /// Only on an ``NetworkCost/unmetered`` network, such as Wi-Fi.
        case whenUnmetered
        /// Only when the person asks.
        case never
    }

    /// When photos download.
    public var photos: Rule
    /// When videos download.
    public var videos: Rule
    /// When voice notes download.
    public var voiceNotes: Rule
    /// When media of any other kind, such as one the app added, downloads.
    public var otherKinds: Rule
    /// The largest download that starts without the person asking, in bytes, or nil for no limit. With a limit, media
    /// whose size isn't known waits for the person to ask too, and a limit of zero or less, as a setting stored as
    /// zero may hold, lets nothing download by itself.
    public var maximumByteCount: Int?

    /// Creates a policy. The defaults are those of ``standard``.
    ///
    /// - Parameters:
    ///   - photos: When photos download; always by default.
    ///   - videos: When videos download; only on unmetered networks by default.
    ///   - voiceNotes: When voice notes download; always by default.
    ///   - otherKinds: When media of other kinds downloads; only on unmetered networks by default.
    ///   - maximumByteCount: The largest download that starts by itself, in bytes; no limit by default. Zero or less
    ///     lets nothing download by itself.
    public init(
        photos: Rule = .always,
        videos: Rule = .whenUnmetered,
        voiceNotes: Rule = .always,
        otherKinds: Rule = .whenUnmetered,
        maximumByteCount: Int? = nil
    ) {
        self.photos = photos
        self.videos = videos
        self.voiceNotes = voiceNotes
        self.otherKinds = otherKinds
        self.maximumByteCount = maximumByteCount
    }

    /// Photos and voice notes on any network, videos and other kinds only on unmetered ones, as messengers usually
    /// do: what's small and read at once arrives by itself, and what's large waits for Wi-Fi or a tap.
    public static let standard = DownloadPolicy()

    /// Nothing downloads until the person asks: for people who watch their data, and for screens that shouldn't spend
    /// any.
    public static let manual = DownloadPolicy(photos: .never, videos: .never, voiceNotes: .never, otherKinds: .never)

    /// Whether `item` downloads by itself over `network`.
    ///
    /// - Parameters:
    ///   - item: The item.
    ///   - network: What the network the device is on costs.
    /// - Returns: True when it downloads without the person asking; false when it waits for them, or needs no
    ///   download.
    public func allowsAutomaticDownload(of item: MediaItem, over network: NetworkCost) -> Bool {
        decision(for: item, over: network) == .download
    }

    // MARK: Deciding

    /// What the policy decides for one item.
    enum Decision: Sendable, Hashable {
        /// It downloads now.
        case download
        /// It waits for the person to ask, or needs no download, for `reason`.
        case wait(Reason)
    }

    /// Why an item doesn't download by itself.
    enum Reason: Sendable, Hashable {
        /// Its file is on the device already.
        case onDevice
        /// The person may not see it yet.
        case concealed
        /// Its kind's rule is never.
        case ruleIsNever
        /// The network is constrained.
        case constrainedNetwork
        /// The network is metered, and its kind's rule wants an unmetered one.
        case meteredNetwork
        /// It's larger than the limit, or the limit is zero or less.
        case overSizeLimit
        /// There's a limit, and its size isn't known.
        case unknownSize

        /// The reason's name, for logs.
        var logName: String {
            switch self {
            case .onDevice: "on the device"
            case .concealed: "concealed"
            case .ruleIsNever: "its kind waits for a tap"
            case .constrainedNetwork: "Low Data Mode"
            case .meteredNetwork: "a metered network"
            case .overSizeLimit: "over the size limit"
            case .unknownSize: "its size isn't known"
            }
        }
    }

    /// What the policy decides for `item` over `network`, and why.
    func decision(for item: MediaItem, over network: NetworkCost) -> Decision {
        if item.isOnDevice { return .wait(.onDevice) }
        if item.isConcealed { return .wait(.concealed) }
        let rule = rule(for: item.kind)
        if rule == .never { return .wait(.ruleIsNever) }
        switch network {
        case .constrained:
            return .wait(.constrainedNetwork)
        case .metered where rule == .whenUnmetered:
            return .wait(.meteredNetwork)
        case .metered, .unmetered:
            break
        }
        if let maximumByteCount {
            guard maximumByteCount > 0 else { return .wait(.overSizeLimit) }
            guard let byteCount = item.byteCount, byteCount >= 0 else { return .wait(.unknownSize) }
            if byteCount > maximumByteCount { return .wait(.overSizeLimit) }
        }
        return .download
    }

    /// The rule for media of `kind`.
    func rule(for kind: MediaKind) -> Rule {
        switch kind {
        case .photo: photos
        case .video: videos
        case .voiceNote: voiceNotes
        default: otherKinds
        }
    }
}
