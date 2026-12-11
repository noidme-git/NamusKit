import NamusKitLanguage

/// How much a value from outside the app may hold: how long each of its strings is, in Unicode scalars, and how many
/// items each of its lists has, however deep.
///
/// NamusKitLanguage's `ContentDecoder` holds content from the network to the same bounds, the app's `Limits`, as it
/// reads it; the renderer holds every value a loader hands it to them again, so a value that came another way, from a
/// kit's records or the app's own Swift, can't grow past what content may be.
struct ContentBounds: Sendable {
    /// The most Unicode scalars one string holds.
    var stringLength: Int
    /// The most items one list holds.
    var listLength: Int

    /// The bounds content is held to in an app validated with `limits`: its `contentStringLength` and its
    /// `itemsPerPage`.
    init(_ limits: Limits) {
        stringLength = limits.contentStringLength
        listLength = limits.itemsPerPage
    }

    /// Bounds of `stringLength` scalars and `listLength` items.
    init(stringLength: Int, listLength: Int) {
        self.stringLength = stringLength
        self.listLength = listLength
    }

    /// Whether `value` holds to the bounds, with its own list, when it is one, holding at most `outerListLength`
    /// items: a paged source's list holds every page loaded so far.
    func admits(_ value: Value, outerListLength: Int? = nil) -> Bool {
        if case .list(let items) = value, let outerListLength {
            return items.count <= outerListLength && items.allSatisfy { admits($0) }
        }
        switch value {
        case .string(let text):
            return text.unicodeScalars.count <= stringLength
        case .money(_, let code):
            return code.unicodeScalars.count <= stringLength
        case .list(let items):
            return items.count <= listLength && items.allSatisfy { admits($0) }
        case .record(let fields):
            return fields.values.allSatisfy { admits($0) }
        case .null, .bool, .integer, .number, .decimal, .date, .duration:
            return true
        }
    }
}
