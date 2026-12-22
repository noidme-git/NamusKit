import SwiftUI

/// An order as a list of orders shows it: where it stands, in the app's words, when that was, and the lines it holds.
///
/// The app passes in everything as it has it: the status's words, such as "Delivered" or "Arriving Friday", and the
/// tone they're drawn in, the date the status is about, such as when it was delivered or placed, and each line as a
/// ``CartLine`` with how many of it the order holds. The kit works out nothing about an order: not its status, not its
/// total, not whether it can be returned. Its logs never write the status's words, a line, an amount or a date.
///
/// ```swift
/// OrderSummary(
///     id: order.id,
///     status: Text("Delivered"),
///     statusTone: .success,
///     date: order.deliveredAt,
///     lines: order.items.map { OrderSummary.Line($0.cartLine, quantity: $0.count) }
/// )
/// ```
public struct OrderSummary: Sendable, Equatable, Identifiable {
    /// One line of an order: what was bought, and how many of it the order holds where the app gives it.
    public struct Line: Sendable, Equatable, Identifiable {
        /// What was bought, with the price the app gives, such as what was paid.
        public var line: CartLine
        /// How many of it the order holds; nil leaves the quantity out.
        public var quantity: Int?

        /// The line's identifier: its ``CartLine``'s.
        public var id: CartLine.ID {
            line.id
        }

        /// Creates a line of an order.
        ///
        /// - Parameters:
        ///   - line: What was bought.
        ///   - quantity: How many of it the order holds; nil, the default, leaves the quantity out.
        public init(_ line: CartLine, quantity: Int? = nil) {
            self.line = line
            self.quantity = quantity
        }
    }

    /// The order's identifier. The kit's logs write it only redacted.
    public var id: String
    /// Where the order stands, in the app's words, such as "Delivered", "Arriving Friday" or "Cancelled".
    public var status: Text
    /// The tone the status is drawn in, such as success for delivered and danger for cancelled.
    public var statusTone: Tone
    /// When the status happened, such as when the order was delivered or placed.
    public var date: Date
    /// The order's lines, in the app's order.
    public var lines: [Line]

    /// Creates an order's summary.
    ///
    /// - Parameters:
    ///   - id: The order's identifier.
    ///   - status: Where the order stands, in the app's words.
    ///   - statusTone: The tone the status is drawn in; the accent by default.
    ///   - date: When the status happened.
    ///   - lines: The order's lines, in order.
    public init(id: String, status: Text, statusTone: Tone = .accent, date: Date, lines: [Line]) {
        self.id = id
        self.status = status
        self.statusTone = statusTone
        self.date = date
        self.lines = lines
    }
}
