import Foundation

/// 避免与 `Database.schemaVersion()` 方法名冲突。
private let targetSchemaVersion = schemaVersion
private let targetBackupVersion = backupVersion

private let schemaSQL = """
CREATE TABLE IF NOT EXISTS exercises (
    id       INTEGER PRIMARY KEY AUTOINCREMENT,
    name     TEXT NOT NULL UNIQUE,
    category TEXT NOT NULL DEFAULT '其他',
    bw_ratio REAL NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS records (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    train_date  TEXT NOT NULL,
    exercise_id INTEGER NOT NULL REFERENCES exercises(id),
    note        TEXT NOT NULL DEFAULT '',
    created_at  TEXT NOT NULL DEFAULT (datetime('now', 'localtime'))
);
CREATE TABLE IF NOT EXISTS sets (
    id        INTEGER PRIMARY KEY AUTOINCREMENT,
    record_id INTEGER NOT NULL REFERENCES records(id) ON DELETE CASCADE,
    set_no    INTEGER NOT NULL,
    reps      INTEGER NOT NULL,
    weight    REAL NOT NULL
);
CREATE TABLE IF NOT EXISTS body_weights (
    measure_date TEXT PRIMARY KEY,
    weight       REAL NOT NULL
);
CREATE TABLE IF NOT EXISTS settings (
    key   TEXT PRIMARY KEY,
    value TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS plans (
    id   INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE
);
CREATE TABLE IF NOT EXISTS plan_items (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    plan_id     INTEGER NOT NULL REFERENCES plans(id) ON DELETE CASCADE,
    weekday     INTEGER NOT NULL CHECK (weekday BETWEEN 0 AND 6),
    position    INTEGER NOT NULL,
    exercise_id INTEGER NOT NULL REFERENCES exercises(id),
    sets        INTEGER NOT NULL,
    reps        INTEGER NOT NULL,
    weight      REAL
);
CREATE INDEX IF NOT EXISTS idx_records_date ON records(train_date);
CREATE INDEX IF NOT EXISTS idx_plan_items_plan ON plan_items(plan_id, weekday, position);
CREATE INDEX IF NOT EXISTS idx_records_exercise ON records(exercise_id);
CREATE INDEX IF NOT EXISTS idx_sets_record ON sets(record_id);
"""

public struct ImportRecordItem: Sendable {
    public var trainDate: String
    public var exercise: String
    public var category: String?
    public var note: String
    public var sets: [SetEntry]

    public init(
        trainDate: String,
        exercise: String,
        category: String? = nil,
        note: String = "",
        sets: [SetEntry]
    ) {
        self.trainDate = trainDate
        self.exercise = exercise
        self.category = category
        self.note = note
        self.sets = sets
    }
}

public struct BackupDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var profile: Profile
    public var exercises: [Exercise]
    public var bodyWeights: [BodyWeight]
    public var records: [BackupRecord]
    public var plans: [Plan]
    public var appVersion: String?
    public var exportedAt: String?

    public struct Profile: Codable, Equatable, Sendable {
        public var heightCm: Double?
        enum CodingKeys: String, CodingKey {
            case heightCm = "height_cm"
        }
    }

    public struct Exercise: Codable, Equatable, Sendable {
        public var name: String
        public var category: String
        public var bwRatio: Double
        enum CodingKeys: String, CodingKey {
            case name, category
            case bwRatio = "bw_ratio"
        }
    }

    public struct BodyWeight: Codable, Equatable, Sendable {
        public var date: String
        public var weight: Double
    }

    public struct BackupSet: Codable, Equatable, Sendable {
        public var reps: Int
        public var weight: Double
    }

    public struct BackupRecord: Codable, Equatable, Sendable {
        public var date: String
        public var exercise: String
        public var note: String
        public var sets: [BackupSet]
    }

    public struct PlanItemBackup: Codable, Equatable, Sendable {
        public var exercise: String
        public var sets: Int
        public var reps: Int
        public var weight: Double?
    }

    public struct Plan: Codable, Equatable, Sendable {
        public var name: String
        public var active: Bool
        public var week: [[PlanItemBackup]]
    }

    enum CodingKeys: String, CodingKey {
        case format, version, profile, exercises, records, plans
        case bodyWeights = "body_weights"
        case appVersion = "app_version"
        case exportedAt = "exported_at"
    }
}

