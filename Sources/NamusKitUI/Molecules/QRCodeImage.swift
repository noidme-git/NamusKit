import CoreImage
import CoreImage.CIFilterBuiltins
import NamusKitCore
import SwiftUI

/// A QR code of a string the app gives, crisp at any size, with dark modules on a light tile in every theme and
/// appearance, so a camera can read it in the dark too.
///
/// The code fills the square it's given, with the quiet zone readers need around it, and its tile takes the theme's
/// medium corners, rounded less where a dense code in a small square would have them cut into the code. It's drawn
/// from the string once, away from the main thread, and again only when the string changes; a drawing that finishes
/// after its string has changed is dropped, so the code shown is always the current string's. A string too long for a
/// QR code, more than 2,331 bytes, shows a placeholder instead.
///
/// ```swift
/// QRCodeImage(inviteLink.absoluteString, label: Text("Your code"))
///     .frame(width: 240)
/// ```
///
/// - States: drawn; too long, an ``ImagePlaceholder``; and briefly empty while it's first drawn.
/// - VoiceOver reads the app's label as an image, such as "Your code", and "Couldn't load" after it when the string is
///   too long. It never reads what the code holds, but offers it as an action, "Copy", which VoiceOver, Voice Control
///   and Full Keyboard Access list: it puts the string on the pasteboard, so someone who can't see the code can paste
///   it into a message instead. The string stays on this device, never on the person's others through Universal
///   Clipboard, and on iOS it leaves the pasteboard after two minutes, as everything the kit copies does. The Mac's
///   pasteboard keeps it until something else is copied.
///
/// A code is only for a camera, so give people who can't use one the same string another way on the screen: as text,
/// such as ``CodeGroupsText`` for a pairing code, or a `ShareLink` of a link. For a code that holds something people
/// shouldn't paste around, such as a pairing token, turn the Copy action off with `.qrCodeCopyable(false)`, and show
/// what it holds as text where people can read it out instead.
///
/// Don't put a secret in a code people show in public. It writes to the log under "ui.qr-code": at debug when it's
/// drawn, a warning when the string is too long and an error when drawing fails, each once for each string, and at
/// info when someone copies it; never the string or its length.
///
/// - Made of: a light tile of the code's modules, drawn from the string, in the theme's medium corners, and an
///   ``ImagePlaceholder`` for a string it can't draw.
/// - Used by: an app's share and pairing screens.
public struct QRCodeImage: View {
    private let payload: String
    private let label: Text

    /// Creates the code of `payload`, labelled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - payload: What the code holds, such as a link.
    ///   - labelKey: What the code is, for VoiceOver, such as "Your code".
    public init(_ payload: String, label labelKey: LocalizedStringKey) {
        self.init(payload, label: Text(labelKey))
    }

    /// Creates the code of `payload`, labelled by a localized string resource, such as one from a package's bundle.
    ///
    /// - Parameters:
    ///   - payload: What the code holds.
    ///   - labelResource: What the code is, for VoiceOver.
    @_disfavoredOverload
    public init(_ payload: String, label labelResource: LocalizedStringResource) {
        self.init(payload, label: Text(labelResource))
    }

    /// Creates the code of `payload`, labelled by a string read as it is.
    ///
    /// - Parameters:
    ///   - payload: What the code holds.
    ///   - label: What the code is, for VoiceOver.
    @_disfavoredOverload
    public init<Label: StringProtocol>(_ payload: String, label: Label) {
        self.init(payload, label: Text(label))
    }

    /// Creates the code of `payload`, labelled by a `Text`.
    ///
    /// - Parameters:
    ///   - payload: What the code holds.
    ///   - label: What the code is, for VoiceOver.
    public init(_ payload: String, label: Text) {
        self.payload = payload
        self.label = label
    }

    @State private var drawing: QRCodeDrawing?
    @Environment(\.qrCodeCopyable) private var isCopyable
    @Environment(\.pasteboard) private var pasteboard
    @EnvironmentLog private var log

    /// The code.
    public var body: some View {
        let outcome = drawing?.payload == payload ? drawing?.outcome : nil
        QRCodeTile(outcome: outcome)
            .viewAccessibility(Self.accessibility(label: label, outcome: outcome, isCopyable: isCopyable)) {
                Self.perform($0, payload: payload, pasteboard: pasteboard, events: QRCodeEvents(log: log))
            }
            .task(id: payload) {
                await QRCodeDrawer(log: log).draw(payload, into: $drawing)
            }
    }

