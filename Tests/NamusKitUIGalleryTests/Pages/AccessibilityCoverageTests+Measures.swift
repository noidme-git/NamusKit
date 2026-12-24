import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from one of the measuring samples.
    static func measureReading(of sample: MeasureSample) -> Reading {
        switch sample {
        case .scaleIndicator:
            .element(ScaleIndicatorLook.accessibility(Text(verbatim: "Fit: slightly large")))
        case .scaleIndicatorEnds:
            .element(ScaleIndicatorLook.accessibility(Text(verbatim: "Spice: mild")))
        case .thresholdNote:
            .element(GaugeLook.accessibility(value: 0.7))
        case .thresholdNoteReached:
            .element(GaugeLook.accessibility(value: 1))
        case .completenessCard, .completenessCardComplete:
            // A group: the ring reads as a gauge, and the next step as a button by its words.
            .element(CompletenessCardLook.accessibility)
        case .dataTable:
            .element(DataTableLook.accessibility(rows: MeasureSampleView.rows.count))
        case .dataTableUnits:
            .control(
                name: DataTableLook.rowAccessibility(
                    MeasureSampleView.rows[0],
                    columns: MeasureSampleView.columns,
                    highlightedColumn: 1,
                    isHighlighted: false,
                    isTappable: true
                ),
                target: ButtonChromeLook.labelAccessibility
            )
        case .comparisonTable:
            .element(DataTableLook.accessibility(rows: MeasureSampleView.comparedAttributes.count))
        }
    }

    /// What VoiceOver gets from one of the sharing samples.
    static func shareReading(of sample: ShareSample) -> Reading {
        switch sample {
        case .placeRow:
            .control(
                name: PlaceRowLook.accessibility(name: ShareSampleView.placeName, isChosen: true),
                target: ButtonChromeLook.labelAccessibility
            )
        case .placeRowCurrentLocation:
            .control(
                name: PlaceRowLook.accessibility(name: ShareSampleView.hereName, isChosen: false),
                target: ButtonChromeLook.labelAccessibility
            )
        case .sharedContactCard:
            contact("Asha Rao", subtitle: Text(verbatim: SamplePhoneNumber.full), relation: .unknown)
        case .sharedContactCardKnown:
            contact("Ravi Kumar", subtitle: nil, relation: .known)
        case .sharedContactCardYou:
            contact("Ada Lovelace", subtitle: nil, relation: .you)
        case .securityCodeCard, .securityCodeCardVerified, .securityCodeCardChanged:
            // A group named Security code: the warning banner, the QR code, the code's groups, the mark, the buttons.
            .element(SecurityCodeCardLook.accessibility)
        case .fileCard, .fileCardOnDevice:
            // One button by the file's name, its line as the value; the download beside it is the overlay's own.
            .element(FileCardLook.accessibility(name: ShareSampleView.fileName, detail: ShareSampleView.fileDetail))
        case .pollCard, .pollCardResults, .pollCardInBubble:
            // A group named by the question; in it each option's own button, then View votes.
            .element(PollCardLook.accessibility(question: ShareSampleView.pollQuestion))
        case .locationCard, .locationCardLive, .locationCardCourier:
            // One button by the place's name, its address and where a live location or a courier stands as the
            // value; Stop sharing is a text button of its own.
            .element(
                LocationCardLook.accessibility(name: ShareSampleView.placeName, details: [ShareSampleView.placeAddress])
            )
        }
    }

    /// The media samples' picture, as a thumbnail reads it with no loader to load it.
    static var samplePicture: LoadedImageReading {
        LoadedImageReading(.loading, of: MediaSampleView.photo, hasLoader: false)
    }

    /// The words of a dated media sample's time, at the gallery's moment, with `status`, read in UTC.
    static func sampleTime(status: DeliveryStatus?) -> [Text] {
        TimestampLineLook.spokenWords(moment, status: status, flags: [], calendar: calendar, timeZone: utc)
    }

    // swiftlint:disable function_body_length
    /// What VoiceOver gets from one of the media samples.
    static func mediaReading( // swiftlint:disable:this cyclomatic_complexity function_body_length
        of sample: MediaSample
    ) -> Reading {
        switch sample {
        case .shutterButton:
            .control(
                name: ShutterButtonLook.accessibility(isRecording: false, isEnabled: true),
                target: ButtonChromeLook.labelAccessibility
            )
        case .shutterButtonDisabled:
            // Disabled, it offers no Record video.
            .control(
                name: ShutterButtonLook.accessibility(isRecording: false, isEnabled: false),
                target: ButtonChromeLook.labelAccessibility
            )
        case .shutterButtonRecording:
            .control(
                name: ShutterButtonLook.accessibility(isRecording: true, isEnabled: true),
                target: ButtonChromeLook.labelAccessibility
            )
        case .carousel, .carouselSegments:
            // The pages are a group named by the app's title; the indicator under them is read as its own.
            .element(CarouselLook.accessibility(title: Text(verbatim: "Photos")))
        case .carouselAutoAdvance:
            // The same group, its Pause button read first, before the pages that move.
            .element(CarouselLook.controlAccessibility)
        case .mediaThumbnail, .mediaThumbnailVideo, .mediaThumbnailMoving, .mediaThumbnailViewOnce,
             .mediaThumbnailOpened:
            thumbnailReading(of: sample)
        case .mediaControls, .mediaControlsFailed:
            // Its buttons are icon buttons, read by their names; the scrubber is one adjustable element, its position
            // and the length in words.
            .element(MediaControlsLook.positionAccessibility(position: .seconds(12), duration: .seconds(62)))
        case .zoomableImage:
            // One image, by its label and why it doesn't show yet, with its zoom as the value: adjustable, and Escape
            // closes it.
            .element(ZoomableImageLook.accessibility(zoom: .fit, canDismiss: true, picture: samplePicture))
        case .productGallery:
            // The pages are a group named Photos, as a carousel's; each small picture under them is its own button.
            .element(CarouselLook.accessibility(title: Text(KitWords.photos)))
        case .turntable:
            turntableReading
        case .mediaMosaic, .mediaMosaicThree:
            // A group named by the album, "6 photos and videos"; in it each tile's own button, then "2 more".
            .element(MediaMosaicLook.accessibility(MediaSampleView.album(sample == .mediaMosaic ? 6 : 3)))
        case .mediaViewer, .mediaViewerViewOnce:
            // One container, which VoiceOver's escape closes; its bars' buttons are read by their names, and its
            // pages are a group named Photos and videos.
            .element(MediaViewerLook.accessibility)
        case .mediaGrid:
            // Each heading a heading, then each tile a group whose thumbnail is its own button.
            .element(MediaGridLook.tileAccessibility(isSelecting: false, isSelected: false))
        case .mediaGridSelecting:
            // Each tile one button joining its thumbnail's words, selected while it's ticked.
            .element(MediaGridLook.tileAccessibility(isSelecting: true, isSelected: true))
        case .thumbnailStrip:
            // The title and count one heading, See all a button by its words, then each picture its own button, read
            // by its kind and its place among the four that open as pictures, the fifth under the count of the rest,
            // read as how many more; the samples have no loader, so each picture reads as still loading.
            .element(
                ThumbnailStripLook.accessibility(
                    GalleryItemReading(MediaSampleView.album(5)[0], stage: .loading, hasLoader: false),
                    at: 0,
                    of: 4,
                    isSelected: false
                )
            )
        case .captureControls, .captureControlsRecording:
            captureReading(isRecording: sample == .captureControlsRecording)
        case .storyViewer:
            // One container, which VoiceOver's escape closes: the item bars, the name and the time as one element,
            // Close, then the item, one element with Next and Previous among its actions, then the footer.
            .element(StoryViewerLook.accessibility)
        case .scanOverlay, .scanOverlayFound, .scanOverlayNotFound:
            scanReading(of: sample)
        }
    }
    // swiftlint:enable function_body_length

    /// What VoiceOver gets from a camera's controls: each part its own, in the order laid out, Close, the time recorded
    /// while a video records, Flash with its mode, the captures, then the shutter, read as a camera's, and Flip.
    private static func captureReading(isRecording: Bool) -> Reading {
        .control(
            name: ShutterButtonLook.accessibility(isRecording: isRecording, isEnabled: true),
            target: ButtonChromeLook.labelAccessibility
        )
    }

    /// What VoiceOver gets from one of the scan samples: one container of the app's hint, and of Try Again by its words
    /// once nothing was found; once found, each code found is a button by the app's name, the chosen one Selected. The
    /// frames and the dimming are skipped.
    static func scanReading(of sample: MediaSample) -> Reading {
        guard sample == .scanOverlayFound else { return .element(ScanOverlayLook.accessibility) }
        let chosen = MediaSampleView.codes[1]
        return .element(ScanOverlayLook.foundAccessibility(name: chosen.name, isChosen: true, index: 1))
    }

    /// What VoiceOver gets from one of the media thumbnail samples: one button, or once a view-once item is opened, an
    /// element, read by its kind and its picture, or its state, then the time and status where it has them.
    static func thumbnailReading(of sample: MediaSample) -> Reading {
        // The samples have no loader: the picture reads by its label alone.
        let video = GalleryItem.Kind.video(length: .seconds(42))
        let name: ViewAccessibility = switch sample {
        case .mediaThumbnailVideo:
            MediaThumbnailLook.accessibility(kind: video, picture: samplePicture, time: sampleTime(status: .read))
        case .mediaThumbnailMoving:
            MediaThumbnailLook.accessibility(kind: video, picture: samplePicture)
        case .mediaThumbnailViewOnce:
            MediaThumbnailLook.accessibility(kind: .photo, viewOnce: .unopened, time: sampleTime(status: nil))
        case .mediaThumbnailOpened:
            // Opened once, it can't be opened again: it's read, not a button.
            MediaThumbnailLook.accessibility(kind: .photo, viewOnce: .opened, time: sampleTime(status: nil))
        default:
            MediaThumbnailLook.accessibility(kind: .photo, picture: samplePicture, time: sampleTime(status: .read))
        }
        return sample == .mediaThumbnailOpened
            ? .element(name)
            : .control(name: name, target: ButtonChromeLook.labelAccessibility)
    }

    /// A turntable: one image named by the app, In progress while its frames load, then adjustable by its angle.
    static var turntableReading: Reading {
        .element(TurntableLook.accessibility(
            label: Text(verbatim: "360-degree view of the shoe"),
            load: .loading(loaded: 0),
            angle: "0°"
        ))
    }

    /// What VoiceOver gets from one of the settings samples.
    static func settingReading(of sample: SettingSample) -> Reading {
        switch sample {
        case .themePicker:
            .control(
                name: ThemePickerLook.choiceAccessibility(.glass, isSelected: true),
                target: ButtonChromeLook.labelAccessibility
            )
        case .themePickerDark:
            .control(
                name: ThemePickerLook.choiceAccessibility(.highContrast, isSelected: true),
                target: ButtonChromeLook.labelAccessibility
            )
        case .themePickerSurfaces:
            .control(
                name: ThemePickerLook.choiceAccessibility(.solid, isSelected: true),
                target: ButtonChromeLook.labelAccessibility
            )
        }
    }

    /// A shared contact's card button, named by the name with the line under it, in its "Contact, …" group.
    private static func contact(_ name: String, subtitle: Text?, relation: SharedContactCard.Relation) -> Reading {
        .control(
            name: SharedContactCardLook.openAccessibility(name: name, subtitle: subtitle, relation: relation),
            target: ButtonChromeLook.labelAccessibility
        )
    }
}
