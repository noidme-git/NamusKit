import SwiftUI

/// The four corners of a rounded rectangle, over the app's camera view: where to aim, fixed in the middle, or around
/// what the camera found, where the app places it.
///
/// It fills the frame it's given, so the app sizes and places it: centred while aiming, over each area its detection
/// found, and chosen, with heavier lines, for the one picked. Its corners take the theme's large radius, and its
/// lines the theme's emphasized edge, twice that when chosen. They're a light ink with a dark edge from the theme's
/// palettes, so they show on light and dark pictures alike. Taps pass through to the camera view below.
///
/// ```swift
/// ViewfinderFrame(cornerLength: 24)
///     .frame(width: 240, height: 160)
/// ```
///
/// VoiceOver skips it, and it writes nothing to the log: the view around it, such as the app's hint, says what's
/// happening. It never moves by itself; a change of place or weight is the app's, at once.
///
/// - Made of: the corners of a rounded rectangle, stroked as wide as the theme's emphasized edge, in the ink the kit
///   draws over pictures.
/// - Used by: ``ScanOverlay``, and an app's own camera views, such as one reading a barcode or picking out things in
///   the picture.
public struct ViewfinderFrame: View {
    private let isChosen: Bool
    private let cornerLength: CGFloat?

    /// Creates the corners of a viewfinder.
    ///
    /// - Parameters:
    ///   - isChosen: Whether it outlines the one found area that's been picked, drawn heavier; false by default.
    ///   - cornerLength: How far each corner reaches along its sides, in points, at most a third of the shorter side,
    ///     so the corners never meet; a quarter of the shorter side by default.
    public init(isChosen: Bool = false, cornerLength: CGFloat? = nil) {
        self.isChosen = isChosen
        self.cornerLength = cornerLength
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    /// The corners.
    public var body: some View {
        let ink = MediaInkLook(theme)
        let edge = theme.borders.emphasized.points(displayScale: displayScale)
        ViewfinderCorners(cornerLength: cornerLength, radius: theme.corners.large)
            .strokeBorder(
                Color(ink.ink),
                style: StrokeStyle(
                    lineWidth: ViewfinderFrameLook.lineWidth(edge: edge, isChosen: isChosen),
                    lineCap: .round,
                    lineJoin: .round
                )
            )
            .shadow(color: Color(ink.edge), radius: ink.edgeRadius)
            .allowsHitTesting(false)
            .viewAccessibility(Self.accessibility)
    }

    /// What VoiceOver hears of it: nothing, since the view around it says what's happening.
    nonisolated static let accessibility = ViewAccessibility.hidden
}

/// A viewfinder's lines. Their colours are the ink the kit draws over pictures, ``MediaInkLook``.
enum ViewfinderFrameLook {
    /// The width of the lines, from the theme's emphasized `edge` in points: twice that for the chosen one.
    static func lineWidth(edge: CGFloat, isChosen: Bool) -> CGFloat {
        isChosen ? edge * 2 : edge
    }
}

/// The four corners of a rounded rectangle: from each corner, a line `cornerLength` along each side, round the corner
/// at `radius`. Inset, the corners stay inside the frame when stroked along their border.
private struct ViewfinderCorners: InsettableShape {
    let cornerLength: CGFloat?
    let radius: CGFloat
    var inset: CGFloat = 0

    nonisolated func path(in rect: CGRect) -> Path {
        let frame = rect.insetBy(dx: inset, dy: inset)
        guard frame.width > 0, frame.height > 0 else { return Path() }
        let shorter = min(frame.width, frame.height)
        let length = min(cornerLength ?? shorter / 4, shorter / 3)
        let round = min(max(radius - inset, 0), length)
        var path = Path()
        // Each corner, and which way its sides run from it: along one side towards it, round it, and along the other
        // side away from it.
        let corners: [(corner: CGPoint, inwards: CGSize)] = [
            (CGPoint(x: frame.minX, y: frame.minY), CGSize(width: 1, height: 1)),
            (CGPoint(x: frame.maxX, y: frame.minY), CGSize(width: -1, height: 1)),
            (CGPoint(x: frame.maxX, y: frame.maxY), CGSize(width: -1, height: -1)),
            (CGPoint(x: frame.minX, y: frame.maxY), CGSize(width: 1, height: -1))
        ]
        for (corner, inwards) in corners {
            let end = CGPoint(x: corner.x + inwards.width * length, y: corner.y)
            path.move(to: CGPoint(x: corner.x, y: corner.y + inwards.height * length))
            path.addArc(tangent1End: corner, tangent2End: end, radius: round)
            path.addLine(to: end)
        }
        return path
    }

    nonisolated func inset(by amount: CGFloat) -> ViewfinderCorners {
        var corners = self
        corners.inset += amount
        return corners
    }
}

#Preview {
    ThemesPreview {
        MediaBackdrop {
            HStack(spacing: 24) {
                ViewfinderFrame()
                    .frame(width: 120, height: 120)
                ViewfinderFrame(isChosen: true, cornerLength: 16)
                    .frame(width: 96, height: 64)
            }
            .padding(24)
        }
    }
}
