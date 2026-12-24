import Foundation
import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension LogCoverageTests {
    // MARK: - What batch P2b's samples write, as ``duty(of:)`` asks

    /// What one of the measuring samples writes.
    static func measureDuty(of sample: MeasureSample) -> Duty {
        switch sample {
        case .scaleIndicator, .scaleIndicatorEnds: .silent(.scaleIndicator)
        case .thresholdNote, .thresholdNoteReached: .writes(.thresholdNote)
        case .completenessCard, .completenessCardComplete: .writes(.completenessCard)
        case .dataTable, .dataTableUnits: .writes(.dataTable)
        case .comparisonTable: .writes(.dataTable)
        }
    }

    /// What one of the sharing samples writes.
    static func shareDuty(of sample: ShareSample) -> Duty {
        switch sample {
        case .placeRow, .placeRowCurrentLocation: .writes(.placeRow)
        case .sharedContactCard, .sharedContactCardKnown, .sharedContactCardYou: .writes(.sharedContactCard)
        case .securityCodeCard, .securityCodeCardVerified, .securityCodeCardChanged: .writes(.securityCodeCard)
        case .fileCard, .fileCardOnDevice: .writes(.fileCard)
        case .pollCard, .pollCardResults, .pollCardInBubble: .writes(.pollCard)
        case .locationCard, .locationCardLive, .locationCardCourier: .writes(.locationCard)
        }
    }

    /// What one of the media samples writes.
    static func mediaDuty(of sample: MediaSample) -> Duty { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .shutterButton, .shutterButtonRecording, .shutterButtonDisabled: .writes(.shutterButton)
        case .carousel, .carouselSegments, .carouselAutoAdvance: .writes(.carousel)
        case .mediaThumbnail, .mediaThumbnailVideo, .mediaThumbnailMoving, .mediaThumbnailViewOnce,
             .mediaThumbnailOpened:
            .writes(.mediaThumbnail)
        case .mediaControls, .mediaControlsFailed: .writes(.mediaControls)
        case .zoomableImage: .writes(.zoomableImage)
        case .productGallery: .writes(.productGallery)
        case .turntable: .writes(.turntable)
        case .mediaViewer, .mediaViewerViewOnce: .writes(.mediaViewer)
        case .mediaMosaic, .mediaMosaicThree: .writes(.mediaMosaic)
        case .mediaGrid, .mediaGridSelecting: .writes(.mediaGrid)
        case .thumbnailStrip: .writes(.thumbnailStrip)
        case .captureControls, .captureControlsRecording: .writes(.captureControls)
        case .storyViewer: .writes(.storyViewer)
        case .scanOverlay, .scanOverlayFound, .scanOverlayNotFound: .writes(.scanOverlay)
        }
    }

    /// What one of the settings samples writes.
    static func settingDuty(of sample: SettingSample) -> Duty {
        switch sample {
        case .themePicker, .themePickerDark: .writes(.themePicker)
        case .themePickerSurfaces: .writes(.themePicker)
        }
    }

    // MARK: - Driving batch P2b's components, as ``drive(_:into:)`` asks

    /// A no-op announcer, so the drives below announce nothing on the machine that runs them.
    private static let quiet = Announcer { _ in }

    /// Draws a ``ThresholdNote`` below its threshold, then reached, then below again, and returns what it writes.
    static func driveThresholdNote(_ log: Log) -> [Written] {
        func note(_ progress: Double) -> some View {
            ThresholdNote(Text(verbatim: appText), progress: progress)
                .environment(\.announcer, quiet)
                .log(log)
        }
        let stage = Stage(note(0.4))
        stage.show(note(0.9))
        stage.show(note(1))
        stage.show(note(1.2))
        stage.show(note(0.5))
        return [
            Written(.debug, "reached"),
            Written(.debug, "belowAgain")
        ]
    }

    /// Draws a ``CompletenessCard`` through its quarters to complete, then takes it away, and taps its next step
    /// through the seam its button calls, and returns what it writes.
    static func driveCompletenessCard(_ log: Log) -> [Written] {
        func card(_ value: Double, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                CompletenessCard(value: value, nextStep: Text(verbatim: appText)) {}
            }
            .environment(\.announcer, quiet)
            .log(log)
        }
        let stage = Stage(card(0.3))
        stage.show(card(0.6))
        stage.show(card(0.7))
        stage.show(card(1))
        stage.show(card(1, isShown: false))
        CompletenessCardLook.tapNextStep(events: CompletenessCardEvents(log: log)) {}
        return [
            Written(.debug, "shown quarter=1"),
            Written(.debug, "changed quarter=2"),
            Written(.debug, "changed quarter=4"),
            Written(.debug, "disappeared"),
            Written(.info, "nextStepTapped")
        ]
    }

    /// Draws a ``DataTable`` whose rows the app adds to, then takes it away, then taps a row, changes the unit and
    /// removes a column through the seams its views call, and returns what it writes.
    static func driveDataTable(_ log: Log) -> [Written] {
        // The units' identities are the app's words too: the log writes a unit by its index.
        let units = (0..<2).map { index in
            DataTable.UnitOption(id: "\(appText)\(index)", title: Text(verbatim: appText))
        }
        func table(rows: Int, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                DataTable(
                    columns: (0..<3).map { index in
                        DataTable.Column(id: "\(appText)\(index)", title: Text(verbatim: appText))
                    },
                    rows: (0..<rows).map { index in
                        DataTable.Row(id: "\(appText)\(index)", header: Text(verbatim: appText), cells: [
                            Text(verbatim: appText), nil
                        ])
                    },
                    units: units,
                    unit: .constant(units[0].id)
                ) { _ in }
            }
            .log(log)
        }
        let stage = Stage(table(rows: 2))
        stage.show(table(rows: 3))
        stage.show(table(rows: 3, isShown: false))
        let events = DataTableEvents(log: log)
        DataTableLook.tapRow(1, events: events) { _ in }
        let unit = HeldValue(units[0].id)
        DataTableLook.unitBinding(unit.binding, units: units, events: events).wrappedValue = units[1].id
        DataTableLook.removeColumn(2, events: events) { _ in }
        return [
            Written(.debug, "shown rows=2 columns=3"),
            Written(.debug, "changed rows=3 columns=3"),
            Written(.debug, "disappeared"),
            Written(.info, "rowTapped index=1"),
            Written(.info, "unitChanged index=1"),
            Written(.info, "columnRemoved index=2")
        ]
    }

    /// Draws a ``PlaceRow``, which writes nothing, then chooses it through the seam its button calls, and returns what
    /// it writes.
    static func drivePlaceRow(_ log: Log) -> [Written] {
        let place = PlaceRow(
            Text(verbatim: appText),
            address: Text(verbatim: appText),
            distance: Measurement(value: 1.2, unit: .kilometers),
            index: 2,
            isChosen: true
        ) {}
        _ = Stage(place.log(log))
        PlaceRowLook.choose(index: 2, events: PlaceRowEvents(log: log)) {}
        return [Written(.info, "chosen index=2")]
    }

    /// Draws a ``SharedContactCard``, which writes nothing, then opens it and taps each action through the seams its
    /// buttons call, and returns what it writes.
    static func driveSharedContactCard(_ log: Log) -> [Written] {
        _ = Stage(
            SharedContactCard(appText, subtitle: Text(verbatim: appText), relation: .unknown) {} onAction: { _ in }
                .log(log)
        )
        let events = SharedContactCardEvents(log: log)
        SharedContactCardLook.open(events: events) {}
        SharedContactCardLook.tap(.message, events: events) { _ in }
        SharedContactCardLook.tap(.add, events: events) { _ in }
        return [
            Written(.info, "opened"),
            Written(.info, "actionTapped kind=message"),
            Written(.info, "actionTapped kind=add")
        ]
    }

    /// Draws an album of six, then opens its third item through the seam its tiles call, and returns what it writes.
    static func driveMediaMosaic(_ log: Log) -> [Written] {
        let open: (Int) -> Void = { _ in }
        _ = Stage(MediaMosaic(MediaSampleView.album(6), onOpen: open).frame(width: 240).log(log))
        MediaMosaicLook.open(2, events: MediaMosaicEvents(log: log), onOpen: open)
        return [Written(.info, "opened index=2")]
    }

    /// Draws one's own live location, then opens it and stops sharing through the seams they call, and returns what it
    /// writes.
    static func driveLocationCard(_ log: Log) -> [Written] {
        let place = PlaceSummary(id: appText, name: Text(verbatim: appText), address: Text(verbatim: appText))
        let live = LocationCard.Sharing.live(until: .now.addingTimeInterval(60 * 60), updated: .now)
        _ = Stage(LocationCard(place, sharing: live, onOpen: {}, onStop: {}).log(log))
        let events = LocationCardEvents(log: log)
        LocationCardLook.open(events: events) {}
        LocationCardLook.stop(events: events) {}
        return [
            Written(.debug, "appeared phase=live"),
            Written(.info, "opened"),
            Written(.info, "stopTapped")
        ]
    }

    /// Draws a poll with its results, then votes, takes a vote back and opens View votes through the seams they call,
    /// and returns what it writes.
    static func drivePollCard(_ log: Log) -> [Written] {
        let options = ShareSampleView.pollOptions(hasResults: true)
        let vote: (PollOption.ID) -> Void = { _ in }
        _ = Stage(PollCard(Text(verbatim: appText), options: options, total: 4, onVote: vote).log(log))
        let events = PollCardEvents(log: log)
        PollCardLook.tap(options[1], index: 1, events: events, onVote: vote)
        PollCardLook.tap(options[0], index: 0, events: events, onVote: vote)
        PollCardLook.viewVotes(events: events) {}
        return [
            Written(.debug, "results shown=true"),
            Written(.info, "voted index=1"),
            Written(.info, "unvoted index=0"),
            Written(.info, "viewVotesTapped")
        ]
    }

    /// Draws a ``FileCard`` waiting to download, then opens it through the seam its tap calls, and returns what it
    /// writes.
    static func driveFileCard(_ log: Log) -> [Written] {
        _ = Stage(
            FileCard(appText, detail: Text(verbatim: appText), transfer: .notStarted(byteCount: 1), onOpen: {})
                .log(log)
        )
        FileCardLook.open(events: FileCardEvents(log: log)) {}
        return [Written(.info, "opened")]
    }

    /// Draws a ``SecurityCodeCard`` whose code has changed, then verified, then changed again, then takes it away, and
    /// scans, copies and marks it verified through the seams its buttons call, and returns what it writes.
    static func driveSecurityCodeCard(_ log: Log) -> [Written] {
        func card(_ status: SecurityCodeCard.Status, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                SecurityCodeCard(code: appText, payload: appText, status: status) {} onMarkVerified: {}
            }
            .environment(\.announcer, quiet)
            .log(log)
        }
        let stage = Stage(card(.changed))
        stage.show(card(.verified))
        stage.show(card(.changed))
        stage.show(card(.unverified))
        stage.show(card(.unverified, isShown: false))
        let events = SecurityCodeCardEvents(log: log)
        SecurityCodeCardLook.scan(events: events) {}
        SecurityCodeCardLook.copy(
            appText,
            to: Pasteboard { _ in },
            events: events,
            announcer: quiet,
            locale: Locale(identifier: "en_IN")
        )
        SecurityCodeCardLook.markVerified(events: events) {}
        return [
            Written(.warning, "changedShown"),
            Written(.warning, "changedShown"),
            Written(.info, "scanTapped"),
            Written(.info, "copied"),
            Written(.info, "markedVerified")
        ]
    }

    /// Draws a ``ShutterButton``, which writes nothing as it shows, then takes a photo, records a video from a hold
    /// and another from the named action, through the seam its touch and button call, then has the app stop a video
    /// through the seam its change of `isRecording` calls, and returns what it writes.
    static func driveShutterButton(_ log: Log) -> [Written] {
        _ = Stage(ShutterButton(isRecording: .constant(false)) {} onVideoStart: {} onVideoStop: {}.log(log))
        let isRecording = HeldValue(false)
        let events = ShutterButtonEvents(log: log)
        let steps: [(ShutterButtonGesture.Output, ActionSource)] = [
            (.photo, .gesture), (.videoStarted, .gesture), (.videoStopped, .gesture),
            (.videoStarted, .accessibilityAction), (.videoStopped, .accessibilityAction)
        ]
        for (output, source) in steps {
            ShutterButtonLook.perform(output, source: source, isRecording: isRecording.binding, events: events) { _ in }
        }
        ShutterButtonLook.recordingChanged(to: false, setByButton: nil, events: events)
        return [
            Written(.info, "photoTapped"),
            Written(.info, "videoStarted source=gesture"),
            Written(.info, "videoStopped"),
            Written(.info, "videoStarted source=accessibilityAction"),
            Written(.info, "videoStopped"),
            Written(.info, "videoStopped source=app")
        ]
    }

    /// Draws a ``ThemePicker``, whose samples of each family write nothing, then chooses a family and an appearance
    /// through the seams its buttons and picker call, and returns what it writes.
    static func driveThemePicker(_ log: Log) -> [Written] {
        _ = Stage(ThemePicker(selection: .constant(.glass), appearance: .constant(.system)).log(log))
        let events = ThemePickerEvents(log: log)
        let family = HeldValue(Theme.Family.glass)
        ThemePickerLook.choose(.highContrast, selection: family.binding, events: events)
        let appearance = HeldValue(ThemePicker.AppearanceMode.system)
        ThemePickerLook.appearanceBinding(appearance.binding, events: events).wrappedValue = .dark
        return [
            Written(.info, "chosen family=highContrast"),
            Written(.info, "appearanceChosen mode=dark")
        ]
    }
}
