import SwiftUI

extension View {
    /// Draws this view on the surface the theme gives `role`, in the role's shape: Liquid Glass, an opaque surface
    /// raised to its height, a system material, or nothing but an edge, whatever the theme maps the role to.
    ///
    /// This is the one way the kit's views get a background, so a view drawn on `.card` looks right in every theme.
    /// Apply it after the view's padding and frame, as with any background. The surface also colours what's on it so
    /// it reads there, unless the content sets its own colour.
    ///
    /// ```swift
    /// VStack(alignment: .leading) { ... }
    ///     .padding(theme.spacing.large)
    ///     .surface(.card)
    ///
    /// Text("Unread")
    ///     .padding(.horizontal, theme.spacing.medium)
    ///     .surface(.chip, isSelected: showsUnreadOnly)
    /// ```
    ///
    /// Place neighbouring floating surfaces in one `GlassEffectContainer`: where a theme draws them as glass, they're
    /// drawn together and can blend, since glass can't sample other glass.
    ///
    /// A surface only draws, and writes nothing to the log. It changes nothing VoiceOver reads: what's on it is read as
    /// it is, and a selected or focused state is the view's to say, as its traits.
    ///
    /// A bar along a screen's edge, put in the safe area inset there, asks for its surface to reach into that edge's
    /// safe area with `extendingInto`, as the system's own bars do, so content scrolling under it never shows through a
    /// strip below it, such as above the home indicator. Only what the surface draws reaches there: its fill, its glass
    /// and its dimming. Its content, edge and taps stay inside the view.
    ///
    /// ```swift
    /// HStack { ... }
    ///     .padding(theme.spacing.medium)
    ///     .surface(.bar, extendingInto: .bottom)
    /// ```
    ///
    /// Don't draw a text field with this alone: an input people type into takes
    /// `fieldSurface(isFocused:isInvalid:)`, which draws it on the field surface and writes its focus and validity.
    /// Don't add a second background under or over it: the surface is the view's one background.
    ///
    /// - Made of: the material, fill, edge and height the theme gives the role.
    /// - Used by: ``ActionBar``, ``ActionTile``, ``AddressCard``, ``AnswerCard``, ``AvatarStack``, ``Banner``,
    ///   ``BundlePicker``,
    ///   ``GeneratedAnswerCard``,
    ///   ``Turntable``'s symbol, ``VoiceSearchOverlay``'s sheet,
    ///   ``Bubble``, ``CardStack``, ``CardSurfaceButtonStyle``, ``CartRow``, ``CelebrationOverlay``, ``Chip``,
    ///   ``ChipToggleStyle``, ``ChoiceGroup``, ``CodeField``, ``CompletenessCard``, ``Composer``, ``CouponField``,
    ///   ``DataTable``, ``DecoratedAvatar``, ``FacetSection``, ``FactList``, ``FilterBar``, ``FindBar``,
    ///   ``FilterSheet``,
    ///   ``FloatingButtonStyle``, ``Footnote``, ``FormField``, ``GatedContent``, ``HistogramRow``, ``IconButton``,
    ///   ``ImagePlaceholder``, ``InlineNotice``, ``LinkCard``, ``MatchBreakdown``, ``MediaControls``, ``MediaGrid``,
    ///   ``LocationCard``'s pin,
    ///   ``ProviderCard``,
    ///   ``BidPanel``, once it has ended,
    ///   ``CaptureControls``' time recorded and choice of photo or video,
    ///   ``StoryViewer``'s background and bars,
    ///   ``MediaMosaic``, ``MediaThumbnail``, ``MediaViewer``, ``OngoingBar``, ``OptionSearchList``,
    ///   ``ParticipantGrid``, ``ParticipantTile``, ``PeoplePicker``, ``PhotoSlotGrid``, ``PriceBreakdown``,
    ///   ``ProductCard``, ``ProductGallery``, ``PromotionList``, ``QuantityStepper``, ``QuoteBar``, ``RangeSlider``,
    ///   ``RailSplit``'s chips,
    ///   ``RatingBreakdown``, ``ReactionPicker``, ``RecordingBar``, ``RequestActionBar``, ``ReviewRow``,
    ///   `reportSheet(item:title:question:reasons:report:)`'s sheet,
    ///   `offerEntry(isPresented:step:currencyCode:suggested:onSend:)`'s sheet,
    ///   ``SheetTemplate``'s sheet,
    ///   ``ListingRow``,
    ///   ``ScanOverlay``,
    ///   ``SearchField``, ``SecurityCodeCard``, ``ShipmentTimeline``, ``ShutterButton``, ``SuggestionChips``,
    ///   ``SwatchPicker``, ``SwipeStamp``, ``ThemePicker``,
    ///   ``TabStrip``,
    ///   ``ThreadRow``'s ring round the avatar on a subject's photo,
    ///   ``ThumbnailStrip``,
    ///   ``TimestampLine``, ``TipCardStyle``, ``Toast``, ``TransferOverlay``, ``TypingIndicator``,
    ///   ``VerificationList``, ``VoiceClipPlayer``,
    ///   `completionList(isPresented:items:edge:onChoose:row:)`, `concealed(_:label:)`,
    ///   `previewMenu(isPresented:actions:)`'s actions,
    ///   `fieldSurface(isFocused:isInvalid:)`, the templates ``CallTemplate``, ``CameraTemplate``,
    ///   ``CategoryBrowserTemplate``, ``ConversationTemplate``,
    ///   ``DetailTemplate``, ``DiscoveryTemplate``, ``FormTemplate``, ``GridTemplate``, ``InfoTemplate``,
    ///   ``ListTemplate``, ``LiveStreamTemplate``, ``LockTemplate``, ``MediaSendTemplate``, ``OnboardingTemplate``,
    ///   ``OutcomeTemplate``,
    ///   ``PlacePickerTemplate``, ``SearchTemplate``, ``SettingsTemplate``, ``ShareCodeTemplate``, ``SignInTemplate``
    ///   and ``StepFlowTemplate``, for a screen's background, its pinned bar and the cards of grouped sections, and an
    ///   app's own cards, panels and bars.
    ///   ``TabbedTemplate`` draws its background and its pinned bar on it too, and ``PagedFeedTemplate`` its
    ///   background and its fixed pause and mute.
    ///
    /// - Parameters:
    ///   - role: What the surface is for.
    ///   - isSelected: Whether the surface is selected: it takes the accent's colours, and an accent edge where the
    ///     theme outlines selection.
    ///   - isFocused: Whether the surface has the keyboard's focus: it takes an accent edge.
    ///   - isInvalid: Whether what's on the surface is invalid: it takes a danger edge, even while focused. Say why in
    ///     words near it; colour alone doesn't tell everyone.
    ///   - isInteractive: Whether people act on the surface itself, as on a card that's a button: its edge is a
    ///     control's, and glass reacts to touch. Fields, chips and floating controls always count as interactive for
    ///     their edges.
    ///   - edges: The safe area edges the surface reaches into, for a bar along a screen's edge; none by default.
    ///     Glass that reaches into them is drawn behind the content, so don't extend a surface people act on.
    public func surface(
        _ role: SurfaceRole,
        isSelected: Bool = false,
        isFocused: Bool = false,
        isInvalid: Bool = false,
        isInteractive: Bool = false,
        extendingInto edges: Edge.Set = []
    ) -> some View {
        modifier(RoleShapedSurface(
            request: SurfaceRequest(
                role: role,
                isSelected: isSelected,
                isFocused: isFocused,
                isInvalid: isInvalid,
                isInteractive: isInteractive
            ),
            extendedEdges: edges
        ))
    }

