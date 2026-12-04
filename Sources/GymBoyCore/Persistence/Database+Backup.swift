import Foundation

extension Database {
    public func backupTo(path: String) throws {
        try db.backup(to: path)
    }

    // MARK: - Dump / Restore

    public func dump() throws -> BackupDocument {
        let active = try activePlanId()
        let exercises = try exerciseProfiles().map {
            BackupDocument.Exercise(
                name: $0.name,
                category: $0.category,
                bwRatio: $0.bwRatio,
                incrementKg: $0.incrementKg,
                primaryMuscle: $0.primaryMuscle,
                secondaryMuscle: $0.secondaryMuscle
            )
        }
        let bodyWeights = try listBodyWeights().map {
            BackupDocument.BodyWeight(date: $0.0, weight: $0.1)
        }
        let records = try getRecords().reversed().map { r in
            BackupDocument.BackupRecord(
                date: r.trainDate,
                exercise: r.exercise,
                note: r.note,
                sets: r.sets.map {
                    BackupDocument.BackupSet(reps: $0.reps, weight: $0.weight, isWarmup: $0.isWarmup, rir: $0.rir)
                }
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
                        weight: $0.weight,
                        repsMin: $0.repsMin,
                        repsMax: $0.repsMax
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
            pinnedLifts: try pinnedLifts(),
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
        if versionNumber > backupVersion {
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
        guard data.version <= backupVersion else {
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
                    let increment: Double
                    do {
                        increment = try validateIncrementKg(e.incrementKg)
                    } catch {
                        throw GymBoyError.message("动作“\(name)”的加重量无效")
                    }
                    try db.run(
                        """
                        INSERT INTO exercises(
                            name, category, bw_ratio, increment_kg, primary_muscle, secondary_muscle
                        ) VALUES (?, ?, ?, ?, ?, ?)
                        """,
                        params: [
                            name,
                            e.category.isEmpty ? "其他" : e.category,
                            ratio,
                            increment,
                            e.primaryMuscle,
                            e.secondaryMuscle as String?,
                        ]
                    )
                }
                if let height = data.profile.heightCm {
                    try putHeight(height)
                }
                for b in data.bodyWeights {
                    try putBodyWeight(b.date, weight: b.weight)
                }
                for r in data.records {
                    let sets = r.sets.map { SetEntry(reps: $0.reps, weight: $0.weight, isWarmup: $0.isWarmup, rir: $0.rir) }
                    try insertRecord(r.date, exercise: r.exercise, sets: sets, note: r.note)
                }
                for p in data.plans {
                    try db.run("INSERT INTO plans(name) VALUES (?)", params: [try validatedPlanName(p.name)])
                    let planId = db.lastInsertRowId()
                    for (weekday, items) in p.week.enumerated() {
                        let planItems = items.map {
                            PlanItem(
                                exercise: $0.exercise,
                                sets: $0.sets,
                                reps: $0.repsMax,
                                weight: $0.weight,
                                repsMin: $0.repsMin,
                                repsMax: $0.repsMax
                            )
                        }
                        try putPlanDay(planId, weekday: weekday, items: planItems)
                    }
                    if p.active {
                        try putSetting("active_plan_id", String(planId))
                    }
                }
                if let pinned = data.pinnedLifts {
                    if pinned.count > 4 {
                        throw GymBoyError.message("主项最多 4 个")
                    }
                    try writePinnedLifts(pinned)
                } else {
                    try ensureDefaultPinnedLifts()
                }
                return data.records.count
            }
        } catch let error as GymBoyError {
            throw error
        } catch {
            throw GymBoyError.message("备份文件内容不完整或已损坏（\(type(of: error)): \(error)）")
        }
    }
}
