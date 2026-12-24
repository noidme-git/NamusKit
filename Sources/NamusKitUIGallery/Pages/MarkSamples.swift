import NamusKitUI
import SwiftUI

/// The samples of the marks, placeholders and card surface button.
enum MarkSample: String, CaseIterable {
    case ratingSymbol
    case ratingSymbolInput
    case indicatorDot
    case selectionMarkSingle
    case selectionMarkMultiple
    case verificationBadge
    case verificationBadgeCaptioned
    case stepMarker
    case stepMarkerPlain
    case stepConnector
    case stepConnectorVertical
    case viewfinderFrame
    case viewfinderFrameChosen
    case swipeStamp
    case imagePlaceholder
    case skeletonBlock
    case skeleton
    case cardSurfaceButton
    case cardSurfaceButtonDisabled
}

/// One of the marks' samples, drawn with the theme above it.
struct MarkSampleView: View {
    let sample: MarkSample

    @Environment(\.theme) private var theme

    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    private static let name = "Ada Lovelace"
    private static let checked = "Background checked"
    private static let like = "Like"
    private static let pass = "Pass"
    private static let thumbnailSide: CGFloat = 64
    private static let stepBarWidth: CGFloat = 280
    private static let timelineHeight: CGFloat = 160
    private static let viewfinderSide: CGFloat = 160
    private static let cornerLength: CGFloat = 16

    var body: some View {
        switch sample {
        case .ratingSymbol:
            HStack(spacing: theme.spacing.xxSmall) {
                ForEach(1...5, id: \.self) { position in
                    RatingSymbol(fill: RatingFill(position: position, rating: 3.5).share)
                }
            }
        case .ratingSymbolInput:
            HStack(spacing: theme.spacing.small) {
                RatingSymbol(fill: 1, size: .input)
                RatingSymbol(fill: 0, size: .input)
                RatingSymbol(fill: 1, systemImage: "heart", tone: .danger, size: .input)
            }
        case .indicatorDot:
            HStack(spacing: theme.spacing.small) {
                IndicatorDot()
                IndicatorDot(isActive: false)
                IndicatorDot(isActive: false)
                IndicatorDot(tone: .success, size: .small)
                IndicatorDot(tone: .danger, size: .large)
            }
        case .selectionMarkSingle:
            HStack(spacing: theme.spacing.medium) {
                SelectionMark(isSelected: true)
                SelectionMark(isSelected: false)
                SelectionMark(isSelected: true).disabled(true)
            }
        case .selectionMarkMultiple:
            HStack(spacing: theme.spacing.medium) {
                SelectionMark(isSelected: true, style: .multiple)
                SelectionMark(isSelected: false, style: .multiple)
                SelectionMark(.mixed, style: .multiple)
                SelectionMark(isSelected: false, style: .multiple).disabled(true)
            }
        case .verificationBadge:
            HStack(spacing: theme.spacing.small) {
                VerificationBadge(.identity)
                VerificationBadge(.photo)
                VerificationBadge(.phone)
                VerificationBadge(.email)
                VerificationBadge(.seller) {}
            }
        case .verificationBadgeCaptioned:
            VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
                VerificationBadge(.purchase, showsCaption: true)
                VerificationBadge(
                    .custom(id: "background", title: Text(verbatim: Self.checked), systemImage: "shield"),
                    showsCaption: true
                ) {}
            }
        case .stepMarker:
            HStack(spacing: theme.spacing.small) {
                StepMarker(status: .complete, number: 1)
                StepMarker(status: .current, number: 2)
                StepMarker(status: .upcoming, number: 3)
                StepMarker(status: .failed, number: 4)
            }
        case .stepMarkerPlain:
            HStack(spacing: theme.spacing.small) {
                StepMarker(status: .complete)
                StepMarker(status: .current)
                StepMarker(status: .upcoming)
                StepMarker(status: .failed)
            }
        case .stepConnector:
            HStack(spacing: 0) {
                StepMarker(status: .complete, number: 1)
                StepConnector(leadingTo: .current)
                StepMarker(status: .current, number: 2)
                StepConnector(leadingTo: .upcoming)
                StepMarker(status: .upcoming, number: 3)
                StepConnector(leadingTo: .failed)
                StepMarker(status: .failed, number: 4)
            }
            .frame(width: Self.stepBarWidth)
        case .stepConnectorVertical:
            VStack(spacing: 0) {
                StepMarker(status: .complete)
                StepConnector(leadingTo: .current, axis: .vertical)
                StepMarker(status: .current)
                StepConnector(leadingTo: .upcoming, axis: .vertical)
                StepMarker(status: .upcoming)
            }
            .frame(height: Self.timelineHeight)
        case .viewfinderFrame:
            MediaBackdrop {
                ViewfinderFrame()
                    .frame(width: Self.viewfinderSide, height: Self.viewfinderSide)
            }
        case .viewfinderFrameChosen:
            MediaBackdrop {
                HStack(spacing: theme.spacing.large) {
                    ViewfinderFrame(cornerLength: Self.cornerLength)
                        .frame(width: Self.thumbnailSide * 1.5, height: Self.thumbnailSide)
                    ViewfinderFrame(isChosen: true, cornerLength: Self.cornerLength)
                        .frame(width: Self.thumbnailSide * 1.5, height: Self.thumbnailSide)
                }
            }
        case .swipeStamp:
            MediaBackdrop {
                HStack(spacing: theme.spacing.medium) {
                    SwipeStamp(Self.like, tone: .success, progress: 1)
                    SwipeStamp(Self.pass, tone: .danger, progress: 0.6)
                }
            }
        case .imagePlaceholder:
            HStack(spacing: theme.spacing.small) {
                ForEach(ImagePlaceholder.Reason.allCases, id: \.self) { reason in
                    ImagePlaceholder(reason)
                        .frame(width: Self.thumbnailSide, height: Self.thumbnailSide)
                }
            }
        case .skeletonBlock:
            HStack(spacing: theme.spacing.small) {
                SkeletonBlock(.circle, width: Self.thumbnailSide / 2)
                SkeletonBlock(.rectangle, width: Self.thumbnailSide)
                SkeletonBlock(.capsule, width: Self.thumbnailSide)
            }
        case .skeleton:
            HStack(spacing: theme.spacing.medium) {
                SkeletonBlock(.circle, width: Self.thumbnailSide / 2)
                VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
                    Text(verbatim: Self.name)
                    Text(verbatim: "Online")
                }
            }
            .skeleton(true)
        case .cardSurfaceButton:
            Button { } label: {
                VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
                    Text(verbatim: "Linen shirt").textStyle(.headline)
                    Text(verbatim: "In stock")
                }
                .padding(theme.spacing.large)
            }
            .buttonStyle(.cardSurface)
        case .cardSurfaceButtonDisabled:
            Button { } label: {
                Text(verbatim: "Sold out")
                    .padding(theme.spacing.large)
            }
            .buttonStyle(.cardSurface)
            .disabled(true)
        }
    }
}
