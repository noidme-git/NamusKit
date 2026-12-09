import Foundation
import NamusKitCore
import Observation
import SwiftUI

/// The brain of a media picker and the screen that follows it: the items the person picked, in the order they picked
/// them, within the app's limits.
///
/// Each item the person taps joins the end of the selection and shows its number there, from 1; taking one out moves
/// those after it up. The person can reorder the selection, as a screen before sending lets them. An item the
/// ``SelectionLimits`` don't allow stays out, and ``refusal`` says why, for the screen to tell the person; with a limit
/// of one, picking another item takes the place of the one picked, as a single-choice picker does.
///
/// ```swift
/// @State private var picker = MediaPickerModel(limits: SelectionLimits(maximumCount: 30), log: log)
///
/// LazyVGrid(columns: columns) {
///     ForEach(recent) { item in
///         PhotoCell(item, number: picker.position(of: item.id))  // the app's own cell view
///             .onTapGesture { picker.toggle(item) }
///     }
/// }
/// Button("Next") { send(picker.finish()) }
///     .disabled(picker.selection.isEmpty)
/// ```
///
/// Give it the app's NamusKitCore `Log` to see what happens: it writes each pick, refusal and change under
/// "media-ui.picker", with items only as redacted identifiers.
@MainActor
@Observable
public final class MediaPickerModel {
    /// What the person may pick. Changing it lets go of the items that no longer fit, and of the latest picks past
    /// its count.
    public var limits: SelectionLimits {
        didSet { limitsDidChange(from: oldValue) }
    }

    /// The items picked, in order: the person's order of picking, or the one they rearranged it into.
    public internal(set) var selection: [MediaItem]

    /// Why the latest pick stayed out, until the next change to the selection or ``dismissRefusal()``.
    public internal(set) var refusal: SelectionRefusal?

    /// Where each picked item is in the selection, from 0.
    var positions: [MediaItem.ID: Int]

    @ObservationIgnored let log: Log

    /// Creates a picker.
    ///
    /// - Parameters:
    ///   - limits: What the person may pick; up to 30 photos and videos by default.
    ///   - selection: The items picked already, in order, such as when the person comes back to change a selection;
    ///     none by default. Those that don't fit the limits, repeat another's identifier, or come past the count are
    ///     left out.
    ///   - log: Where the picker writes what it does, under "media-ui.picker".
    public init(limits: SelectionLimits = SelectionLimits(), selection: [MediaItem] = [], log: Log = .disabled) {
        var log = log
        log.category = "media-ui.picker"
        let kept = Self.fitting(selection, within: limits)
        if kept.count < selection.count {
            log.warning("Left out \(selection.count - kept.count) of the \(selection.count) items picked already")
        }
        self.limits = limits
        self.selection = kept
        positions = Self.positions(of: kept)
        self.log = log
    }

    // MARK: Reading

    /// Whether the selection holds as many items as it may.
    public var isFull: Bool {
        selection.count >= limits.maximumCount
    }

    /// How many more items the person may pick.
    public var remainingCount: Int {
        max(0, limits.maximumCount - selection.count)
    }

    /// Whether the item with `id` is picked.
    public func isSelected(_ id: MediaItem.ID) -> Bool {
        positions[id] != nil
    }

    /// The number the item with `id` shows, its place in the selection from 1; nil when it isn't picked.
    public func position(of id: MediaItem.ID) -> Int? {
        positions[id].map { $0 + 1 }
    }

    // MARK: Picking

    /// Adds `item` to the end of the selection, if the limits allow it.
    ///
    /// An item picked already keeps its place. With a limit of one, the item takes the place of the one picked.
    ///
    /// - Returns: Why the item stayed out, which ``refusal`` holds too; nil when it's picked.
    @discardableResult
    public func select(_ item: MediaItem) -> SelectionRefusal? {
        if let index = positions[item.id] {
            log.debug("Item \(redacted: item.id) is picked already, at \(index + 1) of \(selection.count)")
            return nil
        }
        if let refusal = limits.refusal(of: item) {
            return refuse(item, refusal)
        }
        if isFull {
            guard limits.maximumCount == 1 else {
                return refuse(item, .limitReached(maximumCount: limits.maximumCount))
            }
            let replaced = selection[0].id
            selection.removeAll()
            log.info("Picked item \(redacted: item.id) in place of item \(redacted: replaced)")
        } else {
            log.info("Picked item \(redacted: item.id): \(selection.count + 1) of at most \(limits.maximumCount)")
        }
        selection.append(item)
        selectionDidChange()
        return nil
    }

