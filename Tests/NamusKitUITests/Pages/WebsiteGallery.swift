#if os(macOS)
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
@testable import NamusKitUI

/// The component gallery on the kit's website: every gallery sample in every built-in theme, light and dark, as PNG
/// images, with a manifest the website's gallery page is built from (`Tools/docs/build-site.sh`).
///
/// It draws ``ComponentSample/allCases``, the list the render, accessibility and log coverage tests go through, so the
/// website never shows a component the tests don't, or misses one they do. Each image's alt text is what VoiceOver
/// hears of the sample, as its components apply it through ``ViewAccessibility``, read off the drawing as the
/// accessibility coverage reads it. Liquid Glass can't be drawn off screen (see ``OffscreenDrawing``), so every sample
/// is drawn as Reduce Transparency draws it, as the render tests draw them.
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
        /// The words VoiceOver hears of it that its components give, in English, for the images' alt text; nil where
        /// they give none, as for decoration, or a control read by its own title.
        let spoken: String?
    }

    /// One drawing of a sample.
    struct Image: Codable, Equatable {
        /// The ``Entry/id`` of the sample drawn.
        let sample: String
        /// The ``ThemeFamily`` it's drawn in.
        let theme: String
        /// "light" or "dark".
        let appearance: String
        /// Where the image is, from the manifest's folder.
        let file: String
        /// Its size in points; the image has ``scale`` pixels to each.
        let width: Int
        /// Its height in points.
        let height: Int
    }

    /// What the website's gallery page is built from.
    struct Manifest: Codable, Equatable {
        /// The built-in themes, in the order the page offers them: each ``ThemeFamily``'s raw value.
        let themes: [String]
        /// The appearances each sample is drawn in.
        let appearances: [String]
        /// Every sample, in the gallery's order.
        let samples: [Entry]
        /// Every drawing.
        let images: [Image]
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

    /// Every sample, as the website lists it.
    static func entries() -> [Entry] {
        ComponentSample.allCases.map { sample in
            Entry(id: id(of: sample), name: words(of: sample.name), level: level(of: sample), spoken: spoken(sample))
        }
    }

    /// The words VoiceOver hears of `sample` that its components give: the label and value of each element they
    /// apply and don't hide, inner views first, in English; nil when they give none.
    static func spoken(_ sample: ComponentSample) -> String? {
        var phrases: [String] = []
        let applied = AppliedAccessibilityReading.values(in: ComponentSampleView(sample: sample).sameEverywhere())
        for accessibility in applied where !accessibility.isHidden {
            let label = accessibility.englishLabel ?? accessibility.spokenGivenLabel
            let words = [label, accessibility.englishValue].compactMap(\.self).filter { !$0.isEmpty }
            let phrase = words.joined(separator: ", ")
            if !phrase.isEmpty, !phrases.contains(phrase) {
                phrases.append(phrase)
            }
        }
        return phrases.isEmpty ? nil : phrases.joined(separator: "; ")
    }

    /// Draws every sample in every built-in theme, light and dark, into `folder` as `<theme>/<appearance>/<id>.png`,
    /// writes `gallery.json` beside them, and returns what it wrote.
    @discardableResult
    static func write(to folder: URL) throws -> Manifest {
        let entries = entries()
        var images: [Image] = []
        for family in ThemeFamily.allCases {
            for appearance in [Appearance.light, .dark] {
                let name = appearance.isDark ? "dark" : "light"
                let directory = folder.appending(path: "\(family.rawValue)/\(name)", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                for (sample, entry) in zip(ComponentSample.allCases, entries) {
                    let view = tile(sample, family: family, appearance: appearance)
                    guard let image = OffscreenDrawing.image(of: view, scale: scale) else {
                        throw GalleryError.notDrawn(entry.id)
                    }
                    let file = "\(family.rawValue)/\(name)/\(entry.id).png"
                    try writePNG(image, to: folder.appending(path: file))
                    images.append(Image(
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
            themes: ThemeFamily.allCases.map(\.rawValue),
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
    static func tile(_ sample: ComponentSample, family: ThemeFamily, appearance: Appearance) -> some View {
        Tile(sample: sample)
            .theme(family.theme)
            .environment(\.colorScheme, appearance.colorScheme)
            .environment(\._accessibilityReduceTransparency, true)
            .sameEverywhere()
    }

    /// `sample`'s group and name, such as `base.avatar`.
    static func id(of sample: ComponentSample) -> String {
        let group = switch sample {
        case .base: "base"
        case .text: "text"
        case .mark: "mark"
        case .control: "control"
        case .conversation: "conversation"
        }
        return "\(group).\(sample.name)"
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

    /// Writes `image` to `file` as a PNG.
    private static func writePNG(_ image: CGImage, to file: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            file as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw GalleryError.notWritten(file.lastPathComponent)
        }
        CGImageDestinationAddImage(destination, image, nil)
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
#endif
