import Foundation

#if canImport(SQLite3)
import SQLite3
#else
import CSQLite
#endif

struct DatabaseError: Error, Sendable, Hashable, CustomStringConvertible {
    /// The extended result code of SQLite.
    let code: Int32
    let description: String

    private var primaryCode: Int32 { code & 0xFF }
    var isDamage: Bool { primaryCode == SQLITE_CORRUPT || primaryCode == SQLITE_NOTADB }
    /// Whether a file could not be created, read or written.
    var isFileError: Bool { primaryCode == SQLITE_IOERR || primaryCode == SQLITE_CANTOPEN }
}

/// A connection to a SQLite database. Only a ``Database`` creates one, and it must not leave the closure it is passed to.
final class SQLiteConnection {
    enum Value: Sendable {
        case integer(Int)
        case real(Double)
        case text(String)
        case blob(Data)
        case null
    }

    private let handle: OpaquePointer
    /// Compiling a statement takes longer than running it, so each one is compiled once.
    private var statements: [String: OpaquePointer] = [:]

    enum Mode {
        case readOnly
        /// Fails if the file does not exist.
        case readWrite
        case create

        fileprivate var flags: Int32 {
            switch self {
            case .readOnly: SQLITE_OPEN_READONLY
            case .readWrite: SQLITE_OPEN_READWRITE
            case .create: SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
            }
        }
    }

    init(_ path: String, _ mode: Mode = .create) throws {
        var handle: OpaquePointer?
        let code = sqlite3_open_v2(path, &handle, mode.flags | SQLITE_OPEN_NOMUTEX, nil)
        guard code == SQLITE_OK, let handle else {
            // SQLite returns a handle even for most failures, and it has to be closed.
            sqlite3_close_v2(handle)
            throw DatabaseError(code: code, description: String(cString: sqlite3_errstr(code)))
        }
        self.handle = handle
        sqlite3_extended_result_codes(handle, 1)
        // The app and the widget wait for each other instead of failing.
        sqlite3_busy_timeout(handle, 4000)
        // Apple's build of SQLite keeps the write-ahead log after the last connection has been closed. Deleted locations could
        // still be in it.
        var keepsLog: Int32 = 0
        sqlite3_file_control(handle, "main", SQLITE_FCNTL_PERSIST_WAL, &keepsLog)
    }

    deinit {
        for statement in statements.values { sqlite3_finalize(statement) }
        sqlite3_close_v2(handle)
    }

    private func check(_ code: Int32) throws {
        guard code != SQLITE_OK else { return }
        throw DatabaseError(code: code, description: String(cString: sqlite3_errmsg(handle)))
    }

    // MARK: Statements

    func execute(_ sql: String, _ parameters: [Value] = []) throws { try forEachRow(of: sql, parameters) { _ in } }

    func query<Element>(
        _ sql: String,
        _ parameters: [Value] = [],
        row: (Row) throws -> Element
    ) throws -> [Element] {
        var result: [Element] = []
        try forEachRow(of: sql, parameters) { result.append(try row($0)) }
        return result
    }

    /// Runs several statements without parameters.
    func execute(script: String) throws { try check(sqlite3_exec(handle, script, nil, nil, nil)) }

