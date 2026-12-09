import Foundation

/// Something a ``CallHistoryModel`` couldn't do with its history, for the screen to tell the person.
///
/// The model keeps its latest failure in ``CallHistoryModel/failure`` until the screen dismisses it. The error says
/// why: a ``CallHistoryError`` when the file isn't one the kit can read, or what the app's file store threw.
public struct CallHistoryFailure: Sendable, Identifiable, Equatable {
    /// What didn't happen.
    public enum Operation: Sendable, Hashable, CaseIterable {
        /// Reading the history from its file.
        case load
        /// Writing the history to its file.
        case save
        /// Removing calls, or the whole history.
        case remove
    }

    /// The failure's identifier, new for each failure.
    public let id: UUID
    /// What didn't happen.
    public let operation: Operation
    /// Why.
    public let error: any Error

    /// Creates a failure with a new identifier.
    public init(operation: Operation, error: any Error) {
        id = UUID()
        self.operation = operation
        self.error = error
    }

    /// Whether two values are the same failure.
    public static func == (lhs: CallHistoryFailure, rhs: CallHistoryFailure) -> Bool {
        lhs.id == rhs.id && lhs.operation == rhs.operation
    }
}

extension CallHistoryFailure.Operation {
    /// The operation's name, for logs.
    var logName: String {
        switch self {
        case .load: "read"
        case .save: "save"
        case .remove: "remove from"
        }
    }
}
