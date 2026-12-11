import NamusKitLanguage

// What a data source gives, read from the app that declares it: the runtime asks it of each source a screen reads,
// and the sensitivity check of each request a screen makes.
extension ValidatedApp {
    /// The type of the values `source`, in the data file `file`, gives: its endpoint's response, its socket's message,
    /// its bundled file's type, or a list of its provider's items.
    func valueType(of source: DataDefinition.Source, in file: Identifier) -> ValueType? {
        switch source.origin {
        case .endpoint(let endpoint): dataFiles[file]?.endpoints[endpoint]?.response
        case .provider(let name): vocabulary.providers[name].map { .list(.named($0.item.name)) }
        case .socket(let socket): socket.message
        case .bundled(_, let type): type
        }
    }

    /// Whether `source` pages, so its list grows as more is loaded.
    func isPaged(_ source: DataDefinition.Source) -> Bool {
        switch source.origin {
        case .endpoint: source.pageSize != nil
        case .provider(let name): vocabulary.providers[name]?.isPaged ?? false
        case .socket, .bundled: false
        }
    }
}
