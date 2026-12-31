import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Database")
struct DatabaseTests {
    private struct TestError: Error {}

    private let folder: TemporaryFolder
    private let path: String

    init() throws {
        folder = try TemporaryFolder()
        path = folder.path("test.sqlite")
    }

    private static let schema = ["CREATE TABLE item(name TEXT PRIMARY KEY, size REAL, data BLOB, count INTEGER)"]

    private func makeDatabase(schema: [String] = schema, keepsBackup: Bool = false) -> Database {
        Database(path: path, schema: schema, keepsBackup: keepsBackup)
    }

    private func names(in database: Database) async throws -> [String] {
        try await database.read { try $0.query("SELECT name FROM item ORDER BY name") { $0.text(0) } }
    }

    private func insert(_ name: String, into database: Database) async throws {
        try await database.write { try $0.execute("INSERT INTO item(name) VALUES (?)", [.text(name)]) }
    }

    /// Overwrites the header of a file, as a defective disk would.
    private func damage(_ path: String) throws {
        for suffix in ["-wal", "-shm"] where FileManager.default.fileExists(atPath: path + suffix) {
            try FileManager.default.removeItem(atPath: path + suffix)
        }
        var contents = try Data(contentsOf: URL(filePath: path))
        contents.replaceSubrange(0..<100, with: Data(repeating: 0xAB, count: 100))
        try contents.write(to: URL(filePath: path))
    }

    // MARK: Reading and writing

    @Test("returns the same values as were stored")
    func storesValues() async throws {
        let database = makeDatabase()
        let bytes = Data([0, 1, 255])
        try await database.write { connection in
            try connection.execute(
                "INSERT INTO item VALUES (?, ?, ?, ?)",
                [.text("Zürich ✈"), .real(1.5), .blob(bytes), .integer(-7)]
            )
            try connection.execute(
                "INSERT INTO item VALUES (?, ?, ?, ?)",
                [.text("empty"), .null, .blob(Data()), .null]
            )
        }
        try await database.read { connection in
            let sizes = try connection.query("SELECT size, data, count FROM item WHERE name = ?", [.text("Zürich ✈")]) {
                ($0.real(0), $0.blob(1), $0.integer(2))
            }
            #expect(sizes.count == 1)
            #expect(try #require(sizes.first) == (1.5, bytes, -7))
        }
    }

