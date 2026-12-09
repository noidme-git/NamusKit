/// Why a ``MediaPickerModel`` didn't add an item to the selection, with the limit it would have passed, so the screen
/// can tell the person: "You can pick up to 30", "Videos can be up to 3 minutes long".
public enum SelectionRefusal: Sendable, Hashable {
    /// The selection holds as many items as it may.
    case limitReached(maximumCount: Int)
    /// The picker doesn't take items of this kind, such as a voice note where only photos and videos go.
    case unsupportedKind
    /// The item is larger than the picker takes, in bytes.
    case tooLarge(maximumByteCount: Int)
    /// The item plays for longer than the picker takes.
    case tooLong(maximumDuration: Duration)
    /// The person may not see the item yet, so they can't pick it.
    case concealed
}

extension SelectionRefusal {
    /// The refusal's name, for logs.
    var logName: String {
        switch self {
        case .limitReached: "limitReached"
        case .unsupportedKind: "unsupportedKind"
        case .tooLarge: "tooLarge"
        case .tooLong: "tooLong"
        case .concealed: "concealed"
        }
    }
}
