import NamusKitCore
import SwiftUI

/// A slot of a ``PhotoSlotGrid`` that adds: its symbol on the field surface, in a slot's frame, with how many more
/// photos fit under it, "12 left", where the grid has a most, and a form field's required mark where the grid must
/// have something. With one kind, a tap runs the app's `onAdd` with it; with several, where one place is left for them
/// all, it opens a menu with each kind's words and symbol. VoiceOver reads it as
/// ``PhotoSlotGridLook/addAccessibility(_:isRequired:placesLeft:)`` says, and each kind added is written by the grid's
/// events, with its kind.
///
/// - Made of: a slot's ``PhotoSlotFrame`` with an ``Icon`` and the count in a text role, in a button or a `Menu`.
/// - Used by: ``PhotoSlotGrid``.
struct PhotoSlotAdd: View {
    /// What it adds: one kind, or several from its menu.
    let kinds: [PhotoSlotGrid.Kind]
    /// Whether the grid must have a photo or a video, which marks the slot.
    let isRequired: Bool
    /// How many more photos fit, shown under the symbol; nil for a grid that takes any number.
    let placesLeft: Int?
    let metrics: PhotoSlotGridMetrics
    let events: PhotoSlotGridEvents
    let onAdd: (PhotoSlotGrid.Kind) -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let shape = theme.corners.shape(for: .card)
        let accessibility = PhotoSlotGridLook.addAccessibility(kinds, isRequired: isRequired, placesLeft: placesLeft)
        if kinds.count == 1, let kind = kinds.first {
            Button {
                PhotoSlotGridLook.add(kind, events: events, onAdd: onAdd)
            } label: {
                face
            }
            .buttonStyle(MarkButtonStyle(focusShape: shape))
            .viewAccessibility(accessibility)
        } else {
            Menu {
                ForEach(kinds, id: \.self) { kind in
                    Button {
                        PhotoSlotGridLook.add(kind, events: events, onAdd: onAdd)
                    } label: {
                        Label {
                            Text(PhotoSlotGridLook.addWords(kind))
                        } icon: {
                            Image(systemName: PhotoSlotGridLook.addSymbol(kind))
                        }
                    }
                }
            } label: {
                face
            }
            .menuStyle(.button)
            .buttonStyle(MarkButtonStyle(focusShape: shape))
            .menuIndicator(.hidden)
            .viewAccessibility(accessibility)
        }
    }

    /// What it shows: its symbol in a slot's frame, with how many more fit under it and the required mark where the
    /// grid is required.
    private var face: some View {
        PhotoSlotFrame(metrics: metrics)
            .overlay {
                VStack(spacing: theme.spacing.xxSmall) {
                    Icon(systemImage: PhotoSlotGridLook.addSymbol(kinds), coloring: .accent, textStyle: .title2)
                    if let placesLeft {
                        Text(KitWords.left(placesLeft))
                            .textRole(.footnote)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(metrics.spacing)
            }
            .overlay(alignment: .topTrailing) {
                if isRequired {
                    Text(verbatim: FormFieldLook.requiredMark)
                        .textRole(.danger)
                        .padding(metrics.spacing)
                }
            }
            .contentShape(theme.corners.shape(for: .card))
    }
}

/// A slot's frame in a ``PhotoSlotGrid``: the slots' shape on the field surface, in the card's corners. An empty slot
/// is this alone; a slot that adds draws its symbol over it.
///
/// - Used by: ``PhotoSlotGrid``, for its empty slots and its slots that add.
struct PhotoSlotFrame: View {
    let metrics: PhotoSlotGridMetrics

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Color.clear
            .aspectRatio(metrics.aspectRatio, contentMode: .fit)
            .surface(.field, in: theme.corners.shape(for: .card))
    }
}