    @Test("undoes everything if a transaction fails")
    func rollsBack() async throws {
        let database = makeDatabase()
        try await insert("a", into: database)
        await #expect(throws: TestError.self) {
            try await database.write { connection in
                try connection.execute("DELETE FROM item")
                throw TestError()
            }
        }
        let error = await #expect(throws: DatabaseError.self) { try await insert("a", into: database) }
        #expect(error?.description == "UNIQUE constraint failed: item.name")
        #expect(try await names(in: database) == ["a"])
    }

    @Test("stores codable values")
    func storesCodableValues() async throws {
        let database = makeDatabase(schema: [SQLiteConnection.valueTable])
        try await database.write { connection in
            try connection.setValue(["a": 1], for: "x")
            try connection.setValue(["b": 2], for: "x")
            #expect(try connection.value([String: Int].self, for: "x") == ["b": 2])
            #expect(try connection.value(String.self, for: "x") == nil, "An old version has stored another type.")
            try connection.setValue(nil as Int?, for: "x")
            #expect(try connection.value([String: Int].self, for: "x") == nil)
        }
    }

    // MARK: Files

    @Test("shares a file with another process")
    func sharesFile() async throws {
        let (app, widget) = (makeDatabase(), makeDatabase())
        await app.resume()
        await widget.resume()
        try await insert("app", into: app)
        try await insert("widget", into: widget)
        #expect(try await names(in: app) == ["app", "widget"])
        #expect(try await names(in: widget) == ["app", "widget"])
    }

    @Test("waits while another process writes")
    func waitsForOtherProcess() async throws {
        let database = makeDatabase()
        try await insert("a", into: database)
        let other = try SQLiteConnection(path)
        try other.execute("BEGIN IMMEDIATE")
        async let write: Void = insert("b", into: database)
        try await Task.sleep(for: .milliseconds(100))
        #expect(try other.query("SELECT name FROM item") { $0.text(0) } == ["a"])
        try other.execute("COMMIT")
        try await write
        #expect(try await names(in: database) == ["a", "b"])
    }

    @Test("is only open during an access, unless somebody needs it for longer")
    func closesFile() async throws {
        let database = makeDatabase()
        // SQLite deletes the write-ahead log together with the last connection.
        var isOpen: Bool { FileManager.default.fileExists(atPath: path + "-wal") }
        try await insert("a", into: database)
        #expect(!isOpen)
        await database.resume()
        await database.resume()
        try await insert("b", into: database)
        #expect(isOpen)
        await database.suspend()
        #expect(isOpen, "One of two users still needs it.")
        await database.suspend()
        #expect(!isOpen)
        #expect(try await names(in: database) == ["a", "b"])
    }

    @Test("upgrades an older file and keeps its contents")
    func upgrades() async throws {
        let old = makeDatabase()
        try await insert("a", into: old)

        let new = makeDatabase(schema: Self.schema + ["ALTER TABLE item ADD COLUMN color TEXT DEFAULT 'red'"])
        let colors = try await new.read { try $0.query("SELECT color FROM item") { $0.text(0) } }
        #expect(colors == ["red"])
    }

    @Test("leaves no trace of a deleted text in the file")
    func deletesSecurely() async throws {
        let database = makeDatabase()
        try await insert("a secret location", into: database)
        try await database.write { try $0.execute("DELETE FROM item") }
        #expect(try !Data(contentsOf: URL(filePath: path)).contains(Data("a secret location".utf8)))
    }

    @Test("reports a full disk and keeps the contents")
    func survivesFullDisk() async throws {
        let database = makeDatabase()
        await database.resume()
        try await insert("a", into: database)
        _ = try await database.read { try $0.query("PRAGMA max_page_count = 5") { $0.integer(0) } }
        let error = await #expect(throws: DatabaseError.self) {
            try await database.write {
                try $0.execute("INSERT INTO item(name, data) VALUES ('b', ?)", [.blob(Data(count: 100_000))])
            }
        }
        #expect(error?.description == "database or disk is full")
        #expect(try await names(in: database) == ["a"])
    }

    @Test("can be read even if a full disk has no space for the memory that the processes share")
    func readsWithoutSharedMemory() async throws {
        try await insert("a", into: makeDatabase())
        // SQLite does not follow links, so it cannot create the file for the shared memory.
        let sharedMemory = path + "-shm"
        try FileManager.default.createSymbolicLink(atPath: sharedMemory, withDestinationPath: "nowhere")
        let database = makeDatabase()
        await database.resume()
        #expect(try await names(in: database) == ["a"])
        // The app does not keep the widget from the file.
        #expect(try await names(in: makeDatabase()) == ["a"])
        try FileManager.default.removeItem(atPath: sharedMemory)
        try await insert("b", into: database)
        #expect(try await names(in: makeDatabase()) == ["a", "b"])
    }

    // MARK: Damage

    @Test("starts with an empty file if the old one is damaged", arguments: [true, false])
    func replacesDamagedFile(isGarbage: Bool) async throws {
        let database = makeDatabase()
        try await insert("a", into: database)
        if isGarbage { try Data(repeating: 7, count: 5000).write(to: URL(filePath: path)) } else { try damage(path) }
        #expect(try await names(in: database) == [])
        try await insert("b", into: database)
        #expect(try await names(in: database) == ["b"])
    }

    @Test("restores the last backup if the file is damaged or missing", arguments: [true, false])
    func restoresBackup(isMissing: Bool) async throws {
        let database = makeDatabase(keepsBackup: true)
        try await insert("a", into: database)
        try await database.backUp()
        try await insert("b", into: database)
        if isMissing { try FileManager.default.removeItem(atPath: path) } else { try damage(path) }
        #expect(try await names(in: database) == ["a"])
    }

    @Test("does not replace a good backup by a damaged file")
    func protectsBackup() async throws {
        let database = makeDatabase(keepsBackup: true)
        try await insert("a", into: database)
        try await database.backUp()
        for index in 0..<200 { try await insert("item \(index) " + String(repeating: "x", count: 100), into: database) }
        // The header remains valid, so the damage only shows in a complete check.
        var contents = try Data(contentsOf: URL(filePath: path))
        let end = contents.count - 100
        contents.replaceSubrange((end - 3000)..<end, with: Data(repeating: 0xAB, count: 3000))
        try contents.write(to: URL(filePath: path))
        try await database.backUp()
        #expect(try await names(in: database) == ["a"])
    }

    @Test("starts with an empty file if the backup is damaged as well")
    func survivesDamagedBackup() async throws {
        let database = makeDatabase(keepsBackup: true)
        try await insert("a", into: database)
        try await database.backUp()
        try damage(path)
        try damage(path + "-backup")
        #expect(try await names(in: database) == [])
    }

    @Test("keeps the file and replaces the backup if only the backup is damaged")
    func replacesDamagedBackup() async throws {
        let database = makeDatabase(keepsBackup: true)
        try await insert("a", into: database)
        try await database.backUp()
        try damage(path + "-backup")
        try await insert("b", into: database)
        try await database.backUp()
        #expect(try await names(in: database) == ["a", "b"])
        try damage(path)
        #expect(try await names(in: database) == ["a", "b"])
    }

    @Test("does not take a copy for complete if the other file is locked")
    func reportsLockedCopy() async throws {
        let copy = try SQLiteConnection(folder.path("copy.sqlite"))
        let other = try SQLiteConnection(folder.path("copy.sqlite"))
        try other.execute("BEGIN IMMEDIATE")
        let database = makeDatabase()
        try await insert("a", into: database)
        let error = #expect(throws: DatabaseError.self) { try SQLiteConnection(path).copy(to: copy) }
        #expect(error?.description == "database is locked")
        try other.execute("COMMIT")
        try SQLiteConnection(path).copy(to: copy)
        #expect(try copy.query("SELECT name FROM item") { $0.text(0) } == ["a"])
    }

    @Test("notices that another process has replaced the file")
    func reopensReplacedFile() async throws {
        let (app, widget) = (makeDatabase(), makeDatabase())
        await app.resume()
        await widget.resume()
        try await insert("a", into: app)
        #expect(try await names(in: widget) == ["a"])
        for file in try FileManager.default.contentsOfDirectory(at: folder.url, includingPropertiesForKeys: nil) {
            try FileManager.default.removeItem(at: file)
        }
        try await insert("b", into: app)
        #expect(try await names(in: widget) == ["b"])
    }
}
