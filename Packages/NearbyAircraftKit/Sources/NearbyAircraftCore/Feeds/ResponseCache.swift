import Foundation

extension SQLiteConnection {
    /// The tables that a ``RequestGateway`` needs in its database.
    static let gatewayTables =
        valueTable + "; CREATE TABLE response(url TEXT PRIMARY KEY, date REAL NOT NULL, body BLOB NOT NULL)"

    private static let maximumResponseAge: TimeInterval = 60 * 86_400
    private static let deletionCountKey = "responseDeletionCount"

    /// How often all responses have been deleted.
    var responseDeletionCount: Int { get throws { try value(Int.self, for: Self.deletionCountKey) ?? 0 } }

    func storedResponse(for url: URL) throws -> (date: Date, body: Data)? {
        try query("SELECT date, body FROM response WHERE url = ?", [.text(url.absoluteString)]) {
            (Date(timeIntervalSince1970: $0.real(0)), $0.blob(1))
        }.first
    }

    /// Stores a response, unless all responses have been deleted since the request.
    ///
    /// - Parameter deletionCount: The value of ``responseDeletionCount`` before the request.
    func storeResponse(_ body: Data, for url: URL, at date: Date, deletionCount: Int) throws {
        // The user may have withdrawn the permission for the location that is part of the URL.
        guard try responseDeletionCount == deletionCount else { return }
        try execute(
            "INSERT OR REPLACE INTO response VALUES (?, ?, ?)",
            [.text(url.absoluteString), .real(date.timeIntervalSince1970), .blob(body)]
        )
        try execute(
            "DELETE FROM response WHERE date < ?",
            [.real(date.timeIntervalSince1970 - Self.maximumResponseAge)]
        )
    }

    func deleteResponses() throws {
        try setValue(responseDeletionCount + 1, for: Self.deletionCountKey)
        try execute("DELETE FROM response")
    }
}
