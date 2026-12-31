import Foundation

/// A SQLite database that the app and its widget extension share.
///
/// iOS terminates a suspended app that holds a lock on a file in a shared container. The file is therefore only open during an
/// access. Between ``resume()`` and ``suspend()`` it remains open, which is faster.
actor Database {
    private let path: String
    private let schema: [String]
    private let keepsBackup: Bool
    private let executor: any SerialExecutor
    private var connection: SQLiteConnection?
    /// Whether the connection keeps all others from the file.
    private var isExclusive = false
    /// The number of calls of ``resume()`` without one of ``suspend()``.
    private var activityCount = 0

    // SQLite blocks its thread, which the shared pool of Swift is not made for.
    nonisolated var unownedExecutor: UnownedSerialExecutor { executor.asUnownedSerialExecutor() }

    private var backupPath: String { path + "-backup" }

    /// - Parameters:
    ///   - path: The path of the file. Its folder must exist.
    ///   - schema: SQL that creates the tables. Each element upgrades the database by one version, so append to a schema that
    ///     has been released and never change it.
    ///   - keepsBackup: Whether a damaged file is replaced by its last backup instead of an empty one.
    ///   - executor: Where the database works, or `nil` for a queue of its own.
    init(
        path: String,
        schema: [String],
        keepsBackup: Bool = false,
        executor: (any SerialExecutor)? = nil
    ) {
        self.path = path
        self.schema = schema
        self.keepsBackup = keepsBackup
        self.executor = executor ?? SerialQueueExecutor("database")
    }

    // MARK: Access

    func read<Value: Sendable>(_ body: @Sendable (SQLiteConnection) throws -> Value) throws -> Value {
        try perform(body)
    }

    /// Runs `body` in a transaction, which is rolled back if it throws.
    func write<Value: Sendable>(_ body: @Sendable (SQLiteConnection) throws -> Value) throws -> Value {
        try perform { try $0.transaction(body) }
    }

    /// Keeps the file open until the same number of calls of ``suspend()``.
    func resume() { activityCount += 1 }

    func suspend() {
        activityCount -= 1
        closeIfNecessary()
    }

    private func closeIfNecessary() { if activityCount == 0 || isExclusive { connection = nil } }

    /// Replaces a damaged file and tries again.
    private func perform<Value>(_ body: (SQLiteConnection) throws -> Value) throws -> Value {
        defer { closeIfNecessary() }
        do {
            return try body(openConnection())
        } catch let error as DatabaseError where error.isDamage {
            connection = nil
            // If the process ends in between, the log of the old file must not remain, because it does not match a new one.
            for file in [path + "-wal", path + "-shm", path] where FileManager.default.fileExists(atPath: file) {
                try FileManager.default.removeItem(atPath: file)
            }
            return try body(openConnection())
        }
    }

    // MARK: Opening

    private func openConnection() throws -> SQLiteConnection {
        // The other process may have found the file damaged and replaced it.
        if let connection, !connection.hasBeenReplaced { return connection }
        connection = nil
        let new = try makeConnection()
        // With a write-ahead log this can lose the last seconds in a power failure, but never damages the file.
        try new.execute("PRAGMA synchronous = NORMAL")
        // Stored locations must not survive in unused pages after they have been deleted.
        try new.execute("PRAGMA secure_delete = ON")
        if keepsBackup, try new.userVersion == 0 { try restoreBackup(into: new) }
        try new.migrate(to: schema)
        connection = new
        return new
    }

    private func makeConnection() throws -> SQLiteConnection {
        do {
            let new = try SQLiteConnection(path)
            try new.execute("PRAGMA journal_mode = WAL")
            isExclusive = false
            return new
        } catch let error as DatabaseError where error.isFileError {
            // When the device is full, there is no space for the memory that the processes share. A process that has the file for
            // itself does not need it, and can at least read.
            let new = try SQLiteConnection(path, .readWrite)
            try new.execute("PRAGMA locking_mode = EXCLUSIVE")
            try new.execute("PRAGMA journal_mode = WAL")
            isExclusive = true
            return new
        }
    }

    // MARK: Backup

    /// Checks the file and copies it to the backup.
    func backUp() throws {
        defer { closeIfNecessary() }
        try perform { try $0.checkIntegrity() }
        // The old backup remains until the new one is complete. An error is not a reason to replace the file itself.
        let newBackupPath = backupPath + "-new"
        if FileManager.default.fileExists(atPath: newBackupPath) {
            try FileManager.default.removeItem(atPath: newBackupPath)
        }
        try openConnection().copy(to: SQLiteConnection(newBackupPath))
        guard rename(newBackupPath, backupPath) == 0 else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: backupPath])
        }
    }

    private func restoreBackup(into connection: SQLiteConnection) throws {
        guard let backup = try? SQLiteConnection(backupPath, .readWrite) else { return }
        do {
            try backup.checkIntegrity()
            try backup.copy(to: connection)
        } catch let error as DatabaseError where error.isDamage {
            // Neither the file nor its backup can be read. The app starts again with an empty database.
        }
    }
}