    /// Draws this view on the surface the theme gives `role`, in `shape` rather than the role's own shape, such as a
    /// circle for a round button.
    ///
    /// - Parameters:
    ///   - role: What the surface is for.
    ///   - shape: The surface's shape.
    ///   - isSelected: Whether the surface is selected.
    ///   - isFocused: Whether the surface has the keyboard's focus.
    ///   - isInvalid: Whether what's on the surface is invalid.
    ///   - isInteractive: Whether people act on the surface itself.
    public func surface(
        _ role: SurfaceRole,
        in shape: some InsettableShape,
        isSelected: Bool = false,
        isFocused: Bool = false,
        isInvalid: Bool = false,
        isInteractive: Bool = false
    ) -> some View {
        surface(
            SurfaceRequest(
                role: role,
                isSelected: isSelected,
                isFocused: isFocused,
                isInvalid: isInvalid,
                isInteractive: isInteractive
            ),
            in: shape
        )
    }

    /// Draws this view on the surface `request` asks for, in its role's shape.
    func surface(_ request: SurfaceRequest) -> some View {
        modifier(RoleShapedSurface(request: request, extendedEdges: []))
    }

    /// Draws this view on the surface `request` asks for, in `shape`.
    func surface(_ request: SurfaceRequest, in shape: some InsettableShape) -> some View {
        modifier(SurfaceModifier(request: request, shape: shape, extendedEdges: []))
    }
}

