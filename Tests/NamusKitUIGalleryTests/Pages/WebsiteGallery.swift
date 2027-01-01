import Foundation
import ImageIO
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// The component gallery on the kit's website: every gallery sample in every built-in theme, light and dark, as AVIF
/// images, with a manifest the website's gallery page is built from (`Tools/docs/build-site.sh`).
///
/// It draws ``ComponentSample/allCases``, the list the render, accessibility and log coverage tests go through, so the
/// website never shows a component the tests don't, or misses one they do. Each image's alt text is the words the
/// sample puts in it and the labels its components apply through ``ViewAccessibility``, read off the drawing as the
/// accessibility coverage reads it (see ``spoken(_:)``). Liquid Glass can't be drawn off screen (see
/// ``OffscreenDrawing``), so every sample is drawn as Reduce Transparency draws it, as the render tests draw them.
@MainActor
enum WebsiteGallery {
    /// The level of the kit a sample's components sit at, as `docs/KITS.md` names them.
    enum Level: String, Codable, CaseIterable {
        case atoms
        case molecules
        case organisms
        case templates
        case pages
    }

    /// One sample, as the website lists it.
    struct Entry: Codable, Equatable {
        /// Its group and name, such as `base.avatar`: the images' file name.
        let id: String
        /// Its name in words, such as "Icon button floating".
        let name: String
        /// The level its components sit at.
        let level: Level
        /// Its words, in English, for the images' alt text: those the sample puts in it and the labels its
        /// components give VoiceOver; nil where there are none, as for decoration.
        let spoken: String?
    }

    /// One drawing of a sample.
    struct Drawing: Codable, Equatable {
        /// The ``Entry/id`` of the sample drawn.
        let sample: String
        /// The ``Theme/Family`` it's drawn in.
        let theme: String
        /// "light" or "dark".
        let appearance: String
        /// Where the image is, from the manifest's folder.
        let file: String
        /// Its width in points; the image has ``scale`` pixels to each.
        let width: Int
        /// Its height in points.
        let height: Int
    }

    /// What the website's gallery page is built from.
    struct Manifest: Codable, Equatable {
        /// The built-in themes, in the order the page offers them: each ``Theme/Family``'s raw value.
        let themes: [String]
        /// The appearances each sample is drawn in.
        let appearances: [String]
        /// Every sample, in the gallery's order.
        let samples: [Entry]
        /// Every drawing.
        let images: [Drawing]
    }

    /// Pixels to the point in the images: Retina's.
    static let scale = 2
    /// The width of each image, in points: a phone's, so rows, banners and tracks fill it as they would on one.
    static let width: CGFloat = 390

    /// The environment variable that names the folder ``write(to:)`` fills when the tests run.
    nonisolated static let outputVariable = "NAMUSKIT_GALLERY_OUTPUT"

    /// The folder the environment asks the gallery to be written to, or nil when it asks for none.
    nonisolated static var requestedOutput: URL? {
        guard let path = ProcessInfo.processInfo.environment[outputVariable], !path.isEmpty else { return nil }
        return URL(filePath: path, directoryHint: .isDirectory)
    }

    /// Every sample, as the website lists it, each at the level ``Levels`` reads from the kit's sources.
    static func entries() throws -> [Entry] {
        let levels = try Levels.kit()
        return try ComponentSample.allCases.map { sample in
            try Entry(
                id: id(of: sample),
                name: words(of: sample.name),
                level: levels.level(of: sample),
                spoken: spoken(sample)
            )
        }
    }

    /// The words of `sample`, in English, nil when there are none: the words the sample puts in it (see
    /// ``shownWords(_:)``), then the label and value of each element its components apply for VoiceOver and don't
    /// hide, inner views first. A phrase that's only part of another, such as a chip's title beside its label and
    /// state, is read once, in the longer.
    static func spoken(_ sample: ComponentSample) -> String? {
        var phrases = shownWords(sample)
        let applied = AppliedAccessibilityReading.values(in: ComponentSampleView(sample: sample).sameEverywhere())
        for accessibility in applied where !accessibility.isHidden {
            let label = accessibility.englishLabel ?? accessibility.spokenGivenLabel
            let words = [label, accessibility.englishValue].compactMap(\.self).filter { !$0.isEmpty }
            let phrase = words.joined(separator: ", ")
            if !phrase.isEmpty, !phrases.contains(phrase) {
                phrases.append(phrase)
            }
        }
        let parts = phrases.map { Set($0.components(separatedBy: ", ")) }
        let read = phrases.indices.filter { index in
            !parts.indices.contains { $0 != index && parts[$0].count > 1 && parts[$0].contains(phrases[index]) }
        }
        return read.isEmpty ? nil : read.map { phrases[$0] }.joined(separator: "; ")
    }