    /// What VoiceOver reads: the app's label, as an image, and "Couldn't load" after it when the code can't be drawn;
    /// and, where it `isCopyable`, the action that copies what the code holds, for someone who can't scan it.
    static func accessibility(label: Text, outcome: QRCodeOutcome?, isCopyable: Bool) -> ViewAccessibility {
        let failed: ViewAccessibility.Words? = switch outcome {
        case .tooLong?, .failed?: ImagePlaceholder.Reason.failed.spokenState
        case .modules?, nil: nil
        }
        var accessibility = ViewAccessibility.reading(.given(label), value: failed, traits: .isImage)
        accessibility.actions = isCopyable ? [.init(.kit(copy), runs: QRCodeAction.copy)] : []
        return accessibility
    }

    /// Does what `action` asks of the code holding `payload`: copying puts it on `pasteboard`, and writes to `events`
    /// that someone copied the code.
    @MainActor
    static func perform(_ action: QRCodeAction, payload: String, pasteboard: Pasteboard, events: QRCodeEvents) {
        switch action {
        case .copy:
            events.copied()
            pasteboard.copy(payload)
        }
    }

    /// The name of the action that copies what the code holds.
    static var copy: LocalizedStringResource {
        LocalizedStringResource(
            "Copy",
            bundle: #bundle,
            comment: """
                The name of an accessibility action on a QR code, offered by VoiceOver and Voice Control: it copies \
                what the code holds, such as a link, so it can be pasted instead of scanned.
                """
        )
    }
}

/// What a code's accessibility actions do.
enum QRCodeAction: Hashable, Sendable {
    /// Puts what the code holds on the pasteboard.
    case copy
}

/// A code's tile: its modules on the light tile, a placeholder when it can't be drawn, or the bare tile while it's
/// being drawn.
struct QRCodeTile: View {
    /// How drawing the code went; nil while it's being drawn.
    let outcome: QRCodeOutcome?

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let colors = QRCodeColors(theme)
        let shape = QRCodeTileShape(radius: theme.corners.medium, quietZoneShare: outcome?.quietZoneShare)
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                switch outcome {
                case .modules(let image)?:
                    Image(decorative: image, scale: 1)
                        .renderingMode(.template)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(Color(colors.modules))
                case .tooLong?, .failed?:
                    ImagePlaceholder(.failed)
                case nil:
                    EmptyView()
                }
            }
            .background(Color(colors.tile), in: shape)
            .clipShape(shape)
    }
}

/// A code tile's outline: a square with the theme's continuous corners, rounded less where they would cut past the
/// quiet zone into the code, as they would on a dense code in a small square.
struct QRCodeTileShape: Shape {
    /// How deep a rounded corner cuts in along the diagonal, as a share of its radius: 1 − 1/√2, about 0.293, for a
    /// circular corner and a little less for a continuous one, rounded up.
    static let cornerDepthToRadius: CGFloat = 0.3

    /// The theme's radius for the tile.
    let radius: CGFloat
    /// How much of the tile's side the quiet zone around the code takes; nil when there's no code to keep clear of.
    let quietZoneShare: CGFloat?

    /// The radius in a square `side` points wide: the theme's, or less, so a corner's cut never reaches the code.
    nonisolated func radius(side: CGFloat) -> CGFloat {
        guard let quietZoneShare else { return radius }
        return max(min(radius, side * quietZoneShare / Self.cornerDepthToRadius), 0)
    }

    nonisolated func path(in rect: CGRect) -> Path {
        RoundedRectangle(cornerRadius: radius(side: min(rect.width, rect.height)), style: .continuous).path(in: rect)
    }
}

/// How a code view draws its string: away from the main thread, once for each string, and only while that string is
/// still the one to show.
@MainActor
struct QRCodeDrawer {
    /// Draws the code of a string.
    typealias Draw = @Sendable (String) async -> QRCodeOutcome

    private let events: QRCodeEvents
    private let draw: Draw

    /// A drawer that writes to `log` and draws with `draw`: Core Image, away from the main thread, by default.
    init(log: Log, draw: @escaping Draw = { await QRCodeRendering.outcome(for: $0) }) {
        events = QRCodeEvents(log: log)
        self.draw = draw
    }

    /// Draws `payload` into `drawing`, and logs how it went, unless `drawing` already holds it.
    ///
    /// The view's task for a string is cancelled when the string changes, but Core Image doesn't stop when its task is
    /// cancelled: a drawing that finishes after that is dropped, written neither to the log nor over the newer
    /// string's drawing.
    func draw(_ payload: String, into drawing: Binding<QRCodeDrawing?>) async {
        guard drawing.wrappedValue?.payload != payload else { return }
        let outcome = await draw(payload)
        guard !Task.isCancelled else { return }
        events.drawn(outcome)
        drawing.wrappedValue = QRCodeDrawing(payload: payload, outcome: outcome)
    }
}

