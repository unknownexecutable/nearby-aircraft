import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Photo album")
struct PhotoAlbumTests {
    private let folder: TemporaryFolder

    init() throws { folder = try TemporaryFolder() }

    private func makeAlbum() -> PhotoAlbum {
        PhotoAlbum(
            database: Database(path: folder.path("photos.sqlite"), schema: [PhotoAlbum.schema]),
            environment: CoreEnvironment { Issue.record("\($0)") }
        )
    }

    @Test("keeps one photo of each type")
    func storesPhotos() async throws {
        let caption = PhotoAlbum.Caption(date: Date(timeIntervalSince1970: 1_798_315_200), aircraft: "N747BA")
        let newCaption = PhotoAlbum.Caption(date: Date(timeIntervalSince1970: 1_798_400_000), aircraft: "N748BA")
        let album = makeAlbum()
        #expect(album.captions.value == nil)
        await album.load()
        #expect(album.captions.value == [:])
        try await album.setPicture(Data([1, 0, 2]), caption, of: "B744")
        try await album.setPicture(Data([3]), caption, of: "C172")
        try await album.setPicture(Data([4]), newCaption, of: "C172")

        let later = makeAlbum()
        await later.load()
        #expect(later.captions.value == ["B744": caption, "C172": newCaption])
        #expect(try await later.picture(of: "B744") == Data([1, 0, 2]))
        #expect(try await later.picture(of: "C172") == Data([4]))
        #expect(try await later.picture(of: "A388") == nil)
        try await later.removePicture(of: "C172")
        #expect(later.captions.value == ["B744": caption])
    }
}
