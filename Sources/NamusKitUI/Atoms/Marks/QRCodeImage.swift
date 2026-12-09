import CoreImage
import CoreImage.CIFilterBuiltins
import NamusKitCore
import SwiftUI

/// A QR code of a string the app gives, crisp at any size, with dark modules on a light tile in every theme and
/// appearance, so a camera can read it in the dark too.
///
/// The code fills the square it's given, with the quiet zone readers need around it, and its tile takes the theme's
/// medium corners. It's drawn from the string once, away from the main thread, and again only when the string
/// changes. A string too long for a QR code, more than 2,331 bytes, shows a placeholder instead.
///
/// ```swift
/// QRCodeImage(inviteLink.absoluteString, label: Text("Your code"))
///     .frame(width: 240)
/// ```
///
/// - States: drawn; too long, a placeholder; and briefly empty while it's first drawn.
/// - VoiceOver reads the app's label as an image, such as "Your code", and "Couldn't load" after it when the string is
///   too long. It never reads what the code holds.
///
/// Don't put a secret in a code people show in public. It writes to the log under "ui.qr-code": at debug when it's
/// drawn, a warning when the string is too long and an error when drawing fails, each once for each string, and never
/// the string or its length.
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
    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The code.
    public var body: some View {
        let colors = QRCodeColors(theme)
        let outcome = drawing?.payload == payload ? drawing?.outcome : nil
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
                        .foregroundStyle(colors.modules)
                case .tooLong?, .failed?:
                    ImagePlaceholder(.failed)
                case nil:
                    EmptyView()
                }
            }
            .background(colors.tile, in: SurfaceShape.roundedRectangle(radius: theme.corners.medium))
            .clipShape(SurfaceShape.roundedRectangle(radius: theme.corners.medium))
            .accessibilityReading(Self.reading(label: label, outcome: outcome))
            .task(id: payload) {
                guard drawing?.payload != payload else { return }
                let payload = payload
                let outcome = await QRCodeRendering.outcome(for: payload)
                QRCodeEvents(log: log).drawn(outcome)
                drawing = QRCodeDrawing(payload: payload, outcome: outcome)
            }
    }

    /// What VoiceOver reads: the app's label, as an image, and "Couldn't load" after it when the code can't be drawn.
    static func reading(label: Text, outcome: QRCodeOutcome?) -> AccessibilityReading {
        let failed: AccessibilityReading.Words? = switch outcome {
        case .tooLong?, .failed?: ImagePlaceholder.Reason.failed.spokenState.map { .given($0) }
        case .modules?, nil: nil
        }
        return AccessibilityReading(label: .given(label), value: failed, traits: .isImage)
    }
}

/// A code drawn from one string: what it held, and how drawing it went.
struct QRCodeDrawing {
    /// The string drawn.
    let payload: String
    /// How drawing it went.
    let outcome: QRCodeOutcome
}

/// How drawing a code went.
enum QRCodeOutcome {
    /// The code's modules: opaque where a module is dark, clear elsewhere, inside a clear quiet zone.
    case modules(CGImage)
    /// The string is longer than a QR code holds.
    case tooLong
    /// Core Image drew nothing, though the string fits.
    case failed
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
/// contrast the theme reads with there.
struct QRCodeColors {
    /// The dark modules.
    let modules: Color
    /// The light tile behind them.
    let tile: Color

    /// The colours in `theme`.
    init(_ theme: ResolvedTheme) {
        let palette = theme.theme.palette(for: Self.appearance(contrast: theme.settings.contrast))
        modules = Color(palette.primaryText)
        tile = Color(palette.surface)
    }

    /// The appearance a code is drawn in: light, at `contrast`.
    static func appearance(contrast: ColorSchemeContrast) -> Appearance {
        Appearance(colorScheme: .light, contrast: contrast)
    }
}

/// What a QR code writes to the log, under "ui.qr-code": how drawing went, never what the code holds or its length.
struct QRCodeEvents {
    private let log: Log

    /// Events written to `log`, under the code's category.
    init(log: Log) {
        self.log = log.component(.qrCode)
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
        QRCodeImage(String(repeating: "x", count: 3_000), label: String("Too long"))
            .frame(width: 120)
    }
}
