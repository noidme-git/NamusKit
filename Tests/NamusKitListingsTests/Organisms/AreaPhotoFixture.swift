import CoreGraphics
import Foundation
import ImageIO
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitMedia
import NamusKitPlaces
import UniformTypeIdentifiers

// MARK: - The fixture

/// The seller's ``AreaListingService`` over listings kept in memory as area posts, with a photo host, a journal and
/// a clock in memory.
struct AreaPhotoFixture {
    let clock = ManualClock(startDate: Samples.now)
    let area: InMemoryAreaPostService<Listing>
    let store: any FileStore
    /// Where the photos are kept.
    let host: InMemoryPhotoHost
    /// What the service publishes to and takes down from: `host`, or a host a test scripts in front of it.
    let photos: any PhotoHost
    let service: AreaListingService

    /// A fixture whose service reads and keeps listings by `policy`, keeps its journal in `store`, publishes to
    /// `photos`, by default `host` itself, takes the marketplace's decisions from `moderation` and writes to `log`.
    init(
        policy: AreaListingService.Policy = .standard,
        store: any FileStore = InMemoryFileStore(),
        host: InMemoryPhotoHost = InMemoryPhotoHost(),
        photos: (any PhotoHost)? = nil,
        moderation: (@Sendable (Set<Listing.ID>) async -> [Listing.ID: ModerationDecision])? = nil,
        log: Log = .disabled
    ) {
        let clock = clock
        self.store = store
        self.host = host
        self.photos = photos ?? host
        area = InMemoryAreaPostService(author: Samples.seller, posts: [], pageSize: 100) { clock.date }
        service = AreaListingService(
            owner: Samples.seller,
            area: area,
            categories: AreaListingFixture.tree,
            indexing: AreaListingFixture.indexing,
            photos: self.photos,
            store: store,
            moderation: moderation,
            policy: policy,
            now: { clock.date },
            log: log
        )
    }

    /// A second service for the seller on the same area, host and journal, as after a relaunch.
    func relaunched() -> AreaListingService {
        let clock = clock
        return AreaListingService(
            owner: Samples.seller,
            area: area,
            categories: AreaListingFixture.tree,
            indexing: AreaListingFixture.indexing,
            photos: photos,
            store: store,
            now: { clock.date }
        )
    }

    /// The photo `number` uploaded under the key "upload-<number>": a small camera photo of its own.
    func uploaded(_ number: Int) async throws -> Listing.Photo {
        try await service.upload(Self.upload(number), key: .sample("upload-\(number)"))
    }

    /// The upload of the photo `number`, a small camera photo of its own, as the photo "photo-<copy>": by default
    /// itself, or the same bytes uploaded again as another photo.
    static func upload(_ number: Int, as copy: Int? = nil) -> Listing.Photo.Upload {
        Listing.Photo.Upload(
            id: .sample("photo-\(copy ?? number)"),
            data: PhotoSamples.cameraPhoto(width: 320, height: 240, seed: UInt32(number)),
            contentType: "image/jpeg"
        )
    }

    /// The seller's bicycle posted under the change "write-1", showing the photos `numbers`, each uploaded first.
    func posted(photos numbers: [Int]) async throws -> Listing {
        var content = AreaListingFixture.content()
        for number in numbers {
            content.photos.append(try await uploaded(number))
        }
        return try await service.create(in: AreaListingFixture.bicycles.id, content, key: .sample("write-1"))
    }

    /// The seller's edit of `listing` to `content` under the change `key`, a second after the change before, so the
    /// area dates the new version after the one it replaces: of two versions with one date, an area keeps the first.
    func edited(_ listing: Listing, to content: ListingContent, key: String) async throws -> Listing {
        clock.advance(by: .seconds(1))
        return try await service.update(
            listing.id, in: listing.categoryID, to: content, baseRevision: listing.revision, key: .sample(key)
        )
    }

    /// The photos the area serves for `listing` now, at its address; none when it serves no version of it.
    func servedPhotos(of listing: Listing) async -> [Listing.Photo.ID] {
        await area.posts
            .filter { post in post.address?.rawValue == listing.id.rawValue }
            .flatMap { post in post.body.content.photos.map(\.id) }
    }

    /// The photos the host was asked to publish, in order.
    func published() async -> [PreparedPhoto] {
        await host.requests.compactMap { request in
            guard case .publish(let photo) = request else { return nil }
            return photo
        }
    }

    /// The photos the host was asked to take down, in order, whether it did or not.
    func removals() async -> [HostedPhoto] {
        await host.requests.compactMap { request in
            guard case .remove(let photo) = request else { return nil }
            return photo
        }
    }
}

// MARK: - Photos made in the test

