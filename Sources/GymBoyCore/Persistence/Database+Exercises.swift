import Foundation

extension Database {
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

    func exerciseId(_ name: String, category: String?) throws -> (Int, Double) {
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
}