    // swiftlint:disable cyclomatic_complexity
    /// The words the sample puts in `sample`: each `Text` its sample's view builds, in the order its views hold them,
    /// once each.
    ///
    /// They're read off the view the sample builds, not its drawing, so words a component makes itself, such as a
    /// badge's count, aren't among them; where it gives VoiceOver its own label, ``spoken(_:)`` adds that.
    static func shownWords(_ sample: ComponentSample) -> [String] {
        let view: Any = switch sample {
        case .base(let sample): BaseSampleView(sample: sample).body
        case .text(let sample): TextSampleView(sample: sample).body
        case .mark(let sample): MarkSampleView(sample: sample).body
        case .control(let sample): ControlSampleView(sample: sample).body
        case .conversation(let sample): ConversationSampleView(sample: sample).body
        case .gesture(let sample): GestureSampleView(sample: sample).body
        case .progress(let sample): ProgressSampleView(sample: sample).body
        case .content(let sample): ContentSampleView(sample: sample).body
        case .input(let sample): InputSampleView(sample: sample).body
        case .display(let sample): DisplaySampleView(sample: sample).body
        case .form(let sample): FormSampleView(sample: sample).body
        case .common(let sample): CommonSampleView(sample: sample).body
        case .entry(let sample): EntrySampleView(sample: sample).body
        case .feedback(let sample): FeedbackSampleView(sample: sample).body
        case .people(let sample): PeopleSampleView(sample: sample).body
        case .chat(let sample): ChatSampleView(sample: sample).body
        case .call(let sample): CallSampleView(sample: sample).body
        case .measure(let sample): MeasureSampleView(sample: sample).body
        case .share(let sample): ShareSampleView(sample: sample).body
        case .media(let sample): MediaSampleView(sample: sample).body
        case .setting(let sample): SettingSampleView(sample: sample).body
        case .profile(let sample): ProfileSampleView(sample: sample).body
        case .template(let sample): TemplateSampleView(sample: sample).body
        case .page(let sample): PageSampleView(sample: sample).body
        }
        return shownWords(in: view)
    }
    // swiftlint:enable cyclomatic_complexity

    /// The words of each `Text` stored in `view`, a view's value, in the order its views hold them, once each: read off
    /// the view, not its drawing, as ``shownWords(_:)`` reads a sample's.
    static func shownWords(in view: Any) -> [String] {
        var words: [String] = []
        collectTexts(in: view, into: &words, depth: 0)
        return words
    }

    /// Adds the words of each `Text` in `value`'s stored values to `words`, depth first; never through a class,
    /// whose references can loop.
    private static func collectTexts(in value: Any, into words: inout [String], depth: Int) {
        guard depth < 64 else { return }
        if let text = value as? Text {
            if let string = string(of: text), !words.contains(string) {
                words.append(string)
            }
            return
        }
        let mirror = Mirror(reflecting: value)
        guard mirror.displayStyle != .class else { return }
        for child in mirror.children {
            collectTexts(in: child.value, into: &words, depth: depth + 1)
        }
    }

    /// The words `text` was made with, verbatim or by its key, joined where it's made of several; nil when it holds
    /// none, as for a date or a number formatted when it's drawn.
    private static func string(of text: Text) -> String? {
        var parts: [String] = []
        func walk(_ value: Any, depth: Int) {
            guard depth < 16 else { return }
            for child in Mirror(reflecting: value).children {
                if let string = child.value as? String, child.label == "verbatim" || child.label == "key" {
                    parts.append(string)
                } else {
                    walk(child.value, depth: depth + 1)
                }
            }
        }
        walk(text, depth: 0)
        let string = parts.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        return string.isEmpty ? nil : string
    }

