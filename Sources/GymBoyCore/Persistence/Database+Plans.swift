import Foundation

extension Database {
    public func planItemsCount(planId: Int) throws -> Int {
        try db.scalarInt(
            "SELECT COUNT(*) FROM plan_items WHERE plan_id = ?",
            params: [planId]
        ) ?? 0
    }

    // MARK: - Plans

    public func listPlans() throws -> [(Int, String)] {
        try db.query("SELECT id, name FROM plans ORDER BY id").compactMap { row in
            guard let id = row["id"]?.intValue, let name = row["name"]?.textValue else { return nil }
            return (id, name)
        }
    }

    func validatedPlanName(_ name: String, excludeId: Int? = nil) throws -> String {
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
                    INSERT INTO plan_items(
                        plan_id, weekday, position, exercise_id, sets, reps, weight, reps_min, reps_max
                    )
                    SELECT ?, weekday, position, exercise_id, sets, reps, weight, reps_min, reps_max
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
            SELECT i.weekday, e.name, e.category, e.bw_ratio, i.sets, i.reps, i.weight, i.reps_min, i.reps_max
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
            let repsMin = row["reps_min"]?.intValue ?? reps
            let repsMax = row["reps_max"]?.intValue ?? reps
            week[weekday, default: []].append(
                PlanItem(
                    exercise: name,
                    sets: sets,
                    reps: repsMax == 0 ? reps : repsMax,
                    weight: weight,
                    category: category,
                    bwRatio: bwRatio,
                    repsMin: repsMin == 0 ? reps : repsMin,
                    repsMax: repsMax == 0 ? reps : repsMax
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

    func putPlanDay(_ planId: Int, weekday: Int, items: [PlanItem]) throws {
        if !(0...6).contains(weekday) {
            throw GymBoyError.message("星期应在 0（周一）~ 6（周日）之间")
        }
        if try planName(planId) == nil {
            throw GymBoyError.message("训练计划不存在")
        }
        var rows: [(Int, Int, Int, Int, Int, Int, Double?, Int, Int)] = []
        for (position, item) in items.enumerated() {
            let exRows = try db.query(
                "SELECT id, bw_ratio FROM exercises WHERE name = ?",
                params: [item.exercise.trimmingCharacters(in: .whitespacesAndNewlines)]
            )
            guard let ex = exRows.first,
                  let exId = ex["id"]?.intValue,
                  let ratio = ex["bw_ratio"]?.doubleValue else {
                throw GymBoyError.message("动作“\(item.exercise)”不存在，请先通过“管理动作”添加")
            }
            let validated = try validatePlanItem(item, bodyweight: ratio > 0)
            rows.append((
                planId, weekday, position + 1, exId,
                validated.sets, validated.reps, validated.weight, validated.repsMin, validated.repsMax
            ))
        }
        try db.run(
            "DELETE FROM plan_items WHERE plan_id = ? AND weekday = ?",
            params: [planId, weekday]
        )
        for row in rows {
            try db.run(
                """
                INSERT INTO plan_items(
                    plan_id, weekday, position, exercise_id, sets, reps, weight, reps_min, reps_max
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                params: [row.0, row.1, row.2, row.3, row.4, row.5, row.6 as Double?, row.7, row.8]
            )
        }
    }

    public func activePlanWeek() throws -> (String, [Int: [PlanItem]])? {
        guard let planId = try activePlanId(),
              let name = try planName(planId) else { return nil }
        return (name, try getPlanWeek(planId))
    }
}
