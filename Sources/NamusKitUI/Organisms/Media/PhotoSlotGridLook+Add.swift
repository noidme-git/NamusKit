import NamusKitCore
import SwiftUI

/// The slots that add a photo or a video: which kinds the grid adds, what each slot shows, reads and writes.
extension PhotoSlotGridLook {
    /// What each slot that adds among `slots` adds, in their order: one kind, or several from a menu.
    static func addSlots(in slots: [Slot]) -> [[PhotoSlotGrid.Kind]] {
        slots.compactMap { slot in
            if case .add(let kinds) = slot { kinds } else { nil }
        }
    }

    /// How many more photos fit in a grid of `count` with room for `maximum`, which the slots that add show under their
    /// symbol, "12 left": none once it's full or past it; nil for a grid that takes any number, whose `maximum` is
    /// `.max`, so it shows no count.
    static func placesLeft(count: Int, maximum: Int) -> Int? {
        maximum == .max ? nil : max(maximum - max(count, 0), 0)
    }

    /// Runs the app's action for the slot that adds `kind`, and writes it with the kind.
    static func add(_ kind: PhotoSlotGrid.Kind, events: PhotoSlotGridEvents, onAdd: (PhotoSlotGrid.Kind) -> Void) {
        events.addTapped(kind: kind)
        onAdd(kind)
    }

    /// "Add Photo" or "Add video": the slot that adds `kind`.
    static func addWords(_ kind: PhotoSlotGrid.Kind) -> LocalizedStringResource {
        switch kind {
        case .photo:
            LocalizedStringResource(
                "Add Photo",
                bundle: #bundle,
                comment: """
                    The button in the first free place among a profile's or a listing's photos: adds a photo there.
                    """
            )
        case .video:
            LocalizedStringResource(
                "Add video",
                bundle: #bundle,
                comment: """
                    The button beside Add Photo among the photos and videos of a profile, a listing or a report: adds \
                    a video there.
                    """
            )
        }
    }

    /// The symbol on the slot that adds `kind`: a plus for a photo, as a grid of photos alone has always shown, and a
    /// video camera with a plus for a video.
    static func addSymbol(_ kind: PhotoSlotGrid.Kind) -> String {
        switch kind {
        case .photo: "plus"
        case .video: "video.badge.plus"
        }
    }

    /// The symbol on the slot that adds `kinds`: the one kind's, or a plus where it adds several from its menu.
    static func addSymbol(_ kinds: [PhotoSlotGrid.Kind]) -> String {
        guard kinds.count == 1, let kind = kinds.first else { return "plus" }
        return addSymbol(kind)
    }

    /// What VoiceOver reads of the slot that adds `kinds`: "Add Photo" or "Add video", a button; where it adds both
    /// from its menu, "Add Photo, Add video", and Voice Control answers to either. "Required" follows where the grid
    /// `isRequired`, as a required form field's label reads. Its value is how many more fit, `placesLeft`, as the slot
    /// shows it, "12 left"; none for a grid that takes any number.
    static func addAccessibility(
        _ kinds: [PhotoSlotGrid.Kind],
        isRequired: Bool,
        placesLeft: Int?
    ) -> ViewAccessibility {
        let named: ViewAccessibility.Words
        if kinds.count == 1, let kind = kinds.first {
            named = isRequired ? .given(FormFieldLook.required(Text(addWords(kind)))) : .kit(addWords(kind))
        } else {
            let names = SpokenList.joined(kinds.map { Text(addWords($0)) }) ?? Text(verbatim: "")
            named = .given(isRequired ? FormFieldLook.required(names) : names)
        }
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(named),
            value: placesLeft.map { .kit(KitWords.left($0)) },
            inputLabels: kinds.count > 1 ? kinds.map { .kit(addWords($0)) } : [],
            minimumHitSide: HitArea.minimumSize
        )
    }
}
