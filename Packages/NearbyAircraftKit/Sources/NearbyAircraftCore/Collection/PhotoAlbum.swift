import Foundation

/// The photos that the user has taken of aircraft, one for the card of each type.
public actor PhotoAlbum {
    /// What is known about a photo without loading it.
    public struct Caption: Sendable, Hashable {
        public let date: Date
        /// The registration of the aircraft, or the name of its flight if that is unknown.
        public let aircraft: String

        package init(date: Date, aircraft: String) {
            self.date = date
            self.aircraft = aircraft
        }
    }

    /// `nil` until they have been loaded.
    package nonisolated let captions = AsyncCurrentValue<[ShortCode: Caption]?>(nil)

    private let database: Database
    private let environment: CoreEnvironment

    static let schema = """
        CREATE TABLE photo(type TEXT PRIMARY KEY, date REAL NOT NULL, aircraft TEXT NOT NULL, picture BLOB NOT NULL);
        """

    init(database: Database, environment: CoreEnvironment) {
        self.database = database
        self.environment = environment
    }

    package func load() async {
        guard captions.value == nil else { return }
        do {
            try await loadCaptions()
        } catch {
            environment.logError("The photos cannot be loaded: \(error)")
        }
    }

    private func loadCaptions() async throws {
        let captions = try await database.read { connection in
            try connection.query("SELECT type, date, aircraft FROM photo") { row in
                (
                    ShortCode(row.text(0)),
                    Caption(date: Date(timeIntervalSince1970: row.real(1)), aircraft: row.text(2))
                )
            }
        }
        self.captions.sendIfChanged(Dictionary(captions) { first, _ in first })
    }

    /// Returns the file with the photo of a type, or `nil` if there is none.
    public func picture(of type: ShortCode) async throws -> Data? {
        try await database.read { connection in
            try connection.query("SELECT picture FROM photo WHERE type = ?", [.text(type.string)]) { $0.blob(0) }.first
        }
    }

    /// Adds a photo, or replaces the one of the same type.
    package func setPicture(_ picture: Data, _ caption: Caption, of type: ShortCode) async throws {
        try await database.write { connection in
            try connection.execute(
                "INSERT OR REPLACE INTO photo VALUES (?, ?, ?, ?)",
                [
                    .text(type.string), .real(caption.date.timeIntervalSince1970), .text(caption.aircraft),
                    .blob(picture),
                ]
            )
        }
        try await loadCaptions()
    }

    public func removePicture(of type: ShortCode) async throws {
        try await database.write { connection in
            try connection.execute("DELETE FROM photo WHERE type = ?", [.text(type.string)])
        }
        try await loadCaptions()
    }
}