/// What a view asks of a surface: its role, a tone to colour it in, its state, what it carries, and what a
/// component's tokens change about its role's look.
struct SurfaceRequest: Hashable, Sendable {
    /// What the surface is for.
    var role: SurfaceRole
    /// A tone to colour the surface in: its fill on a floating surface, its quiet surface on content.
    var tint: Tone?
    /// Whether the surface is selected.
    var isSelected = false
    /// The tone a selected surface takes: the accent unless a component's tokens pick another.
    var selectedTone = Tone.accent
    /// Whether the surface's tint marks a state of what's on it, such as the reaction a person gave, rather than only
    /// colouring it: with Differentiate Without Color on, it's outlined in the tint's colour too, so the state shows
    /// by more than colour.
    var tintMarksState = false
    /// Whether the surface has the keyboard's focus.
    var isFocused = false
    /// Whether what's on the surface is invalid.
    var isInvalid = false
    /// Whether people act on the surface itself.
    var isInteractive = false
    /// What the surface carries, such as a destructive or disabled control's label.
    var content = SurfaceContent.standard
    /// How many levels the surface rises above the height its theme gives its role, as a card that's a button does
    /// under a pointer. It shows only where the theme shows height, and never above the highest level.
    var raise = 0
    /// Whether the surface's edge is all that shows where it ends, as for a slider's thumb, which carries nothing:
    /// wherever it isn't Liquid Glass, which shows its own, it takes a control's edge in the palette's outline colour,
    /// at least thin, so it stands out at 3:1 on any background, even where the theme draws no edges.
    var showsBoundary = false
    /// The material a component's tokens draw the surface in, in place of its role's; nil for the role's. The
    /// accessibility settings apply to it as to the role's (``ResolvedTheme/material(for:)``).
    var material: Theme.SurfaceMaterial?
    /// The edge a component's tokens give the surface at rest, in place of its role's; nil for the role's. It never
    /// drops below the theme's edge for things people act on (``Theme/Borders/width(for:isInteractive:resting:)``).
    var restingEdge: Theme.BorderWidth?

    /// The tone the surface is coloured in: its tint, or its selected tone while selected; none for a disabled
    /// control, which is neutral.
    var tone: Tone? {
        content == .disabled ? nil : tint ?? (isSelected ? selectedTone : nil)
    }

    /// Whether the surface's edge is a control's.
    var hasControlEdge: Bool {
        isInteractive || role.isInteractive
    }

    /// The edge the surface's state calls for.
    var edge: SurfaceEdge {
        SurfaceEdge(
            isSelected: isSelected,
            isFocused: isFocused,
            isInvalid: isInvalid,
            tintMarksState: tintMarksState
        )
    }
}

/// What a surface carries, so that it can colour it to read on what it draws.
enum SurfaceContent: Hashable, CaseIterable, Sendable {
    /// Content of the app's own: text, symbols, a control's label.
    case standard
    /// The label of a control that deletes or ends something.
    case destructive
    /// The label of a disabled control.
    case disabled

