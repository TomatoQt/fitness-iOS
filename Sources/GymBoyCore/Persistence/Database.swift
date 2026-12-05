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
                let muscles = builtinExerciseMuscles[name]
                try db.run(
                    """
                    INSERT INTO exercises(name, category, bw_ratio, increment_kg, primary_muscle, secondary_muscle)
                    VALUES (?, ?, ?, ?, ?, ?)
                    """,
                    params: [
                        name,
                        category,
                        ratio,
                        defaultIncrementKg,
                        muscles?.primary ?? defaultPrimaryMuscle(name: name, category: category),
                        muscles?.secondary as String?,
                    ]
                )
            }
        }
        try ensureDefaultPinnedLifts()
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
            if version < 2 {
                try migrateToV2()
            }
            try db.exec("PRAGMA user_version = \(targetSchemaVersion)")
        }
    }

    private func addColumn(table: String, name: String, definition: String) throws -> Bool {
        let info = try db.query("PRAGMA table_info(\(table))")
        let columns = Set(info.compactMap { $0["name"]?.textValue })
        if columns.isEmpty || columns.contains(name) { return false }
        try db.exec("ALTER TABLE \(table) ADD COLUMN \(name) \(definition)")
        return true
    }

    private func migrateToV2() throws {
        _ = try addColumn(table: "sets", name: "is_warmup", definition: "INTEGER NOT NULL DEFAULT 0")
        _ = try addColumn(table: "sets", name: "rir", definition: "INTEGER")
        _ = try addColumn(table: "exercises", name: "increment_kg", definition: "REAL NOT NULL DEFAULT 2.5")
        let addedPrimary = try addColumn(
            table: "exercises",
            name: "primary_muscle",
            definition: "TEXT NOT NULL DEFAULT ''"
        )
        _ = try addColumn(table: "exercises", name: "secondary_muscle", definition: "TEXT")
        if addedPrimary {
            try backfillMuscles()
        }
        let addedMin = try addColumn(table: "plan_items", name: "reps_min", definition: "INTEGER NOT NULL DEFAULT 0")
        let addedMax = try addColumn(table: "plan_items", name: "reps_max", definition: "INTEGER NOT NULL DEFAULT 0")
        if addedMin || addedMax {
            try db.exec(
                """
                UPDATE plan_items
                SET reps_min = CASE WHEN reps_min = 0 THEN reps ELSE reps_min END,
                    reps_max = CASE WHEN reps_max = 0 THEN reps ELSE reps_max END
                """
            )
        }
    }

    private func backfillMuscles() throws {
        let rows = try db.query("SELECT id, name, category FROM exercises")
        for row in rows {
            guard let id = row["id"]?.intValue,
                  let name = row["name"]?.textValue,
                  let category = row["category"]?.textValue else { continue }
            let muscles = builtinExerciseMuscles[name]
            let primary = muscles?.primary ?? defaultPrimaryMuscle(name: name, category: category)
            try db.run(
                "UPDATE exercises SET primary_muscle = ?, secondary_muscle = ? WHERE id = ?",
                params: [primary, muscles?.secondary as String?, id]
            )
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
