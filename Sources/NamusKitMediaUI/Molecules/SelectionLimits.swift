import NamusKitMedia

/// What a ``MediaPickerModel`` lets the person pick: how many items, of which kinds, and how large or long each may be.
///
/// ```swift
/// let limits = SelectionLimits(maximumCount: 30)
/// let status = SelectionLimits(maximumCount: 1, kinds: [.video], maximumDuration: .seconds(60))
/// ```
///
/// An item whose size or length isn't known passes those limits: the app checks it again once it knows, as when it
/// prepares the item to send. A concealed item never passes, as the person may not see it.
public struct SelectionLimits: Sendable, Hashable {
    /// The most items the selection holds at once. With one, picking another item takes the place of the one picked.
    ///
    /// - Precondition: Larger than zero.
    public var maximumCount: Int {
        didSet { Self.checkCount(maximumCount) }
    }
    /// The kinds of media the person may pick; none of any other kind.
    public var kinds: Set<MediaKind>
    /// The largest item the person may pick, in bytes, or nil for no limit.
    ///
    /// - Precondition: Larger than zero when given.
    public var maximumByteCount: Int? {
        didSet { Self.checkByteCount(maximumByteCount) }
    }
    /// The longest an item the person picks may play, or nil for no limit.
    ///
    /// - Precondition: Longer than zero when given.
    public var maximumDuration: Duration? {
        didSet { Self.checkDuration(maximumDuration) }
    }

    /// Creates limits.
    ///
    /// - Parameters:
    ///   - maximumCount: The most items the selection holds; 30 by default.
    ///   - kinds: The kinds the person may pick; photos and videos by default.
    ///   - maximumByteCount: The largest item, in bytes; no limit by default.
    ///   - maximumDuration: The longest an item may play; no limit by default.
    /// - Precondition: `maximumCount` is larger than zero, and `maximumByteCount` and `maximumDuration` are too when
    ///   given.
    public init(
        maximumCount: Int = 30,
        kinds: Set<MediaKind> = [.photo, .video],
        maximumByteCount: Int? = nil,
        maximumDuration: Duration? = nil
    ) {
        Self.checkCount(maximumCount)
        Self.checkByteCount(maximumByteCount)
        Self.checkDuration(maximumDuration)
        self.maximumCount = maximumCount
        self.kinds = kinds
        self.maximumByteCount = maximumByteCount
        self.maximumDuration = maximumDuration
    }

    /// Why `item` can't be picked whatever else is picked: concealed, of another kind, too large or too long; nil
    /// when it can be. The number already picked is the picker's to check.
    func refusal(of item: MediaItem) -> SelectionRefusal? {
        if item.isConcealed {
            return .concealed
        }
        if !kinds.contains(item.kind) {
            return .unsupportedKind
        }
        if let maximumByteCount, let byteCount = item.byteCount, byteCount > maximumByteCount {
            return .tooLarge(maximumByteCount: maximumByteCount)
        }
        if let maximumDuration, let duration = item.duration, duration > maximumDuration {
            return .tooLong(maximumDuration: maximumDuration)
        }
        return nil
    }

    // The limits' rules, checked as they're created and whenever one is changed.

    private static func checkCount(_ count: Int) {
        precondition(count > 0, "A selection must be able to hold at least one item")
    }

    private static func checkByteCount(_ byteCount: Int?) {
        precondition(byteCount.map { $0 > 0 } ?? true, "A maximum byte count must be larger than zero")
    }

    private static func checkDuration(_ duration: Duration?) {
        precondition(duration.map { $0 > .zero } ?? true, "A maximum duration must be longer than zero")
    }
}