/// 当天或之前最近一次的体重；若训练早于第一次称重，则用第一次的体重。
func weightOn(history: [(String, Double)], day: String) -> Double? {
    guard !history.isEmpty else { return nil }
    let dates = history.map(\.0)
    var index = dates.firstIndex { $0 > day }.map { $0 - 1 } ?? (dates.count - 1)
    if index < 0 { index = 0 }
    return history[index].1
}

func validateSets(_ sets: [SetEntry], bodyweight: Bool) throws -> [SetEntry] {
    var result: [SetEntry] = []
    for (i, s) in sets.enumerated() {
        let reps = s.reps
        let weight = s.weight
        if reps <= 0 {
            throw GymBoyError.message("第 \(i + 1) 组的次数必须大于 0")
        }
        if weight < 0 && !bodyweight {
            throw GymBoyError.message("第 \(i + 1) 组的重量不能为负数（只有自重动作可以用负数表示助力）")
        }
        result.append(SetEntry(reps: reps, weight: weight))
    }
    if result.isEmpty {
        throw GymBoyError.message("至少需要一组数据")
    }
    return result
}

func validatePlanItem(_ item: PlanItem, bodyweight: Bool) throws -> PlanItem {
    let sets = item.sets
    let reps = item.reps
    if !(1...50).contains(sets) {
        throw GymBoyError.message("“\(item.exercise)”的组数应在 1 ~ 50 之间")
    }
    if !(1...1000).contains(reps) {
        throw GymBoyError.message("“\(item.exercise)”的次数应在 1 ~ 1000 之间")
    }
    let weight = item.weight
    if let weight {
        let lower = bodyweight ? -300.0 : 0.0
        if !(lower...1000).contains(weight) {
            let hint = bodyweight ? "" : "（不能为负数）"
            throw GymBoyError.message("“\(item.exercise)”的目标重量超出范围\(hint)")
        }
    }
    return PlanItem(exercise: item.exercise, sets: sets, reps: reps, weight: weight)
}

public final class Database {
    private let db: SQLiteDB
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

    public func backupTo(path: String) throws {
        try db.backup(to: path)
    }

    // MARK: - Dump / Restore

    public func dump() throws -> BackupDocument {
        let active = try activePlanId()
        let exercises = try exerciseDetails().map {
            BackupDocument.Exercise(name: $0.0, category: $0.1, bwRatio: $0.2)
        }
        let bodyWeights = try listBodyWeights().map {
            BackupDocument.BodyWeight(date: $0.0, weight: $0.1)
        }
        let records = try getRecords().reversed().map { r in
            BackupDocument.BackupRecord(
                date: r.trainDate,
                exercise: r.exercise,
                note: r.note,
                sets: r.sets.map { BackupDocument.BackupSet(reps: $0.reps, weight: $0.weight) }
            )
        }
        let plans = try listPlans().map { planId, name -> BackupDocument.Plan in
            let week = try getPlanWeek(planId)
            let weekArrays = (0..<7).map { day in
                (week[day] ?? []).map {
                    BackupDocument.PlanItemBackup(
                        exercise: $0.exercise,
                        sets: $0.sets,
                        reps: $0.reps,
                        weight: $0.weight
                    )
                }
            }
            return BackupDocument.Plan(name: name, active: planId == active, week: weekArrays)
        }
        return BackupDocument(
            format: backupFormat,
            version: backupVersion,
            profile: .init(heightCm: try getHeight()),
            exercises: exercises,
            bodyWeights: bodyWeights,
            records: records,
            plans: plans,
            appVersion: nil,
            exportedAt: nil
        )
    }

    /// 从原始 JSON 对象恢复（用于校验残缺备份；解码失败时不改动数据库）。
    @discardableResult
    public func restore(jsonObject: [String: Any]) throws -> Int {
        guard (jsonObject["format"] as? String) == backupFormat else {
            throw GymBoyError.message("这不是 Gym Boy 的完整备份文件")
        }
        let versionNumber = (jsonObject["version"] as? Int)
            ?? (jsonObject["version"] as? NSNumber).map(\.intValue)
            ?? 0
        if versionNumber > targetBackupVersion {
            throw GymBoyError.message("该备份来自更新版本的 Gym Boy，请先升级程序")
        }
        let data: Data
        do {
            data = try JSONSerialization.data(withJSONObject: jsonObject)
        } catch {
            throw GymBoyError.message("备份文件内容不完整或已损坏（\(type(of: error)): \(error)）")
        }
        let doc: BackupDocument
        do {
            doc = try JSONDecoder().decode(BackupDocument.self, from: data)
        } catch {
            throw GymBoyError.message("备份文件内容不完整或已损坏（\(type(of: error)): \(error)）")
        }
        return try restore(doc)
    }

