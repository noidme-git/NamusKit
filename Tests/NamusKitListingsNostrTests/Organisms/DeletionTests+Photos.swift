import CoreGraphics
import Foundation
import ImageIO
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitNostr
import NamusKitTesting
import Testing

/// Photos on a Blossom server through the service's photo host: each published to the first of the client's servers,
/// prepared on the device first, and taken down when no listing shows it, a deleted listing's among them.
extension DeletionTests {
    /// A Blossom server that keeps nothing beforehand, takes every upload and answers it with the bytes it got, and
    /// deletes whatever it's asked to.
    static func blossomServer() -> StubServer {
        StubServer { request in
            switch (request.method, request.url.path) {
            case (.head, "/upload"), (.delete, _):
                return .status(200)
            case (.put, "/upload"):
                let hash = request.value(forHTTPHeaderField: "X-SHA-256") ?? ""
                return .text(
                    #"{"url":"https://cdn.example.com/\#(hash)","sha256":"\#(hash)","size":\#(request.body.count)}"#,
                    headers: ["Content-Type": "application/json"]
                )
            default:
                return .status(404)
            }
        }
    }

    /// A client for `server`, which tries each request once.
    func photoClient(_ server: StubServer) -> BlossomClient {
        let clock = market.clock
        return BlossomClient(
            servers: [server.baseURL], route: server.makeRoute(), retryPolicy: .never, timeout: nil,
            clock: ImmediateClock(), now: { clock.date }
        )
    }

    /// A photo as the device picked it: a small JPEG made in the test.
    static func pickedPhoto() -> Listing.Photo.Upload {
        Listing.Photo.Upload(id: .sample("photo-1"), data: SampleJPEG.make(), contentType: "image/jpeg")
    }

    /// The hashes of the files `server` was asked to delete.
    static func deletedFiles(on server: StubServer) -> Set<String> {
        Set(server.requests.filter { $0.method == .delete }.map(\.url.lastPathComponent))
    }

    @Test func withoutAPhotoHostPhotosAreUnsupported() async throws {
        await #expect(throws: ListingsError.unsupported) {
            try await market.service().upload(Self.pickedPhoto(), key: .sample("upload-1"))
        }
    }

    @Test func aPhotoIsPublishedOnTheFirstServerAndTakenDownFromIt() async throws {
        let server = Self.blossomServer()
        let service = market.service(photos: photoClient(server))

        let photo = try await service.upload(Self.pickedPhoto(), key: .sample("upload-1"))
        try await service.deletePhoto(photo, key: .sample("delete-photo-1"))

        let url = try #require(photo.url)
        #expect(url.host() == server.baseURL.host())
        #expect(server.requests.contains { $0.method == .put && $0.url.path == "/upload" })
        #expect(Self.deletedFiles(on: server).contains(url.lastPathComponent))
    }

    @Test func aDeletedListingsPhotosLeaveThePhotoHostOnceItsDeletionIsTaken() async throws {
        let server = Self.blossomServer()
        let service = market.service(photos: photoClient(server))
        let photo = try await service.upload(Self.pickedPhoto(), key: .sample("upload-1"))
        var content = Samples.content()
        content.photos = [photo]
        let id = try await service.create(in: Samples.bicycles, content, key: Samples.write).id
        #expect(Self.deletedFiles(on: server).isEmpty)
        market.advance(by: 60)

        try await service.delete(id, key: .sample("delete-1"))

        let url = try #require(photo.url)
        #expect(await market.app.receivedEvents.last?.kind == .deletion)
        #expect(Self.deletedFiles(on: server).contains(url.lastPathComponent))
    }

    @Test func aPhotoStillLeavesTheHostWhenTheAppsCentreKeepsItsFilesInTheSameStore() async throws {
        let server = Self.blossomServer()
        let service = market.service(photos: photoClient(server))
        let photo = try await service.upload(Self.pickedPhoto(), key: .sample("upload-1"))
        // The app's centre starts over the service and the same store, and clears the photos none of its drafts shows.
        let clock = market.clock
        let center = ListingCenter(
            service: service, account: Samples.sellerID, store: market.store, clock: clock, now: { clock.date }
        )
        try await center.start()
        await center.stop()

        try await service.deletePhoto(photo, key: .sample("delete-photo-1"))

        let url = try #require(photo.url)
        #expect(Self.deletedFiles(on: server).contains(url.lastPathComponent))
    }
}

/// A small JPEG made in the test, so nothing is read from the bundle or the network.
enum SampleJPEG {
    /// A 64 by 48 gradient, written as a JPEG.
    static func make(width: Int = 64, height: Int = 48) -> Data {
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
        for row in 0..<height {
            for column in 0..<width {
                let offset = (row * width + column) * 4
                pixels[offset] = UInt8(column * 255 / max(1, width - 1))
                pixels[offset + 1] = UInt8(row * 255 / max(1, height - 1))
                pixels[offset + 2] = 120
                pixels[offset + 3] = 255
            }
        }
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else {
            preconditionFailure("A sample's bitmap can always be written as a JPEG.")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            preconditionFailure("A sample's JPEG can always be finished.")
        }
        return data as Data
    }
}
