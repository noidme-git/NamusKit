/// What goes wrong in reporting and moderation.
public enum ModerationError: Error, Sendable, Hashable {
    /// A report holds more than its limits allow: details too long, or too many links or pieces of evidence.
    case invalidReport
}