    @discardableResult
    public func restore(_ data: BackupDocument) throws -> Int {
        guard data.format == backupFormat else {
            throw GymBoyError.message("这不是 Gym Boy 的完整备份文件")
        }
        guard data.version <= targetBackupVersion else {
            throw GymBoyError.message("该备份来自更新版本的 Gym Boy，请先升级程序")
        }
        do {
            return try db.transaction {
                for table in ["plan_items", "plans", "sets", "records", "body_weights", "settings", "exercises"] {
                    try db.exec("DELETE FROM \(table)")
                }
                for e in data.exercises {
                    let name = e.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let ratio = e.bwRatio
                    if name.isEmpty || ratio < 0 || ratio > maxBwRatio {
                        throw GymBoyError.message("动作“\(name)”的名称或体重系数无效")
                    }
                    try db.run(
                        "INSERT INTO exercises(name, category, bw_ratio) VALUES (?, ?, ?)",
                        params: [name, e.category.isEmpty ? "其他" : e.category, ratio]
                    )
                }
                if let height = data.profile.heightCm {
                    try putHeight(height)
                }
                for b in data.bodyWeights {
                    try putBodyWeight(b.date, weight: b.weight)
                }
                for r in data.records {
                    let sets = r.sets.map { SetEntry(reps: $0.reps, weight: $0.weight) }
                    try insertRecord(r.date, exercise: r.exercise, sets: sets, note: r.note)
                }
                for p in data.plans {
                    try db.run("INSERT INTO plans(name) VALUES (?)", params: [try validatedPlanName(p.name)])
                    let planId = db.lastInsertRowId()
                    for (weekday, items) in p.week.enumerated() {
                        let planItems = items.map {
                            PlanItem(exercise: $0.exercise, sets: $0.sets, reps: $0.reps, weight: $0.weight)
                        }
                        try putPlanDay(planId, weekday: weekday, items: planItems)
                    }
                    if p.active {
                        try putSetting("active_plan_id", String(planId))
                    }
                }
                return data.records.count
            }
        } catch let error as GymBoyError {
            throw error
        } catch {
            throw GymBoyError.message("备份文件内容不完整或已损坏（\(type(of: error)): \(error)）")
        }
    }

    // MARK: - Exercises

    public func exerciseDetails() throws -> [(String, String, Double)] {
        let rows = try db.query("SELECT name, category, bw_ratio FROM exercises")
        let order = Dictionary(uniqueKeysWithValues: categories.enumerated().map { ($1, $0) })
        return rows.compactMap { row -> (String, String, Double)? in
            guard let name = row["name"]?.textValue,
                  let category = row["category"]?.textValue,
                  let ratio = row["bw_ratio"]?.doubleValue else { return nil }
            return (name, category, ratio)
        }
        .sorted { a, b in
            let oa = order[a.1] ?? order.count
            let ob = order[b.1] ?? order.count
            if oa != ob { return oa < ob }
            return a.0 < b.0
        }
    }

    public func listExercises() throws -> [(String, String)] {
        try exerciseDetails().map { ($0.0, $0.1) }
    }

    public func exercisesWithRecords() throws -> [String] {
        let rows = try db.query(
            """
            SELECT e.name FROM exercises e
            JOIN records r ON r.exercise_id = e.id
            JOIN sets s ON s.record_id = r.id
            GROUP BY e.id
            ORDER BY (MAX(s.weight) > 0 OR e.bw_ratio > 0) DESC, COUNT(DISTINCT r.id) DESC, e.name
            """
        )
        return rows.compactMap { $0["name"]?.textValue }
    }

    public func exerciseCategory(_ name: String) throws -> String? {
        let rows = try db.query(
            "SELECT category FROM exercises WHERE name = ?",
            params: [name.trimmingCharacters(in: .whitespacesAndNewlines)]
        )
        return rows.first?["category"]?.textValue
    }

    public func exerciseRatio(_ name: String) throws -> Double {
        let rows = try db.query(
            "SELECT bw_ratio FROM exercises WHERE name = ?",
            params: [name.trimmingCharacters(in: .whitespacesAndNewlines)]
        )
        return rows.first?["bw_ratio"]?.doubleValue ?? 0
    }

