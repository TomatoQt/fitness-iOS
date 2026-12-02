import Foundation

public final class Database {
    let db: SQLiteDB
    public let path: String

    public init(path: String) throws {
        self.path = path
        self.db = try SQLiteDB(path: path)
        try migrate()
        try db.exec(schemaSQL)
        if try db.scalarInt("SELECT 1 FROM exercises LIMIT 1") == nil {
            for (name, category, ratio) in defaultExercises {
                try db.run(
                    "INSERT INTO exercises(name, category, bw_ratio) VALUES (?, ?, ?)",
                    params: [name, category, ratio]
                )
            }
        }
        try db.exec("PRAGMA user_version = \(targetSchemaVersion)")
    }

    public func schemaVersion() throws -> Int {
        try db.scalarInt("PRAGMA user_version") ?? 0
    }

    private func migrate() throws {
        let version = try schemaVersion()
        guard version < targetSchemaVersion else { return }
        _ = try db.transaction {
            if version < 1 {
                try migrateToV1()
            }
            try db.exec("PRAGMA user_version = \(targetSchemaVersion)")
        }
    }

    private func migrateToV1() throws {
        let info = try db.query("PRAGMA table_info(exercises)")
        let columns = Set(info.compactMap { $0["name"]?.textValue })
        if columns.isEmpty || columns.contains("bw_ratio") {
            return
        }
        try db.exec("ALTER TABLE exercises ADD COLUMN bw_ratio REAL NOT NULL DEFAULT 0")
        for (name, category, ratio) in defaultExercises where ratio != 0 {
            try db.run(
                "INSERT OR IGNORE INTO exercises(name, category) VALUES (?, ?)",
                params: [name, category]
            )
            try db.run(
                "UPDATE exercises SET bw_ratio = ? WHERE name = ?",
                params: [ratio, name]
            )
        }
    }

    public func close() {
        db.close()
    }
}
