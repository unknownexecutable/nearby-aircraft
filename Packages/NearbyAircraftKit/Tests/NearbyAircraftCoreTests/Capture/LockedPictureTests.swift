import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCapture

@Suite("Pictures from the Lock Screen")
struct LockedPictureTests {
    private let folder: TemporaryFolder
    private let date = Date(timeIntervalSince1970: 1_798_315_200.123)
    private static let details = LockedPicture.Details(
        attitude: [SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1)],
        fieldOfView: 35
    )

    init() throws { folder = try TemporaryFolder() }

    @discardableResult
    private func take(_ contents: String, after delay: TimeInterval = 0) throws -> LockedPicture {
        try LockedPicture(Data(contents.utf8), takenAt: date + delay, Self.details, in: folder.url)
    }

    @Test("reach the app with the date and the direction of the camera")
    func areStored() async throws {
        var picture = try take("picture")
        let stored = try #require(try LockedPicture.pictures(in: folder.url).first)
        #expect(stored.name == picture.name)
        #expect(abs(stored.name.date.timeIntervalSince(date)) < 0.001)
        #expect(stored.details?.attitude == Self.details.attitude)
        #expect(stored.details?.fieldOfView == 35)
        #expect(stored.details?.isInPhotoLibrary == false)
        #expect(try await stored.data() == Data("picture".utf8))
        try picture.markAsSaved()
        #expect(try LockedPicture.pictures(in: folder.url).first?.details?.isInPhotoLibrary == true)
    }

    @Test("do not get lost without their details", arguments: [nil, "", "null", #"{"version":2}"#])
    func surviveMissingDetails(details: String?) throws {
        let picture = try take("picture")
        let file = folder.url.appending(path: picture.name.text + ".json")
        if let details { try Data(details.utf8).write(to: file) } else { try FileManager.default.removeItem(at: file) }
        let stored = try #require(try LockedPicture.pictures(in: folder.url).first)
        #expect(stored.details == nil)
        #expect(abs(stored.name.date.timeIntervalSince(date)) < 0.001)
    }

    @Test("are handed over once, the oldest one first, even if one of them is not accepted")
    @MainActor
    func areHandedOver() async throws {
        for (contents, delay) in [("third", 100), ("first", 0), ("second", 10)] as [(String, TimeInterval)] {
            try take(contents, after: delay)
        }
        try Data().write(to: folder.url.appending(path: "notes.picture"))
        var accepted: [String] = []
        var errorCount = 0
        for refused in ["second", ""] {
            let isComplete = await LockedPicture.handOver(from: folder.url) { picture in
                let contents = String(decoding: try await picture.data(), as: UTF8.self)
                if contents == refused { throw CocoaError(.fileWriteOutOfSpace) }
                accepted.append(contents)
            } onError: { _ in
                errorCount += 1
            }
            #expect(isComplete == refused.isEmpty)
        }
        #expect(accepted == ["first", "third", "second"])
        #expect(errorCount == 1)
        #expect(try LockedPicture.pictures(in: folder.url).isEmpty)
        let missingFolder = folder.url.appending(path: "missing")
        #expect(
            await LockedPicture.handOver(from: missingFolder) { _ in
            } onError: { _ in
                errorCount += 1
            } == false
        )
        #expect(errorCount == 2)
    }
}
