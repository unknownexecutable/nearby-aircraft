import Foundation
import NearbyAircraftCapture
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Pictures that are not in the photo library")
struct PictureStoreTests {
    private let folder: TemporaryFolder
    private let store: PictureStore
    private let date = Date(timeIntervalSince1970: 1_798_315_200.123)

    init() throws {
        folder = try TemporaryFolder()
        store = PictureStore(folder: folder.url.appending(path: "Pictures"))
    }

    private func contents(of store: PictureStore) async throws -> [String] {
        var contents: [String] = []
        for picture in try await store.pictures() {
            contents.append(String(decoding: try await store.data(of: picture), as: UTF8.self))
        }
        return contents
    }

    @Test("are kept in the order in which they were taken, until they are removed")
    func keepsPictures() async throws {
        #expect(try await store.pictures().isEmpty)
        let names = [1, 0, 1000].map { PictureName(takenAt: date + $0) }
        for (name, contents) in zip(names, ["second", "first", "third"]) {
            try await store.add(Data(contents.utf8), name)
        }

        // Another launch of the app.
        let store = PictureStore(folder: folder.url.appending(path: "Pictures"))
        #expect(try await contents(of: store) == ["first", "second", "third"])
        #expect(abs(try #require(try await store.pictures().first).date.timeIntervalSince(date)) < 0.001)
        // The second time, there is nothing left to do.
        for _ in 0..<2 { try await store.remove(names[0]) }
        #expect(try await contents(of: store) == ["first", "third"])
    }

    @Test("are stored only once if they come from the Lock Screen again")
    func ignoresCopies() async throws {
        let name = PictureName(takenAt: date)
        for _ in 0..<2 { try await store.add(Data("locked".utf8), name) }
        #expect(try await store.pictures() == [name])
        #expect(try await contents(of: store) == ["locked"])
    }

    @Test("leave nothing behind if the app has ended while it stored them, or if that has failed")
    func removesIncompleteFiles() async throws {
        let picture = PictureName(takenAt: date)
        try await store.add(Data("picture".utf8), picture)
        let folder = folder.url.appending(path: "Pictures")
        for name in ["1798315300.000 A.incomplete", "notes.picture", "nan A.picture", ".DS_Store"] {
            try Data().write(to: folder.appending(path: name))
        }
        #expect(try await store.pictures() == [picture])
        // Nothing can be written to a folder.
        let lost = PictureName(takenAt: date + 1)
        let incompleteFile = folder.appending(path: lost.text + ".incomplete")
        try FileManager.default.createDirectory(at: incompleteFile, withIntermediateDirectories: true)
        await #expect(throws: CocoaError.self) { try await store.add(Data("lost".utf8), lost) }
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(!files.contains { $0.hasSuffix(".incomplete") })
    }
}
