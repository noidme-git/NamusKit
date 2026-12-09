/// A stream of typed values from a kit on the device, such as a list of conversations or a timeline, offered to
/// definitions under a qualified name as a data source.
///
/// The provider declares its item record, marking the fields that hold personal data, and the other types its fields
/// use. The renderer subscribes with ``feed`` and shows each snapshot.
public struct DataProvider: Identifiable, Sendable {
    /// What a screen asks a provider for.
    public struct Request: Sendable {
        /// The arguments by parameter name.
        public let parameters: [Identifier: Value]
        /// How many pages to cover, from the first; 1 unless the screen loaded more.
        public let pages: Int

        /// A request.
        public init(parameters: [Identifier: Value], pages: Int = 1) {
            self.parameters = parameters
            self.pages = pages
        }
    }

    /// What a provider holds at one moment.
    public struct Snapshot: Sendable {
        /// The items, records of the item type.
        public let items: [Value]
        /// Whether another page can be loaded.
        public let hasMore: Bool

        /// A snapshot.
        public init(items: [Value], hasMore: Bool = false) {
            self.items = items
            self.hasMore = hasMore
        }
    }

    /// The provider's name.
    public let name: QualifiedName
    /// Its parameters.
    public let parameters: [Parameter]
    /// The record each item is.
    public let item: RecordType
    /// Other records its fields use.
    public let records: [RecordType]
    /// Enumerations its fields use.
    public let enumerations: [EnumerationType]
    /// Whether it keeps sending snapshots as its data changes.
    public let isLive: Bool
    /// Whether it pages.
    public let isPaged: Bool
    /// Starts sending snapshots for a request, until the stream is cancelled or ends.
    public let feed: @Sendable (Request) -> AsyncThrowingStream<Snapshot, any Error>

    /// The provider's name, which identifies it in a registry.
    public var id: QualifiedName { name }

    /// A provider.
    public init(
        _ name: QualifiedName,
        parameters: [Parameter] = [],
        item: RecordType,
        records: [RecordType] = [],
        enumerations: [EnumerationType] = [],
        isLive: Bool = false,
        isPaged: Bool = false,
        feed: @escaping @Sendable (Request) -> AsyncThrowingStream<Snapshot, any Error>
    ) {
        self.name = name
        self.parameters = parameters
        self.item = item
        self.records = records
        self.enumerations = enumerations
        self.isLive = isLive
        self.isPaged = isPaged
        self.feed = feed
    }
}
