import Foundation

extension Database {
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
    func insertRecord(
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