    public func addExercise(_ name: String, category: String = "其他", bwRatio: Double = 0) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            throw GymBoyError.message("动作名称不能为空")
        }
        if bwRatio < 0 || bwRatio > maxBwRatio {
            throw GymBoyError.message("体重系数应在 0 ~ \(formatWeight(maxBwRatio)) 之间")
        }
        _ = try db.transaction {
            try db.run(
                """
                INSERT INTO exercises(name, category, bw_ratio) VALUES (?, ?, ?)
                ON CONFLICT(name) DO UPDATE SET category = excluded.category,
                                                bw_ratio = excluded.bw_ratio
                """,
                params: [name, category.isEmpty ? "其他" : category, bwRatio]
            )
        }
    }

    public func exerciseRecordCounts() throws -> [String: Int] {
        let rows = try db.query(
            """
            SELECT e.name, COUNT(*) AS n FROM records r
            JOIN exercises e ON e.id = r.exercise_id GROUP BY e.id
            """
        )
        var result: [String: Int] = [:]
        for row in rows {
            if let name = row["name"]?.textValue, let n = row["n"]?.intValue {
                result[name] = n
            }
        }
        return result
    }

    public func updateExercise(
        _ name: String,
        newName: String,
        category: String,
        bwRatio: Double,
        merge: Bool = false
    ) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let newName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        if newName.isEmpty {
            throw GymBoyError.message("动作名称不能为空")
        }
        if bwRatio < 0 || bwRatio > maxBwRatio {
            throw GymBoyError.message("体重系数应在 0 ~ \(formatWeight(maxBwRatio)) 之间")
        }
        let sourceRows = try db.query("SELECT id FROM exercises WHERE name = ?", params: [name])
        guard let sourceId = sourceRows.first?["id"]?.intValue else {
            throw GymBoyError.message("动作“\(name)”不存在")
        }
        let targetRows = try db.query("SELECT id FROM exercises WHERE name = ?", params: [newName])
        let targetId = targetRows.first?["id"]?.intValue
        _ = try db.transaction {
            if let targetId, targetId != sourceId {
                if !merge {
                    throw GymBoyError.message("已存在名为“\(newName)”的动作")
                }
                for table in ["records", "plan_items"] {
                    try db.run(
                        "UPDATE \(table) SET exercise_id = ? WHERE exercise_id = ?",
                        params: [targetId, sourceId]
                    )
                }
                try db.run("DELETE FROM exercises WHERE id = ?", params: [sourceId])
            } else {
                try db.run(
                    "UPDATE exercises SET name = ?, category = ?, bw_ratio = ? WHERE id = ?",
                    params: [newName, category.isEmpty ? "其他" : category, bwRatio, sourceId]
                )
            }
        }
    }

    public func deleteExercise(_ name: String) throws {
        let rows = try db.query(
            """
            SELECT COUNT(r.id) AS n FROM exercises e
            LEFT JOIN records r ON r.exercise_id = e.id WHERE e.name = ?
            """,
            params: [name]
        )
        if let n = rows.first?["n"]?.intValue, n > 0 {
            throw GymBoyError.message("“\(name)”已有 \(n) 条训练记录，无法删除")
        }
        let planRows = try db.query(
            """
            SELECT DISTINCT p.name FROM plan_items i JOIN plans p ON p.id = i.plan_id
            JOIN exercises e ON e.id = i.exercise_id WHERE e.name = ? ORDER BY p.id
            """,
            params: [name]
        )
        let plans = planRows.compactMap { $0["name"]?.textValue }
        if !plans.isEmpty {
            throw GymBoyError.message("“\(name)”已安排在训练计划“\(plans.joined(separator: "、"))”中，请先从计划中移除")
        }
        _ = try db.transaction {
            try db.run("DELETE FROM exercises WHERE name = ?", params: [name])
        }
    }

    private func exerciseId(_ name: String, category: String?) throws -> (Int, Double) {
        let rows = try db.query(
            "SELECT id, category, bw_ratio FROM exercises WHERE name = ?",
            params: [name]
        )
        if let row = rows.first,
           let id = row["id"]?.intValue,
           let ratio = row["bw_ratio"]?.doubleValue {
            if let category, let existing = row["category"]?.textValue, category != existing {
                try db.run("UPDATE exercises SET category = ? WHERE id = ?", params: [category, id])
            }
            return (id, ratio)
        }
        try db.run(
            "INSERT INTO exercises(name, category) VALUES (?, ?)",
            params: [name, category ?? "其他"]
        )
        return (db.lastInsertRowId(), 0)
    }

    // MARK: - Records

    @discardableResult
    public func saveRecord(
        _ trainDate: String,
        exercise: String,
        sets: [SetEntry],
        note: String = "",
        category: String? = nil,
        recordId: Int? = nil
    ) throws -> Int {
        let trainDate = try DateISO.validate(trainDate)
        let exercise = exercise.trimmingCharacters(in: .whitespacesAndNewlines)
        if exercise.isEmpty {
            throw GymBoyError.message("动作名称不能为空")
        }
        return try db.transaction {
            let (exId, ratio) = try exerciseId(exercise, category: category)
            let sets = try validateSets(sets, bodyweight: ratio > 0)
            let rid: Int
            if let recordId {
                let changes = try db.run(
                    "UPDATE records SET train_date = ?, exercise_id = ?, note = ? WHERE id = ?",
                    params: [trainDate, exId, note, recordId]
                )
                if changes == 0 {
                    throw GymBoyError.message("记录 #\(recordId) 不存在")
                }
                try db.run("DELETE FROM sets WHERE record_id = ?", params: [recordId])
                rid = recordId
            } else {
                try db.run(
                    "INSERT INTO records(train_date, exercise_id, note) VALUES (?, ?, ?)",
                    params: [trainDate, exId, note]
                )
                rid = db.lastInsertRowId()
            }
            for (i, s) in sets.enumerated() {
                try db.run(
                    "INSERT INTO sets(record_id, set_no, reps, weight) VALUES (?, ?, ?, ?)",
                    params: [rid, i + 1, s.reps, s.weight]
                )
            }
            return rid
        }
    }

    @discardableResult
    private func insertRecord(
        _ trainDate: String,
        exercise: String,
        sets: [SetEntry],
        note: String = "",
        category: String? = nil
    ) throws -> Int {
        let trainDate = try DateISO.validate(trainDate)
        let exercise = exercise.trimmingCharacters(in: .whitespacesAndNewlines)
        if exercise.isEmpty {
            throw GymBoyError.message("动作名称不能为空")
        }
        let (exId, ratio) = try exerciseId(exercise, category: category)
        let sets = try validateSets(sets, bodyweight: ratio > 0)
        try db.run(
            "INSERT INTO records(train_date, exercise_id, note) VALUES (?, ?, ?)",
            params: [trainDate, exId, note]
        )
        let recordId = db.lastInsertRowId()
        for (i, s) in sets.enumerated() {
            try db.run(
                "INSERT INTO sets(record_id, set_no, reps, weight) VALUES (?, ?, ?, ?)",
                params: [recordId, i + 1, s.reps, s.weight]
            )
        }
        return recordId
    }

    private static func recordFingerprint(
        trainDate: String,
        exercise: String,
        sets: [SetEntry]
    ) throws -> String {
        let date = try DateISO.validate(trainDate)
        let name = exercise.trimmingCharacters(in: .whitespacesAndNewlines)
        let setsKey = sets.map { "\($0.reps):\($0.weight)" }.joined(separator: ",")
        return "\(date)|\(name)|\(setsKey)"
    }

    @discardableResult
    public func importRecords(
        _ items: [ImportRecordItem],
        skipDuplicates: Bool = false
    ) throws -> (imported: Int, skipped: Int) {
        var seen = Set<String>()
        if skipDuplicates && !items.isEmpty {
            let dates = try items.map { try DateISO.validate($0.trainDate) }
            if let minDate = dates.min(), let maxDate = dates.max() {
                for r in try getRecords(start: minDate, end: maxDate) {
                    seen.insert(try Self.recordFingerprint(
                        trainDate: r.trainDate, exercise: r.exercise, sets: r.sets
                    ))
                }
            }
        }
        var imported = 0
        var skipped = 0
        try db.transaction {
            for item in items {
                if skipDuplicates {
                    let key = try Self.recordFingerprint(
                        trainDate: item.trainDate, exercise: item.exercise, sets: item.sets
                    )
                    if seen.contains(key) {
                        skipped += 1
                        continue
                    }
                    seen.insert(key)
                }
                try insertRecord(
                    item.trainDate,
                    exercise: item.exercise,
                    sets: item.sets,
                    note: item.note,
                    category: item.category
                )
                imported += 1
            }
        }
        return (imported, skipped)
    }

    public func deleteRecord(_ recordId: Int) throws {
        _ = try db.transaction {
            try db.run("DELETE FROM records WHERE id = ?", params: [recordId])
        }
    }

    public func getRecord(_ recordId: Int) throws -> Record? {
        try getRecords(recordId: recordId).first
    }

    public func getRecords(
        exercise: String? = nil,
        start: String? = nil,
        end: String? = nil,
        recordId: Int? = nil
    ) throws -> [Record] {
        var whereParts: [String] = []
        var params: [any Bindable] = []
        if let exercise {
            whereParts.append("e.name = ?")
            params.append(exercise)
        }
        if let start {
            whereParts.append("r.train_date >= ?")
            params.append(start)
        }
        if let end {
            whereParts.append("r.train_date <= ?")
            params.append(end)
        }
        if let recordId {
            whereParts.append("r.id = ?")
            params.append(recordId)
        }
        let clause = whereParts.isEmpty ? "" : "WHERE " + whereParts.joined(separator: " AND ")
        let base = "FROM records r JOIN exercises e ON e.id = r.exercise_id " + clause

        var records: [Int: Record] = [:]
        var order: [Int] = []
        let recordRows = try db.query(
            """
            SELECT r.id, r.train_date, r.note, e.name, e.category, e.bw_ratio \(base)
            ORDER BY r.train_date DESC, r.id DESC
            """,
            params: params
        )
        for row in recordRows {
            guard let id = row["id"]?.intValue,
                  let trainDate = row["train_date"]?.textValue,
                  let name = row["name"]?.textValue,
                  let category = row["category"]?.textValue,
                  let note = row["note"]?.textValue,
                  let bwRatio = row["bw_ratio"]?.doubleValue else { continue }
            records[id] = Record(
                id: id,
                trainDate: trainDate,
                exercise: name,
                category: category,
                note: note,
                bwRatio: bwRatio
            )
            order.append(id)
        }

        let setRows = try db.query(
            """
            SELECT s.record_id, s.reps, s.weight FROM sets s
            JOIN records r ON r.id = s.record_id JOIN exercises e ON e.id = r.exercise_id
            \(clause) ORDER BY s.record_id, s.set_no
            """,
            params: params
        )
        for row in setRows {
            guard let rid = row["record_id"]?.intValue,
                  let reps = row["reps"]?.intValue,
                  let weight = row["weight"]?.doubleValue else { continue }
            records[rid]?.sets.append(SetEntry(reps: reps, weight: weight))
        }

        if records.values.contains(where: \.isBodyweight) {
            let history = try listBodyWeights()
            for id in order {
                guard var r = records[id], r.isBodyweight else { continue }
                r.bodyWeight = weightOn(history: history, day: r.trainDate)
                records[id] = r
            }
        }
        return order.compactMap { records[$0] }
    }

    public func lastRecord(
        _ exercise: String,
        before: String? = nil,
        excludeId: Int? = nil
    ) throws -> Record? {
        var sql = """
        SELECT r.id FROM records r JOIN exercises e ON e.id = r.exercise_id
        WHERE e.name = ?
        """
        var params: [any Bindable] = [exercise]
        if let before {
            sql += " AND r.train_date < ?"
            params.append(before)
        }
        if let excludeId {
            sql += " AND r.id <> ?"
            params.append(excludeId)
        }
        sql += " ORDER BY r.train_date DESC, r.id DESC LIMIT 1"
        guard let id = try db.query(sql, params: params).first?["id"]?.intValue else {
            return nil
        }
        return try getRecord(id)
    }

    public func setsCount() throws -> Int {
        try db.scalarInt("SELECT COUNT(*) FROM sets") ?? 0
    }

    public func planItemsCount(planId: Int) throws -> Int {
        try db.scalarInt(
            "SELECT COUNT(*) FROM plan_items WHERE plan_id = ?",
            params: [planId]
        ) ?? 0
    }

    // MARK: - Body

    public func setBodyWeight(_ measureDate: String, weight: Double) throws {
        _ = try db.transaction {
            try putBodyWeight(measureDate, weight: weight)
        }
    }

    private func putBodyWeight(_ measureDate: String, weight: Double) throws {
        let measureDate = try DateISO.validate(measureDate)
        if !(20...400).contains(weight) {
            throw GymBoyError.message("体重应在 20 ~ 400 kg 之间")
        }
        try db.run(
            """
            INSERT INTO body_weights(measure_date, weight) VALUES (?, ?)
            ON CONFLICT(measure_date) DO UPDATE SET weight = excluded.weight
            """,
            params: [measureDate, weight]
        )
    }

    public func deleteBodyWeight(_ measureDate: String) throws {
        _ = try db.transaction {
            try db.run("DELETE FROM body_weights WHERE measure_date = ?", params: [measureDate])
        }
    }

    public func listBodyWeights() throws -> [(String, Double)] {
        try db.query(
            "SELECT measure_date, weight FROM body_weights ORDER BY measure_date"
        ).compactMap { row in
            guard let d = row["measure_date"]?.textValue,
                  let w = row["weight"]?.doubleValue else { return nil }
            return (d, w)
        }
    }

    public func bodyWeightOn(_ day: String) throws -> Double? {
        weightOn(history: try listBodyWeights(), day: day)
    }

    public func getHeight() throws -> Double? {
        let rows = try db.query("SELECT value FROM settings WHERE key = 'height_cm'")
        return rows.first?["value"]?.textValue.flatMap(Double.init)
    }

    public func setHeight(_ heightCm: Double) throws {
        _ = try db.transaction {
            try putHeight(heightCm)
        }
    }

    private func putHeight(_ heightCm: Double) throws {
        if !(100...250).contains(heightCm) {
            throw GymBoyError.message("身高应在 100 ~ 250 cm 之间")
        }
        try putSetting("height_cm", String(heightCm))
    }

    private func putSetting(_ key: String, _ value: String?) throws {
        if let value {
            try db.run(
                """
                INSERT INTO settings(key, value) VALUES (?, ?)
                ON CONFLICT(key) DO UPDATE SET value = excluded.value
                """,
                params: [key, value]
            )
        } else {
            try db.run("DELETE FROM settings WHERE key = ?", params: [key])
        }
    }

    // MARK: - Plans

    public func listPlans() throws -> [(Int, String)] {
        try db.query("SELECT id, name FROM plans ORDER BY id").compactMap { row in
            guard let id = row["id"]?.intValue, let name = row["name"]?.textValue else { return nil }
            return (id, name)
        }
    }

    private func validatedPlanName(_ name: String, excludeId: Int? = nil) throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            throw GymBoyError.message("计划名称不能为空")
        }
        let rows = try db.query("SELECT id FROM plans WHERE name = ?", params: [name])
        if let id = rows.first?["id"]?.intValue, id != excludeId {
            throw GymBoyError.message("已存在名为“\(name)”的计划")
        }
        return name
    }

    @discardableResult
    public func createPlan(_ name: String, copyFrom: Int? = nil) throws -> Int {
        let name = try validatedPlanName(name)
        return try db.transaction {
            try db.run("INSERT INTO plans(name) VALUES (?)", params: [name])
            let planId = db.lastInsertRowId()
            if let copyFrom {
                try db.run(
                    """
                    INSERT INTO plan_items(plan_id, weekday, position, exercise_id, sets, reps, weight)
                    SELECT ?, weekday, position, exercise_id, sets, reps, weight
                    FROM plan_items WHERE plan_id = ?
                    """,
                    params: [planId, copyFrom]
                )
            }
            if try activePlanId() == nil {
                try putSetting("active_plan_id", String(planId))
            }
            return planId
        }
    }

    public func renamePlan(_ planId: Int, name: String) throws {
        let name = try validatedPlanName(name, excludeId: planId)
        _ = try db.transaction {
            try db.run("UPDATE plans SET name = ? WHERE id = ?", params: [name, planId])
        }
    }

    public func deletePlan(_ planId: Int) throws {
        _ = try db.transaction {
            if try activePlanId() == planId {
                try putSetting("active_plan_id", nil)
            }
            try db.run("DELETE FROM plans WHERE id = ?", params: [planId])
        }
    }

    public func activePlanId() throws -> Int? {
        let rows = try db.query(
            """
            SELECT p.id FROM settings s JOIN plans p ON CAST(s.value AS INTEGER) = p.id
            WHERE s.key = 'active_plan_id'
            """
        )
        return rows.first?["id"]?.intValue
    }

    public func setActivePlan(_ planId: Int?) throws {
        _ = try db.transaction {
            try putSetting("active_plan_id", planId.map(String.init))
        }
    }

    public func planName(_ planId: Int) throws -> String? {
        try db.query("SELECT name FROM plans WHERE id = ?", params: [planId])
            .first?["name"]?.textValue
    }

    public func getPlanWeek(_ planId: Int) throws -> [Int: [PlanItem]] {
        var week: [Int: [PlanItem]] = Dictionary(uniqueKeysWithValues: (0..<7).map { ($0, []) })
        let rows = try db.query(
            """
            SELECT i.weekday, e.name, e.category, e.bw_ratio, i.sets, i.reps, i.weight
            FROM plan_items i JOIN exercises e ON e.id = i.exercise_id
            WHERE i.plan_id = ? ORDER BY i.weekday, i.position
            """,
            params: [planId]
        )
        for row in rows {
            guard let weekday = row["weekday"]?.intValue,
                  let name = row["name"]?.textValue,
                  let category = row["category"]?.textValue,
                  let bwRatio = row["bw_ratio"]?.doubleValue,
                  let sets = row["sets"]?.intValue,
                  let reps = row["reps"]?.intValue else { continue }
            let weight = row["weight"].flatMap { v -> Double? in
                if case .null = v { return nil }
                return v.doubleValue
            }
            week[weekday, default: []].append(
                PlanItem(
                    exercise: name,
                    sets: sets,
                    reps: reps,
                    weight: weight,
                    category: category,
                    bwRatio: bwRatio
                )
            )
        }
        return week
    }

    public func setPlanDay(_ planId: Int, weekday: Int, items: [PlanItem]) throws {
        _ = try db.transaction {
            try putPlanDay(planId, weekday: weekday, items: items)
        }
    }

    private func putPlanDay(_ planId: Int, weekday: Int, items: [PlanItem]) throws {
        if !(0...6).contains(weekday) {
            throw GymBoyError.message("星期应在 0（周一）~ 6（周日）之间")
        }
        if try planName(planId) == nil {
            throw GymBoyError.message("训练计划不存在")
        }
        var rows: [(Int, Int, Int, Int, Int, Int, Double?)] = []
        for (position, item) in items.enumerated() {
            let exRows = try db.query(
                "SELECT id, bw_ratio FROM exercises WHERE name = ?",
                params: [item.exercise.trimmingCharacters(in: .whitespacesAndNewlines)]
            )
            guard let ex = exRows.first,
                  let exId = ex["id"]?.intValue,
                  let ratio = ex["bw_ratio"]?.doubleValue else {
                throw GymBoyError.message("动作“\(item.exercise)”不存在，请先通过“工具 → 管理动作…”添加")
            }
            let validated = try validatePlanItem(item, bodyweight: ratio > 0)
            rows.append((planId, weekday, position + 1, exId, validated.sets, validated.reps, validated.weight))
        }
        try db.run(
            "DELETE FROM plan_items WHERE plan_id = ? AND weekday = ?",
            params: [planId, weekday]
        )
        for row in rows {
            try db.run(
                """
                INSERT INTO plan_items(plan_id, weekday, position, exercise_id, sets, reps, weight)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                params: [row.0, row.1, row.2, row.3, row.4, row.5, row.6 as Double?]
            )
        }
    }

    public func activePlanWeek() throws -> (String, [Int: [PlanItem]])? {
        guard let planId = try activePlanId(),
              let name = try planName(planId) else { return nil }
        return (name, try getPlanWeek(planId))
    }

    public func firstTrainDate() throws -> String? {
        try db.scalarText("SELECT MIN(train_date) FROM records")
    }

    public func exercisesByDate(start: String, end: String) throws -> [String: [String]] {
        var result: [String: [String]] = [:]
        let rows = try db.query(
            """
            SELECT r.train_date, e.name FROM records r JOIN exercises e ON e.id = r.exercise_id
            WHERE r.train_date BETWEEN ? AND ? ORDER BY r.train_date, r.id
            """,
            params: [start, end]
        )
        for row in rows {
            guard let date = row["train_date"]?.textValue,
                  let name = row["name"]?.textValue else { continue }
            var names = result[date] ?? []
            if !names.contains(name) {
                names.append(name)
                result[date] = names
            }
        }
        return result
    }
}