    func forEachRow(of sql: String, _ parameters: [Value], _ body: (Row) throws -> Void) throws {
        let statement = try prepare(sql)
        defer {
            sqlite3_reset(statement)
            sqlite3_clear_bindings(statement)
        }
        for (index, parameter) in parameters.enumerated() { try bind(parameter, at: Int32(index + 1), of: statement) }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: try body(Row(statement: statement))
            case SQLITE_DONE: return
            case let code: try check(code)
            }
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        if let cached = statements[sql] { return cached }
        var statement: OpaquePointer?
        try check(sqlite3_prepare_v3(handle, sql, -1, UInt32(SQLITE_PREPARE_PERSISTENT), &statement, nil))
        guard let statement else { preconditionFailure("The SQL is empty.") }
        statements[sql] = statement
        return statement
    }

    private func bind(_ value: Value, at position: Int32, of statement: OpaquePointer) throws {
        // `SQLITE_TRANSIENT`: SQLite copies the bytes before the call returns.
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        switch value {
        case .integer(let number): try check(sqlite3_bind_int64(statement, position, Int64(number)))
        case .real(let number): try check(sqlite3_bind_double(statement, position, number))
        case .text(let text): try check(sqlite3_bind_text(statement, position, text, -1, transient))
        case .null: try check(sqlite3_bind_null(statement, position))
        // An empty buffer has no address, which SQLite would store as NULL.
        case .blob(let data) where data.isEmpty: try check(sqlite3_bind_zeroblob(statement, position, 0))
        case .blob(let data):
            try data.withUnsafeBytes { bytes in
                try check(sqlite3_bind_blob64(statement, position, bytes.baseAddress, UInt64(bytes.count), transient))
            }
        }
    }

    /// A row of a result. It is only valid in the closure it is passed to.
    struct Row {
        fileprivate let statement: OpaquePointer

        var columnCount: Int32 { sqlite3_column_count(statement) }

        func isNull(_ column: Int32) -> Bool { sqlite3_column_type(statement, column) == SQLITE_NULL }

        func integer(_ column: Int32) -> Int { Int(sqlite3_column_int64(statement, column)) }

        func real(_ column: Int32) -> Double { sqlite3_column_double(statement, column) }

        func text(_ column: Int32) -> String {
            sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
        }

        func blob(_ column: Int32) -> Data {
            // The size is only defined after the pointer has been fetched.
            guard let start = sqlite3_column_blob(statement, column) else { return Data() }
            return Data(bytes: start, count: Int(sqlite3_column_bytes(statement, column)))
        }
    }

    // MARK: Transactions

    func transaction<Result>(_ body: (SQLiteConnection) throws -> Result) throws -> Result {
        // A plain BEGIN takes the write lock late, and can fail when half of the work is done.
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try body(self)
            try execute("COMMIT")
            return result
        } catch {
            // SQLite has already rolled back by itself after some errors, such as a full disk.
            if sqlite3_get_autocommit(handle) == 0 { try? execute("ROLLBACK") }
            throw error
        }
    }

    // MARK: Schema

    /// The number of schema versions that the database has been upgraded to. 0 in a new file.
    var userVersion: Int {
        get throws { try query("PRAGMA user_version") { $0.integer(0) }.first ?? 0 }
    }

    func migrate(to schema: [String]) throws {
        guard try userVersion < schema.count else { return }
        try transaction { connection in
            // The other process may have upgraded the file while this one waited for the lock.
            for version in try connection.userVersion..<schema.count { try connection.execute(script: schema[version]) }
            try connection.execute("PRAGMA user_version = \(schema.count)")
        }
    }

    // MARK: File

    /// Whether the file has been deleted or replaced since it was opened.
    var hasBeenReplaced: Bool {
        var hasMoved: Int32 = 0
        return sqlite3_file_control(handle, "main", SQLITE_FCNTL_HAS_MOVED, &hasMoved) == SQLITE_OK && hasMoved != 0
    }

    /// The size of the contents in bytes. The file itself does not become smaller when something is deleted.
    var usedSize: Int {
        get throws {
            func value(_ name: String) throws -> Int { try query("PRAGMA \(name)") { $0.integer(0) }.first ?? 0 }
            return try (value("page_count") - value("freelist_count")) * value("page_size")
        }
    }

    func checkIntegrity() throws {
        let problems = try query("PRAGMA quick_check(1)") { $0.text(0) }
        guard problems == ["ok"] else {
            throw DatabaseError(code: SQLITE_CORRUPT, description: problems.first ?? "no result")
        }
    }

    /// Replaces the contents of another database by those of this one in a single transaction.
    func copy(to other: SQLiteConnection) throws {
        guard let backup = sqlite3_backup_init(other.handle, "main", handle, "main") else {
            return try other.check(sqlite3_errcode(other.handle))
        }
        let result = sqlite3_backup_step(backup, -1)
        try other.check(sqlite3_backup_finish(backup))
        // The second call does not report that one of the databases was locked.
        if result != SQLITE_DONE { try other.check(result) }
    }
}