    /// What a button's label is to the surface it sits on: disabled whatever its role, else destructive or standard.
    init(role: ButtonRole?, isEnabled: Bool) {
        if !isEnabled {
            self = .disabled
        } else if role == .destructive {
            self = .destructive
        } else {
            self = .standard
        }
    }

    /// How opaque this content is drawn where it keeps colours of its own, as on glass, a system material or a
    /// swatch: a disabled control's at the theme's ``Theme/Opacities/disabled``, which fades it on any background; any
    /// other at full. Where the content takes a palette colour instead, the disabled one is ``text(in:)``'s.
    func opacity(in opacities: Theme.Opacities) -> Double {
        self == .disabled ? opacities.disabled : 1
    }

    /// The text colour of this content on the palette's neutral surfaces.
    func text<Value>(in palette: Palette<Value>) -> Value {
        switch self {
        case .standard: palette.primaryText
        case .destructive: palette.danger.text
        case .disabled: palette.secondaryText
        }
    }
}

/// Which edge a surface's state calls for. An invalid surface shows as invalid even while it's focused, and a selected
/// one as selected even while its tint marks a state.
enum SurfaceEdge: Hashable {
    /// No state of its own: the role's edge at rest.
    case resting
    /// A tint that marks a state, such as the reaction a person gave.
    case tintedState
    /// Selected.
    case selected
    /// With the keyboard's focus.
    case focused
    /// What's on it is invalid.
    case invalid

    init(isSelected: Bool, isFocused: Bool, isInvalid: Bool, tintMarksState: Bool = false) {
        self = if isInvalid {
            .invalid
        } else if isFocused {
            .focused
        } else if isSelected {
            .selected
        } else {
            tintMarksState ? .tintedState : .resting
        }
    }
}

/// A surface in its role's shape, from the theme's corners.
private struct RoleShapedSurface: ViewModifier {
    let request: SurfaceRequest
    let extendedEdges: Edge.Set

    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content.modifier(SurfaceModifier(
            request: request,
            shape: theme.corners.shape(for: request.role),
            extendedEdges: extendedEdges
        ))
    }
}

/// Draws a surface in one view structure, whatever its material: switching themes or settings changes values, not
/// views, so the content keeps its identity and state.
///
/// Its fill, glass and dimming reach into the safe area's `extendedEdges`; with none, they keep to the view. Glass
/// that reaches there is drawn on a layer behind the content, since glass on the content itself can't; elsewhere it's
/// on the content, so interactive glass reacts to touch. Either way the same views are drawn: only the glass each
/// layer takes changes.
private struct SurfaceModifier<Outline: InsettableShape>: ViewModifier {
    let request: SurfaceRequest
    let shape: Outline
    let extendedEdges: Edge.Set

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    func body(content: Content) -> some View {
        let look = SurfaceLook(request, in: theme)
        let shadow = theme.elevation.shadow(level: look.elevation)
        let extends = !extendedEdges.isEmpty
        content
            .foregroundStyle(look.foreground.shapeStyle)
            .background {
                shape
                    .fill(look.fill.shapeStyle)
                    .shadow(color: shadow?.color ?? .clear, radius: shadow?.radius ?? 0, y: shadow?.yOffset ?? 0)
                    .ignoresSafeArea(.container, edges: extendedEdges)
            }
            .overlay(
                shape.strokeBorder(
                    look.edge?.color ?? .clear,
                    lineWidth: look.edge?.width.points(displayScale: displayScale) ?? 0
                )
            )
            .glassEffect(extends ? .identity : look.glass, in: shape)
            .background {
                shape
                    .fill(Color.clear)
                    .glassEffect(extends ? look.glass : .identity, in: shape)
                    .background(Color.black.opacity(look.dimming), in: shape)
                    .ignoresSafeArea(.container, edges: extendedEdges)
            }
    }
}

#Preview("Surface") {
    ThemesPreview {
        VStack(alignment: .leading) {
            ForEach(SurfaceRole.allCases, id: \.self) { role in
                Text(verbatim: "\(role)")
                    .padding()
                    .surface(role)
            }
            Text(verbatim: "selected")
                .padding()
                .surface(.chip, isSelected: true)
        }
    }
}
