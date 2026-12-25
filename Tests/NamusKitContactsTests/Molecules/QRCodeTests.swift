import CoreGraphics
import Foundation
import NamusKitContacts
import Testing
#if !targetEnvironment(simulator)
import Vision
#endif

struct QRCodeTests {
    let link: URL

    init() throws {
        link = try #require(URL(string: "https://example.com/invite#AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEB"))
    }

    /// The gray value of each pixel, row by row from the top.
    func pixels(of image: CGImage) throws -> [[UInt8]] {
        let data = try #require(image.dataProvider?.data as Data?)
        return (0..<image.height).map { row in
            (0..<image.width).map { column in data[row * image.bytesPerRow + column] }
        }
    }

    /// The modules of a code drawn `moduleSize` pixels each inside a four-module margin, read at their centres.
    func modules(of image: CGImage, moduleSize: Int) throws -> [[Bool]] {
        let pixels = try pixels(of: image)
        let count = image.width / moduleSize - 8
        return (0..<count).map { row in
            (0..<count).map { column in
                pixels[(row + 4) * moduleSize + moduleSize / 2][(column + 4) * moduleSize + moduleSize / 2] < 128
            }
        }
    }

    /// Whether the 7 × 7 modules from `top`, `left` are a finder pattern: a dark ring, a light ring, a dark centre.
    func isFinderPattern(_ modules: [[Bool]], top: Int, left: Int) -> Bool {
        (0..<7).allSatisfy { row in
            (0..<7).allSatisfy { column in
                let ring = min(row, column, 6 - row, 6 - column)
                return modules[top + row][left + column] == (ring != 1)
            }
        }
    }

    // Vision can't make its inference context in the iOS simulator: a code is scanned back on the Mac and a phone.
    #if !targetEnvironment(simulator)
    /// The text Vision reads from `image`, if it finds a QR code.
    func scannedText(of image: CGImage) throws -> String? {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return request.results?.first?.payloadStringValue
    }

    @Test("A code scans back as the link it holds")
    func scansBack() throws {
        let image = try QRCode(link).image(moduleSize: 8)
        #expect(try scannedText(of: image) == link.absoluteString)
    }
    #endif

    @Test("A code holds the text's UTF-8")
    func payload() {
        #expect(QRCode(link).payload == Data(link.absoluteString.utf8))
        #expect(QRCode("héllo").payload == Data("héllo".utf8))
    }

    @Test("The image is square, a whole number of modules, with a four-module light margin", arguments: [1, 4, 10])
    func marginAndSize(moduleSize: Int) throws {
        let image = try QRCode(link).image(moduleSize: moduleSize)
        #expect(image.width == image.height)
        #expect(image.width % moduleSize == 0)
        let modules = image.width / moduleSize - 8
        // QR codes are 21 modules square, then 4 more for each version.
        #expect(modules >= 21)
        #expect((modules - 21) % 4 == 0)
        let pixels = try pixels(of: image)
        let margin = 4 * moduleSize
        let marginIsLight = pixels.indices.allSatisfy { row in
            pixels[row].indices.allSatisfy { column in
                let inMargin = row < margin || column < margin
                    || row >= image.height - margin || column >= image.width - margin
                return inMargin == false || pixels[row][column] == 255
            }
        }
        #expect(marginIsLight)
    }

    @Test("The finder patterns are top left, top right and bottom left, so the code isn't mirrored")
    func orientation() throws {
        let image = try QRCode(link).image(moduleSize: 4)
        let modules = try modules(of: image, moduleSize: 4)
        let last = modules.count - 7
        #expect(isFinderPattern(modules, top: 0, left: 0))
        #expect(isFinderPattern(modules, top: 0, left: last))
        #expect(isFinderPattern(modules, top: last, left: 0))
        #expect(isFinderPattern(modules, top: last, left: last) == false)
    }

    @Test("Modules are drawn black and white only, each a solid square")
    func solidModules() throws {
        let image = try QRCode(link).image(moduleSize: 3)
        let pixels = try pixels(of: image)
        let blackOrWhite = pixels.allSatisfy { row in row.allSatisfy { $0 == 0 || $0 == 255 } }
        let solid = pixels.indices.allSatisfy { row in
            pixels[row].indices.allSatisfy { column in
                pixels[row][column] == pixels[row - row % 3][column - column % 3]
            }
        }
        #expect(blackOrWhite)
        #expect(solid)
    }

    @Test("A larger module size draws the same code larger")
    func moduleSizeScales() throws {
        let small = try QRCode(link).image(moduleSize: 2)
        let large = try QRCode(link).image(moduleSize: 6)
        #expect(large.width == small.width * 3)
        #expect(try modules(of: small, moduleSize: 2) == modules(of: large, moduleSize: 6))
    }

    @Test("A module size that would make the image wider than 4,096 pixels is reduced to the largest that fits")
    func imageSizeIsCapped() throws {
        let code = QRCode(String(repeating: "a", count: 2_000))
        let side = try code.image(moduleSize: 1).width // modules and margin, a pixel each
        let image = try code.image(moduleSize: 100)
        #expect(image.width == side * (4_096 / side))
        #expect(image.height == image.width)
        #expect(try QRCode(link).image(moduleSize: 10).width == (try QRCode(link).image(moduleSize: 1).width) * 10)
    }

    @Test("Text too long for a QR code is refused")
    func tooLong() {
        #expect(throws: ContactsError.tooLongForQRCode) {
            try QRCode(String(repeating: "a", count: 3_000)).image()
        }
    }
}