/// A code drawn from one string: what it held, and how drawing it went.
struct QRCodeDrawing: Sendable {
    /// The string drawn.
    let payload: String
    /// How drawing it went.
    let outcome: QRCodeOutcome
}

/// How drawing a code went.
enum QRCodeOutcome: Sendable {
    /// The code's modules: opaque where a module is dark, clear elsewhere, inside a clear quiet zone.
    case modules(CGImage)
    /// The string is longer than a QR code holds.
    case tooLong
    /// Core Image drew nothing, though the string fits.
    case failed

    /// How much of the drawn square the quiet zone takes on each side; nil when no code was drawn.
    var quietZoneShare: CGFloat? {
        guard case .modules(let image) = self, image.width > 0 else { return nil }
        return QRCodeRendering.quietZoneModules / CGFloat(image.width)
    }
}

/// How a string becomes a QR code's modules, with Core Image.
enum QRCodeRendering {
    /// The most bytes a QR code holds at medium error correction, version 40 in byte mode.
    static let maximumBytes = 2_331
    /// The modules of clear space the code gets around it, past any Core Image leaves: readers need four to find it.
    static let quietZoneModules: CGFloat = 4

    /// Whether `payload` is longer, in UTF-8 bytes, than a QR code holds.
    static func isTooLong(_ payload: String) -> Bool {
        payload.utf8.count > maximumBytes
    }

    /// `payload`'s code, drawn away from the main actor.
    @concurrent
    static func outcome(for payload: String) async -> QRCodeOutcome {
        draw(payload)
    }

    /// `payload`'s code: its modules at one pixel each, with the quiet zone around them; or why there are none.
    static func draw(_ payload: String) -> QRCodeOutcome {
        guard !isTooLong(payload) else { return .tooLong }
        let generator = CIFilter.qrCodeGenerator()
        generator.message = Data(payload.utf8)
        generator.correctionLevel = "M"
        guard let modules = generator.outputImage else { return .failed }
        let invert = CIFilter.colorInvert()
        invert.inputImage = modules
        let mask = CIFilter.maskToAlpha()
        mask.inputImage = invert.outputImage
        guard let masked = mask.outputImage else { return .failed }
        let extent = masked.extent.insetBy(dx: -quietZoneModules, dy: -quietZoneModules)
        let padded = masked.composited(over: CIImage(color: .clear).cropped(to: extent))
        guard let image = CIContext(options: [.cacheIntermediates: false]).createCGImage(padded, from: extent) else {
            return .failed
        }
        return .modules(image)
    }
}

/// A code's colours: the light appearance's text on its surface, whatever the appearance it's shown in, at the
/// contrast the theme reads with there. From any palette: the view draws the `SRGBColor`s, and the tests check them.
struct QRCodeColors<Value> {
    /// The dark modules: the palette's text.
    let modules: Value
    /// The light tile behind them: the palette's surface.
    let tile: Value

    /// The colours in `palette`, the light appearance's.
    init(lightPalette palette: Palette<Value>) {
        modules = palette.primaryText
        tile = palette.surface
    }
}

extension QRCodeColors where Value == SRGBColor {
    /// The colours in `theme`: its light palette at the contrast the theme reads with.
    init(_ theme: ResolvedTheme) {
        self.init(lightPalette: theme.palette(for: .light))
    }
}

/// What a QR code writes to the log, under "ui.qr-code": how drawing went, never what the code holds or its length.
struct QRCodeEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.qr-code"

    /// Events written to `log`, under the code's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// Someone copied what the code holds, through its accessibility action.
    func copied() {
        log.info("copied")
    }

    /// The code was drawn with `outcome`.
    func drawn(_ outcome: QRCodeOutcome) {
        switch outcome {
        case .modules:
            log.debug("drawn")
        case .tooLong:
            log.warning("tooLong")
        case .failed:
            log.error("drawFailed")
        }
    }
}

#Preview("QR code") {
    ThemesPreview {
        QRCodeImage("https://example.com/invite/abc123", label: String("Your code"))
            .frame(width: 120)
        QRCodeImage(String(repeating: "x", count: 2_331), label: String("Dense"))
            .frame(width: 120)
        QRCodeImage(String(repeating: "x", count: 3_000), label: String("Too long"))
            .frame(width: 120)
    }
}