    /// Takes the item with `id` out of the selection; those after it move up.
    public func deselect(_ id: MediaItem.ID) {
        guard let index = positions[id] else {
            log.debug("Item \(redacted: id) isn't picked")
            return
        }
        selection.remove(at: index)
        log.info("Took item \(redacted: id) out of the selection; picks left: \(selection.count)")
        selectionDidChange()
    }

    /// Takes `item` out of the selection if it's picked, and adds it if it isn't: what a tap on a picker's cell does.
    ///
    /// - Returns: Why the item stayed out when it wasn't picked; nil otherwise.
    @discardableResult
    public func toggle(_ item: MediaItem) -> SelectionRefusal? {
        if isSelected(item.id) {
            deselect(item.id)
            return nil
        }
        return select(item)
    }

    /// Moves the picked items at `source` to before `destination`, as a list's reordering reports it; offsets outside
    /// the selection change nothing.
    ///
    /// - Parameters:
    ///   - source: The offsets of the items to move, from 0.
    ///   - destination: The offset to move them to, in the selection as it was, from 0 to its count.
    public func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard !source.isEmpty,
              source.allSatisfy({ selection.indices.contains($0) }),
              (0...selection.count).contains(destination)
        else {
            log.warning("Didn't move picked items: the offsets are outside the selection of \(selection.count)")
            return
        }
        selection.move(fromOffsets: source, toOffset: destination)
        log.info("Moved picked items: \(source.count)")
        selectionDidChange()
    }

    /// Takes every item out of the selection.
    public func deselectAll() {
        guard !selection.isEmpty else {
            log.debug("Nothing is picked")
            return
        }
        let count = selection.count
        selection.removeAll()
        log.info("Took every item out of the selection: \(count)")
        selectionDidChange()
    }

    /// Clears the latest ``refusal``, once the screen has told the person.
    public func dismissRefusal() {
        guard refusal != nil else { return }
        refusal = nil
        log.debug("The refusal was dismissed")
    }

    /// Ends picking: hands over the items picked, in order, and empties the selection for the next time.
    ///
    /// - Returns: The items picked, in order.
    public func finish() -> [MediaItem] {
        let picked = selection
        log.info("Finished picking; items picked: \(picked.count)")
        selection.removeAll()
        selectionDidChange()
        return picked
    }

    // MARK: Changes

    /// Leaves `item` out for `refusal`, and keeps the refusal for the screen.
    private func refuse(_ item: MediaItem, _ refusal: SelectionRefusal) -> SelectionRefusal {
        self.refusal = refusal
        log.warning("Didn't pick item \(redacted: item.id): \(public: refusal.logName)")
        return refusal
    }

    /// Brings the numbers up to date after the selection changed, and clears a refusal it answers.
    private func selectionDidChange() {
        positions = Self.positions(of: selection)
        refusal = nil
    }

    /// Lets go of the items the new limits don't allow.
    private func limitsDidChange(from previous: SelectionLimits) {
        guard limits != previous else { return }
        let kept = Self.fitting(selection, within: limits)
        guard kept.count < selection.count else {
            log.notice("The limits changed; every pick still fits: \(selection.count)")
            return
        }
        let dropped = selection.count - kept.count
        selection = kept
        selectionDidChange()
        log.notice("The limits changed; picks that no longer fit: \(dropped), picks left: \(kept.count)")
    }

    /// The items of `items` that fit `limits`, each once, in order, up to its count.
    private static func fitting(_ items: [MediaItem], within limits: SelectionLimits) -> [MediaItem] {
        var seen = Set<MediaItem.ID>()
        let allowed = items.filter { item in
            limits.refusal(of: item) == nil && seen.insert(item.id).inserted
        }
        return Array(allowed.prefix(limits.maximumCount))
    }

    /// Where each item is among `items`.
    private static func positions(of items: [MediaItem]) -> [MediaItem.ID: Int] {
        Dictionary(uniqueKeysWithValues: items.enumerated().map { ($0.element.id, $0.offset) })
    }
}
