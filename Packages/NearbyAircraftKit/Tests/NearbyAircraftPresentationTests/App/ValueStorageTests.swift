import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftPresentation

@Suite("Storage of values")
struct ValueStorageTests {
    @Test("keeps every value until there is another one")
    func storesValues() throws {
        let folder = try TemporaryFolder()
        let url = folder.url.appending(path: "New/Values", directoryHint: .isDirectory)
        let storage = ValueStorage(in: url)
        #expect(try storage.data(for: .settings) == nil)
        try storage.setData(Data("1".utf8), for: .settings)
        try storage.setData(Data("2".utf8), for: .friends)
        try storage.setData(Data("3".utf8), for: .settings)
        #expect(try ValueStorage(in: url).data(for: .settings) == Data("3".utf8))
        #expect(try storage.data(for: .friends) == Data("2".utf8))
    }

    @Test("remembers a value for which there is no space as long as the app runs")
    func remembersUnwrittenValue() throws {
        let folder = try TemporaryFolder()
        let isFull = Locked(false)
        let storage = ValueStorage(in: folder.url) { data, file in
            if isFull.value { throw CocoaError(.fileWriteOutOfSpace) }
            try data.write(to: file)
        }
        try storage.setData(Data("1".utf8), for: .settings)
        isFull.withLock { $0 = true }
        #expect(throws: CocoaError.self) { try storage.setData(Data("2".utf8), for: .settings) }
        #expect(try storage.data(for: .settings) == Data("2".utf8))
        #expect(throws: CocoaError.self) { try storage.writeRemainingValues() }
        isFull.withLock { $0 = false }
        try storage.writeRemainingValues()
        #expect(try ValueStorage(in: folder.url).data(for: .settings) == Data("2".utf8))

        // An old value must not replace a new one.
        isFull.withLock { $0 = true }
        #expect(throws: CocoaError.self) { try storage.setData(Data("3".utf8), for: .settings) }
        isFull.withLock { $0 = false }
        try storage.setData(Data("4".utf8), for: .settings)
        try storage.writeRemainingValues()
        #expect(try storage.data(for: .settings) == Data("4".utf8))
    }

    @Test("writes what fits even if there is not enough space for another value")
    func writesSmallValues() throws {
        let folder = try TemporaryFolder()
        let space = Locked(0)
        let storage = ValueStorage(in: folder.url) { data, file in
            if data.count > space.value { throw CocoaError(.fileWriteOutOfSpace) }
            try data.write(to: file)
        }
        let keys: [StorageKey] = [.settings, .membership, .announcedTypes]
        for key in keys { #expect(throws: CocoaError.self) { try storage.setData(Data(count: 1), for: key) } }
        #expect(throws: CocoaError.self) { try storage.setData(Data(count: 100), for: .friends) }
        space.withLock { $0 = 10 }
        #expect(throws: CocoaError.self) { try storage.writeRemainingValues() }
        let nextStorage = ValueStorage(in: folder.url)
        #expect(try keys.map { try nextStorage.data(for: $0)?.count } == [1, 1, 1])
        #expect(try nextStorage.data(for: .friends) == nil)
    }

    @Test("reports that it is locked instead of looking empty")
    func reportsLock() throws {
        let folder = try TemporaryFolder()
        let storage = ValueStorage(in: folder.url)
        try storage.setData(Data("1".utf8), for: .settings)
        try folder.setAvailable(false)
        #expect(throws: (any Error).self) { try storage.data(for: .settings) }
        #expect(throws: (any Error).self) { try storage.setData(Data(), for: .settings) }
        try folder.setAvailable(true)
        #expect(try storage.data(for: .settings) == Data("1".utf8))
    }
}
