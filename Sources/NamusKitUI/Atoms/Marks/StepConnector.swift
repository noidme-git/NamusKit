import SwiftUI

/// The line between two ``StepMarker``s, drawn by the status of the step it leads to.
///
/// A line leading to a step the process has reached, complete or current, is solid in the accent's colour; one
/// leading to a step that failed is solid in danger's; one leading to an upcoming step is dashed in the palette's icon
/// colour, so a reached path shows by its shape as well as its colour. All three read on every surface. The line is as
/// wide as the theme's emphasized edge, and stretches along its axis to fill the space it's given.
///
/// ```swift
/// HStack(spacing: 0) {
///     StepMarker(status: .complete, number: 1)
///     StepConnector(leadingTo: .current)
///     StepMarker(status: .current, number: 2)
///     StepConnector(leadingTo: .upcoming)
///     StepMarker(status: .upcoming, number: 3)
/// }
/// ```
///
/// VoiceOver skips it, and it writes nothing to the log: the markers and the view that lays them out carry the steps.
///
/// Don't use it to divide unrelated content: that's a ``Separator``.
///
/// - Made of: a line as wide as the theme's emphasized edge, in the palette's colours.
/// - Used by: ``StepProgress``, ``StatusTimeline``, and an app's step bars and timelines, between ``StepMarker``s.
public struct StepConnector: View {
    private let status: ProgressStep.Status
    private let axis: Axis

    /// Creates a connector.
    ///
    /// - Parameters:
    ///   - status: The status of the step the line leads to.
    ///   - axis: The direction of the line: horizontal in a step bar, vertical in a timeline.
    public init(leadingTo status: ProgressStep.Status, axis: Axis = .horizontal) {
        self.status = status
        self.axis = axis
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    /// The line.
    public var body: some View {
        let look = StepConnectorLook(leadingTo: status, in: theme.palette)
        let width = theme.borders.emphasized.points(displayScale: displayScale)
        let isHorizontal = axis == .horizontal
        StepLine(axis: axis)
            .stroke(look.color, style: look.stroke(width: width))
            .frame(width: isHorizontal ? nil : width, height: isHorizontal ? width : nil)
            .frame(maxWidth: isHorizontal ? .infinity : nil, maxHeight: isHorizontal ? nil : .infinity)
            .viewAccessibility(Self.accessibility)
    }

    /// What VoiceOver hears of it: nothing, since the markers and the view that lays them out read the steps.
    nonisolated static let accessibility = ViewAccessibility.hidden
}

/// What a step connector draws, from any palette: the view reads it from a `Palette<Color>`, and the tests check it
/// on a `Palette<SRGBColor>`.
struct StepConnectorLook<Value> {
    /// The line's colour.
    let color: Value
    /// Whether the line is dashed: it leads to a step not reached yet.
    let isDashed: Bool

    /// The line leading to a step in `status`: the accent's text colour, solid, to a step reached; danger's, solid,
    /// to one that failed; the palette's icon colour, dashed, to one upcoming.
    init(leadingTo status: ProgressStep.Status, in palette: Palette<Value>) {
        switch status {
        case .current, .complete:
            color = palette.accent.text
            isDashed = false
        case .failed:
            color = palette.danger.text
            isDashed = false
        case .upcoming:
            color = palette.icon
            isDashed = true
        }
    }

    /// The line's stroke at `width` points wide: flat ends, so it meets its markers without running into them, and,
    /// when dashed, dashes and gaps twice its width.
    func stroke(width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .butt, dash: isDashed ? [width * 2, width * 2] : [])
    }
}

/// A straight line through the middle of its frame, along `axis`.
private struct StepLine: Shape {
    let axis: Axis

    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        switch axis {
        case .horizontal:
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        case .vertical:
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        }
        return path
    }
}

#Preview("Step connector") {
    ThemesPreview {
        VStack {
            StepConnector(leadingTo: .complete)
            StepConnector(leadingTo: .failed)
            StepConnector(leadingTo: .upcoming)
        }
        .frame(width: 96)
        StepConnector(leadingTo: .current, axis: .vertical)
            .frame(height: 64)
        StepConnector(leadingTo: .upcoming, axis: .vertical)
            .frame(height: 64)
    }
}