    /// Draws every sample in every built-in theme, light and dark, into `folder` as `<theme>/<appearance>/<id>.avif`,
    /// writes `gallery.json` beside them, and returns what it wrote.
    @discardableResult
    static func write(to folder: URL) throws -> Manifest {
        let entries = try entries()
        var images: [Drawing] = []
        for family in Theme.Family.allCases {
            for appearance in [Appearance.light, .dark] {
                let name = appearance.isDark ? "dark" : "light"
                let directory = folder.appending(path: "\(family.rawValue)/\(name)", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                for (sample, entry) in zip(ComponentSample.allCases, entries) {
                    let view = tile(sample, family: family, appearance: appearance)
                    guard let image = OffscreenDrawing.image(of: view, scale: scale) else {
                        throw GalleryError.notDrawn(entry.id)
                    }
                    let file = "\(family.rawValue)/\(name)/\(entry.id).avif"
                    try write(image, to: folder.appending(path: file))
                    images.append(Drawing(
                        sample: entry.id,
                        theme: family.rawValue,
                        appearance: name,
                        file: file,
                        width: image.width / scale,
                        height: image.height / scale
                    ))
                }
            }
        }
        let manifest = Manifest(
            themes: Theme.Family.allCases.map(\.rawValue),
            appearances: ["light", "dark"],
            samples: entries,
            images: images
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(manifest).write(to: folder.appending(path: "gallery.json"))
        return manifest
    }

    /// `sample` in `family` and `appearance`, on the theme's background, a phone's width.
    static func tile(_ sample: ComponentSample, family: Theme.Family, appearance: Appearance) -> some View {
        Tile(sample: sample)
            .theme(family.theme)
            .environment(\.colorScheme, appearance.colorScheme)
            .environment(\._accessibilityReduceTransparency, true)
            .sameEverywhere()
    }

    /// `sample`'s group and name, such as `base.avatar`.
    nonisolated static func id(of sample: ComponentSample) -> String {
        "\(group(of: sample)).\(sample.name)"
    }

    /// `sample`'s group, such as `base`: the name of its ``ComponentSample`` case, so a group added later needs
    /// nothing here.
    nonisolated static func group(of sample: ComponentSample) -> String {
        Mirror(reflecting: sample).children.first?.label ?? "sample"
    }

    /// A sample's name in words: "iconButtonFloating" as "Icon button floating", "qrCode" as "QR code".
    static func words(of name: String) -> String {
        var words: [String] = []
        var word = ""
        for character in name {
            let previous = word.last
            let startsWord = character.isUppercase && previous.map { !$0.isUppercase } ?? false
            if startsWord {
                words.append(word)
                word = ""
            }
            word.append(character)
        }
        words.append(word)
        let known = ["qr": "QR"]
        return words.enumerated().map { index, word in
            if let spelled = known[word.lowercased()] {
                return spelled
            }
            return index == 0 ? word.prefix(1).uppercased() + word.dropFirst() : word.lowercased()
        }
        .joined(separator: " ")
    }

    /// Writes `image` to `file` as AVIF, which every current browser shows, at about a sixth of a PNG's size. At
    /// this quality a picture looks as it was drawn: its pixels differ enough to measure only where one colour meets
    /// another.
    static func write(_ image: CGImage, to file: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            file as CFURL,
            "public.avif" as CFString,
            1,
            nil
        ) else {
            throw GalleryError.notWritten(file.lastPathComponent)
        }
        let quality = [kCGImageDestinationLossyCompressionQuality: 0.7]
        CGImageDestinationAddImage(destination, image, quality as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw GalleryError.notWritten(file.lastPathComponent)
        }
    }

    /// What can stop the gallery being written.
    enum GalleryError: Error {
        /// The sample drew nothing, or at zero size.
        case notDrawn(String)
        /// The image couldn't be written.
        case notWritten(String)
    }
}

extension View {
    /// The view in English as written in India, the Gregorian calendar and UTC, the setting the gallery's samples are
    /// written for, so its images and words are the same on any machine, in any time zone.
    fileprivate func sameEverywhere() -> some View {
        environment(\.locale, Locale(identifier: "en_IN"))
            .environment(\.calendar, Calendar(identifier: .gregorian))
            .environment(\.timeZone, TimeZone(identifier: "UTC") ?? .gmt)
    }
}

/// One sample on the theme's background, with the theme's space around it, a phone's width.
private struct Tile: View {
    let sample: ComponentSample

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        ComponentSampleView(sample: sample)
            .padding(theme.spacing.large)
            .frame(width: WebsiteGallery.width)
            .surface(.background)
    }
}
