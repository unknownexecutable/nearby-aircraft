import Foundation

extension SQLiteConnection {
    /// The table for the methods of this extension.
    static let valueTable = "CREATE TABLE value(key TEXT PRIMARY KEY, json BLOB NOT NULL) WITHOUT ROWID"

    /// Returns `nil` if there is no value, or if an older version of the app has stored it in a form that is not supported.
    func value<Value: Decodable>(_ type: Value.Type, for key: String) throws -> Value? {
        let json = try query("SELECT json FROM value WHERE key = ?", [.text(key)]) { $0.blob(0) }.first
        return json.flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    /// Stores a value, or removes it if it is `nil`.
    func setValue(_ value: (some Encodable)?, for key: String) throws {
        guard let value else { return try execute("DELETE FROM value WHERE key = ?", [.text(key)]) }
        try execute("INSERT OR REPLACE INTO value VALUES (?, ?)", [.text(key), .blob(try JSONEncoder().encode(value))])
    }
}