/// Photos as a phone's camera writes them, made in the test so nothing is read from the bundle or the network.
enum PhotoSamples {
    /// A JPEG of `width` by `height` that says where it was taken and with what: a gradient under deterministic noise,
    /// which compresses about as badly as a photo does.
    static func cameraPhoto(width: Int = 2_000, height: Int = 1_500, seed: UInt32 = 1) -> Data {
        let data = NSMutableData()
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ),
              let pixels = context.data?.bindMemory(to: UInt8.self, capacity: width * height * 4)
        else {
            preconditionFailure("A bitmap of a sample's size can always be made.")
        }
        var state = seed
        for row in 0..<height {
            for column in 0..<width {
                state = state &* 1_664_525 &+ 1_013_904_223
                let noise = UInt8(truncatingIfNeeded: state >> 24) / 3
                let offset = (row * width + column) * 4
                pixels[offset] = UInt8(column * 170 / max(1, width - 1)) &+ noise
                pixels[offset + 1] = UInt8(row * 170 / max(1, height - 1)) &+ noise
                pixels[offset + 2] = 120 &+ noise
                pixels[offset + 3] = 255
            }
        }
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else {
            preconditionFailure("A sample's bitmap can always be written as a JPEG.")
        }
        let place: [CFString: Any] = [
            kCGImagePropertyGPSLatitude: 12.97,
            kCGImagePropertyGPSLatitudeRef: "N",
            kCGImagePropertyGPSLongitude: 77.59,
            kCGImagePropertyGPSLongitudeRef: "E"
        ]
        let camera: [CFString: Any] = [kCGImagePropertyTIFFMake: "ExampleCamera"]
        let properties: [CFString: Any] = [
            kCGImagePropertyGPSDictionary: place,
            kCGImagePropertyTIFFDictionary: camera,
            kCGImageDestinationLossyCompressionQuality: 0.9
        ]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            preconditionFailure("A sample's JPEG can always be finished.")
        }
        return data as Data
    }

    /// Whether the image in `data` says where it was taken.
    static func hasPlace(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return false }
        return properties[kCGImagePropertyGPSDictionary] != nil
    }
}

// MARK: - A disk's names

/// A file store in memory that refuses, as the Mac's and iPhone's disks do, a path with a name longer than 255 bytes.
final class ShortNameFileStore: FileStore {
    /// The longest name a disk takes, in bytes of UTF-8.
    static let longestName = 255

    private let base = InMemoryFileStore()

    func load(_ path: String) throws -> Data? {
        try check(path)
        return try base.load(path)
    }

    func save(_ data: Data, to path: String) throws {
        try check(path)
        try base.save(data, to: path)
    }

    func remove(_ path: String) throws {
        try check(path)
        try base.remove(path)
    }

    func contentsOfDirectory(at path: String) throws -> [String] {
        try check(path)
        return try base.contentsOfDirectory(at: path)
    }

    func removeAll() throws {
        try base.removeAll()
    }

    /// Throws what a disk does for a name too long: the system's "File name too long".
    private func check(_ path: String) throws {
        guard path.split(separator: "/").allSatisfy({ $0.utf8.count <= Self.longestName }) else {
            throw CoreError.unexpected(domain: NSPOSIXErrorDomain, code: Int(POSIXErrorCode.ENAMETOOLONG.rawValue))
        }
    }
}

// MARK: - A host whose takedowns a test scripts

/// A photo host in front of an ``InMemoryPhotoHost``, which publishes as the host underneath does, and whose
/// takedowns a test refuses, or holds open until it lets them go.
actor ScriptedTakedownHost: PhotoHost {
    /// Where the photos are kept.
    let base: InMemoryPhotoHost
    /// How many takedowns reached it, refused and held ones included.
    private(set) var takedownCount = 0

    private var refusal: MediaError?
    private var isHolding = false
    private var held: [CheckedContinuation<Void, Never>] = []

    /// A host in front of `base`, which takes down every photo it's asked to.
    init(base: InMemoryPhotoHost) {
        self.base = base
    }

    /// Makes every takedown fail with `error` from now on, or reach the host underneath again when it's nil.
    func refuseTakedowns(with error: MediaError?) {
        refusal = error
    }

    /// Holds every takedown that arrives from now on, until ``releaseTakedowns()``.
    func holdTakedowns() {
        isHolding = true
    }

    /// Lets the held takedowns go on, in the order they arrived, and holds no more.
    func releaseTakedowns() {
        isHolding = false
        let waiting = held
        held = []
        for takedown in waiting {
            takedown.resume()
        }
    }

    func publish(_ photo: PreparedPhoto) async throws(MediaError) -> HostedPhoto {
        try await base.publish(photo)
    }

    func remove(_ photo: HostedPhoto) async throws(MediaError) {
        takedownCount += 1
        if isHolding {
            await withCheckedContinuation { held.append($0) }
        }
        if let refusal {
            throw refusal
        }
        try await base.remove(photo)
    }
}
