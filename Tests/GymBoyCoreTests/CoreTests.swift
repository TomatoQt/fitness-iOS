import XCTest
@testable import GymBoyCore

final class DatabaseTests: XCTestCase {
    var db: Database!

    override func setUpWithError() throws {
        db = try Database(path: ":memory:")
    }

    override func tearDown() {
        db?.close()
        db = nil
    }

    func testSaveAndQueryRecord() throws {
        let rid = try db.saveRecord(
            "2026-11-01",
            exercise: "杠铃卧推",
            sets: [SetEntry(reps: 10, weight: 60), SetEntry(reps: 10, weight: 60), SetEntry(reps: 8, weight: 65)],
            note: "状态不错"
        )
        let record = try db.getRecord(rid)!
        XCTAssertEqual(record.setCount, 3)
        XCTAssertEqual(record.totalReps, 28)
        XCTAssertEqual(record.maxWeight, 65)
        XCTAssertEqual(record.volume, 60 * 20 + 65 * 8)
        XCTAssertEqual(record.category, "胸")
        XCTAssertEqual(record.summary(), "60kg×10×2组，65kg×8")
    }

    func testUpdateReplacesSets() throws {
        let rid = try db.saveRecord("2026-11-01", exercise: "硬拉", sets: Array(repeating: SetEntry(reps: 5, weight: 100), count: 3))
        try db.saveRecord("2026-11-02", exercise: "硬拉", sets: [SetEntry(reps: 3, weight: 120)], recordId: rid)
        let record = try db.getRecord(rid)!
        XCTAssertEqual(record.trainDate, "2026-11-02")
        XCTAssertEqual(record.sets, [SetEntry(reps: 3, weight: 120)])
    }

    func testNewExerciseCreatedWithCategory() throws {
        try db.saveRecord("2026-11-01", exercise: "壶铃摇摆", sets: [SetEntry(reps: 15, weight: 16)], category: "核心")
        XCTAssertEqual(try db.exerciseCategory("壶铃摇摆"), "核心")
    }

    func testValidation() throws {
        XCTAssertThrowsError(try db.saveRecord("2026/11/01", exercise: "硬拉", sets: [SetEntry(reps: 5, weight: 100)]))
        XCTAssertThrowsError(try db.saveRecord("2026-11-01", exercise: "硬拉", sets: []))
        XCTAssertThrowsError(try db.saveRecord("2026-11-01", exercise: "硬拉", sets: [SetEntry(reps: 0, weight: 100)]))
    }

    func testFiltersAndLastRecord() throws {
        try db.saveRecord("2026-11-01", exercise: "杠铃深蹲", sets: [SetEntry(reps: 5, weight: 100)])
        try db.saveRecord("2026-11-05", exercise: "杠铃深蹲", sets: [SetEntry(reps: 5, weight: 105)])
        try db.saveRecord("2026-11-05", exercise: "硬拉", sets: [SetEntry(reps: 5, weight: 140)])
        XCTAssertEqual(try db.getRecords(start: "2026-11-05", end: "2026-11-05").count, 2)
        XCTAssertEqual(try db.getRecords(exercise: "杠铃深蹲").count, 2)
        XCTAssertEqual(try db.lastRecord("杠铃深蹲", before: "2026-11-05")?.maxWeight, 100)
    }

    func testDeleteExerciseWithRecordsIsBlocked() throws {
        try db.saveRecord("2026-11-01", exercise: "硬拉", sets: [SetEntry(reps: 5, weight: 100)])
        XCTAssertThrowsError(try db.deleteExercise("硬拉"))
        try db.deleteExercise("面拉")
        XCTAssertNil(try db.exerciseCategory("面拉"))
    }

    func testRenameExerciseUpdatesHistoryAndPlan() throws {
        try db.addExercise("水平后拉", category: "背")
        try db.saveRecord("2026-09-07", exercise: "水平后拉", sets: [SetEntry(reps: 12, weight: 40)])
        let plan = try db.createPlan("计划")
        try db.setPlanDay(plan, weekday: 0, items: [PlanItem(exercise: "水平后拉", sets: 3, reps: 12)])
        try db.updateExercise("水平后拉", newName: "坐姿水平后拉", category: "背", bwRatio: 0)
        XCTAssertEqual(try db.getRecords()[0].exercise, "坐姿水平后拉")
        XCTAssertEqual(try db.getPlanWeek(plan)[0]?[0].exercise, "坐姿水平后拉")
        XCTAssertNil(try db.exerciseCategory("水平后拉"))
        XCTAssertEqual(try db.lastRecord("坐姿水平后拉")?.maxWeight, 40)
    }

    func testRenameToExistingRequiresMerge() throws {
        try db.addExercise("水平后拉", category: "背")
        try db.addExercise("坐姿水平后拉", category: "背")
        try db.saveRecord("2026-09-07", exercise: "水平后拉", sets: [SetEntry(reps: 12, weight: 40)])
        try db.saveRecord("2026-09-10", exercise: "坐姿水平后拉", sets: [SetEntry(reps: 10, weight: 45)])
        XCTAssertThrowsError(try db.updateExercise("水平后拉", newName: "坐姿水平后拉", category: "背", bwRatio: 0))
        try db.updateExercise("水平后拉", newName: "坐姿水平后拉", category: "背", bwRatio: 0, merge: true)
        XCTAssertEqual(try db.getRecords(exercise: "坐姿水平后拉").count, 2)
        XCTAssertNil(try db.exerciseCategory("水平后拉"))
        XCTAssertEqual(try db.exerciseRecordCounts(), ["坐姿水平后拉": 2])
    }

    func testDeleteRecordCascadesSets() throws {
        let rid = try db.saveRecord("2026-11-01", exercise: "硬拉", sets: [SetEntry(reps: 5, weight: 100)])
        try db.deleteRecord(rid)
        XCTAssertEqual(try db.setsCount(), 0)
    }

    func testFreshDatabaseSetsSchemaVersion() throws {
        XCTAssertEqual(try db.schemaVersion(), schemaVersion)
    }

    func testImportSkipsDuplicates() throws {
        let sets = [SetEntry(reps: 10, weight: 60), SetEntry(reps: 8, weight: 65)]
        let item = ImportRecordItem(trainDate: "2026-11-01", exercise: "杠铃卧推", category: "胸", note: "a", sets: sets)
        let r1 = try db.importRecords([item])
        XCTAssertEqual(r1.imported, 1)
        XCTAssertEqual(r1.skipped, 0)
        let again = [
            ImportRecordItem(trainDate: "2026-11-01", exercise: "杠铃卧推", category: "胸", note: "b", sets: sets),
            ImportRecordItem(trainDate: "2026-11-01", exercise: "杠铃卧推", category: "胸", note: "c", sets: sets),
        ]
        let r2 = try db.importRecords(again, skipDuplicates: true)
        XCTAssertEqual(r2.imported, 0)
        XCTAssertEqual(r2.skipped, 2)
        XCTAssertEqual(try db.getRecords(exercise: "杠铃卧推").count, 1)
        let different = ImportRecordItem(
            trainDate: "2026-11-01",
            exercise: "杠铃卧推",
            sets: [SetEntry(reps: 10, weight: 62.5)]
        )
        let r3 = try db.importRecords([different], skipDuplicates: true)
        XCTAssertEqual(r3.imported, 1)
        XCTAssertEqual(r3.skipped, 0)
    }
}

final class BodyweightTests: XCTestCase {
    var db: Database!

    override func setUpWithError() throws {
        db = try Database(path: ":memory:")
        try db.setBodyWeight("2026-11-01", weight: 70)
        try db.setBodyWeight("2026-11-15", weight: 72)
    }

    override func tearDown() {
        db?.close()
        db = nil
    }

    func testEffectiveLoadUsesWeightOnTrainingDate() throws {
        let early = try db.saveRecord("2026-10-20", exercise: "引体向上", sets: [SetEntry(reps: 8, weight: 0)])
        let mid = try db.saveRecord("2026-11-10", exercise: "引体向上", sets: [SetEntry(reps: 5, weight: 10)])
        let late = try db.saveRecord("2026-11-20", exercise: "引体向上", sets: [SetEntry(reps: 8, weight: -20)])
        XCTAssertEqual(try db.getRecord(early)!.maxWeight, 70 * 0.95, accuracy: 1e-9)
        XCTAssertEqual(try db.getRecord(mid)!.maxWeight, 70 * 0.95 + 10, accuracy: 1e-9)
        XCTAssertEqual(try db.getRecord(late)!.volume, (72 * 0.95 - 20) * 8, accuracy: 1e-9)
    }

    func testSummaryAndNegativeWeightRules() throws {
        let rid = try db.saveRecord(
            "2026-11-20",
            exercise: "悬垂举腿",
            sets: [SetEntry(reps: 12, weight: 0), SetEntry(reps: 12, weight: 0), SetEntry(reps: 10, weight: 5)]
        )
        XCTAssertEqual(try db.getRecord(rid)!.summary(), "自重×12×2组，自重+5kg×10")
        XCTAssertThrowsError(try db.saveRecord("2026-11-20", exercise: "杠铃卧推", sets: [SetEntry(reps: 8, weight: -10)]))
    }

    func testNoBodyWeightCountsAddedWeightOnly() throws {
        let db = try Database(path: ":memory:")
        defer { db.close() }
        let rid = try db.saveRecord("2026-11-20", exercise: "引体向上", sets: [SetEntry(reps: 5, weight: 10)])
        XCTAssertEqual(try db.getRecord(rid)!.maxWeight, 10)
    }

    func testCustomRatioAndBodyWeightOverwrite() throws {
        try db.addExercise("自重深蹲", category: "腿", bwRatio: 0.8)
        try db.setBodyWeight("2026-11-15", weight: 75)
        let rid = try db.saveRecord("2026-11-16", exercise: "自重深蹲", sets: [SetEntry(reps: 20, weight: 0)])
        XCTAssertEqual(try db.getRecord(rid)!.maxWeight, 60, accuracy: 1e-9)
        XCTAssertEqual(try db.listBodyWeights().count, 2)
        XCTAssertThrowsError(try db.addExercise("自重深蹲", category: "腿", bwRatio: 2))
    }

    func testBMI() throws {
        try db.setHeight(175)
        XCTAssertEqual(bmi(weightKg: 70, heightCm: try db.getHeight()!), 22.857, accuracy: 0.001)
        XCTAssertEqual(bmiCategory(18.4), "偏瘦")
        XCTAssertEqual(bmiCategory(24), "超重")
        XCTAssertEqual(bmiCategory(28.5), "肥胖")
        XCTAssertThrowsError(try db.setHeight(30))
    }

    func testMigratesV1Database() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let path = tmp.appendingPathComponent("old.db").path

        let raw = try SQLiteDB(path: path)
        try raw.exec("""
            CREATE TABLE exercises (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE,
                                    category TEXT NOT NULL DEFAULT '其他');
            CREATE TABLE records (id INTEGER PRIMARY KEY AUTOINCREMENT, train_date TEXT NOT NULL,
                exercise_id INTEGER NOT NULL, note TEXT NOT NULL DEFAULT '',
                created_at TEXT NOT NULL DEFAULT (datetime('now', 'localtime')));
            CREATE TABLE sets (id INTEGER PRIMARY KEY AUTOINCREMENT, record_id INTEGER NOT NULL,
                set_no INTEGER NOT NULL, reps INTEGER NOT NULL, weight REAL NOT NULL);
            INSERT INTO exercises(name, category) VALUES ('引体向上', '背'), ('杠铃卧推', '胸');
            INSERT INTO records(train_date, exercise_id) VALUES ('2026-11-01', 1);
            INSERT INTO sets(record_id, set_no, reps, weight) VALUES (1, 1, 8, 0);
            """)
        raw.close()

        let migrated = try Database(path: path)
        defer { migrated.close() }
        try migrated.setBodyWeight("2026-11-01", weight: 80)
        XCTAssertEqual(try migrated.schemaVersion(), schemaVersion)
        XCTAssertEqual(try migrated.exerciseRatio("引体向上"), 0.95)
        XCTAssertEqual(try migrated.exerciseRatio("杠铃卧推"), 0)
        XCTAssertEqual(try migrated.exerciseRatio("悬垂举腿"), 0.35)
        XCTAssertEqual(try migrated.getRecords()[0].maxWeight, 76, accuracy: 1e-9)
    }
}

final class PlanTests: XCTestCase {
    var db: Database!
    var plan: Int!

    override func setUpWithError() throws {
        db = try Database(path: ":memory:")
        plan = try db.createPlan("三分化")
    }

    override func tearDown() {
        db?.close()
        db = nil
    }

    func testFirstPlanBecomesActive() throws {
        XCTAssertEqual(try db.activePlanId(), plan)
        let other = try db.createPlan("减脂期")
        XCTAssertEqual(try db.activePlanId(), plan)
        try db.setActivePlan(other)
        XCTAssertEqual(try db.activePlanWeek()?.0, "减脂期")
    }

    func testWeekLayoutAndRestDays() throws {
        try db.setPlanDay(plan, weekday: 0, items: [
            PlanItem(exercise: "杠铃卧推", sets: 4, reps: 8, weight: 60),
            PlanItem(exercise: "哑铃侧平举", sets: 3, reps: 12),
        ])
        try db.setPlanDay(plan, weekday: 2, items: [
            PlanItem(exercise: "引体向上", sets: 4, reps: 8, weight: -10),
        ])
        let week = try db.getPlanWeek(plan)
        XCTAssertEqual((0..<7).filter { !(week[$0] ?? []).isEmpty }, [0, 2])
        XCTAssertEqual(week[0]?[0].category, "胸")
        XCTAssertNil(week[0]?[1].weight)
        XCTAssertEqual(week[0]?[0].describe(), "4组×8次 60kg")
        XCTAssertEqual(week[2]?[0].describe(), "4组×8次 自重-10kg")
        try db.setPlanDay(plan, weekday: 0, items: [])
        XCTAssertEqual(try db.getPlanWeek(plan)[0]?.count, 0)
    }

    func testPlanValidation() throws {
        XCTAssertThrowsError(try db.setPlanDay(plan, weekday: 0, items: [PlanItem(exercise: "不存在的动作", sets: 3, reps: 10)]))
        XCTAssertThrowsError(try db.setPlanDay(plan, weekday: 0, items: [PlanItem(exercise: "杠铃卧推", sets: 3, reps: 10, weight: -5)]))
        XCTAssertThrowsError(try db.setPlanDay(plan, weekday: 7, items: []))
        XCTAssertThrowsError(try db.createPlan(" 三分化 "))
        XCTAssertThrowsError(try db.createPlan("  "))
    }

    func testCopyRenameDelete() throws {
        try db.setPlanDay(plan, weekday: 4, items: [PlanItem(exercise: "杠铃深蹲", sets: 5, reps: 5, weight: 100)])
        let copy = try db.createPlan("三分化 副本", copyFrom: plan)
        XCTAssertEqual(try db.getPlanWeek(copy)[4], try db.getPlanWeek(plan)[4])
        try db.renamePlan(copy, name: "力量期")
        XCTAssertEqual(try db.planName(copy), "力量期")
        try db.deletePlan(plan)
        XCTAssertNil(try db.activePlanId())
        XCTAssertEqual(try db.planItemsCount(planId: plan), 0)
    }

    func testExerciseInPlanCannotBeDeleted() throws {
        try db.setPlanDay(plan, weekday: 1, items: [PlanItem(exercise: "面拉", sets: 3, reps: 15)])
        XCTAssertThrowsError(try db.deleteExercise("面拉"))
    }

    func testExercisesByDate() throws {
        try db.saveRecord("2026-11-02", exercise: "杠铃卧推", sets: [SetEntry(reps: 8, weight: 60)])
        try db.saveRecord("2026-11-02", exercise: "杠铃卧推", sets: [SetEntry(reps: 8, weight: 60)])
        try db.saveRecord("2026-11-02", exercise: "面拉", sets: [SetEntry(reps: 15, weight: 20)])
        try db.saveRecord("2026-12-01", exercise: "硬拉", sets: [SetEntry(reps: 5, weight: 100)])
        XCTAssertEqual(
            try db.exercisesByDate(start: "2026-11-01", end: "2026-11-30"),
            ["2026-11-02": ["杠铃卧推", "面拉"]]
        )
    }
}

final class AnalysisTests: XCTestCase {
    var db: Database!
    var records: [Record]!

    override func setUpWithError() throws {
        db = try Database(path: ":memory:")
        try db.saveRecord("2026-11-02", exercise: "杠铃卧推", sets: Array(repeating: SetEntry(reps: 8, weight: 60), count: 3))
        try db.saveRecord("2026-11-09", exercise: "杠铃卧推", sets: Array(repeating: SetEntry(reps: 8, weight: 62.5), count: 3))
        try db.saveRecord("2026-11-16", exercise: "杠铃卧推", sets: Array(repeating: SetEntry(reps: 8, weight: 65), count: 3))
        try db.saveRecord("2026-11-16", exercise: "杠铃深蹲", sets: Array(repeating: SetEntry(reps: 5, weight: 100), count: 4))
        records = try db.getRecords()
    }

    override func tearDown() {
        db?.close()
        db = nil
    }

    func testExerciseSeriesAndTrend() throws {
        let bench = records.filter { $0.exercise == "杠铃卧推" }
        let (dates, values) = exerciseSeries(records: bench, metric: .maxWeight)
        XCTAssertEqual(DateISO.string(dates[0]), "2026-11-02")
        XCTAssertEqual(values, [60, 62.5, 65])
        let trend = linearTrend(dates: dates, values: values)!
        XCTAssertEqual(trend.perWeek, 2.5, accuracy: 1e-9)
    }

    func testWeeklyVolumeFillsGaps() throws {
        let (weeks, series) = weeklyVolume(records: records)
        XCTAssertEqual(weeks.count, 3)
        XCTAssertEqual(series["腿"], [0, 0, 2000])
    }

    func testPersonalBests() throws {
        let bests = Dictionary(uniqueKeysWithValues: personalBests(records).map { ($0.exercise, $0) })
        XCTAssertEqual(bests["杠铃卧推"]?.maxWeight, 65)
        XCTAssertEqual(bests["杠铃卧推"]!.best1RM, estimate1RM(weight: 65, reps: 8), accuracy: 1e-9)
        XCTAssertEqual(bests["杠铃卧推"]?.sessions, 3)
    }

    func testNewRecords() throws {
        let latest = try db.getRecords(exercise: "杠铃卧推")[0]
        let prs = Dictionary(uniqueKeysWithValues: newRecords(record: latest, history: records).map {
            ($0.label, ($0.value, $0.previous))
        })
        XCTAssertEqual(prs["最大重量"]?.0, 65)
        XCTAssertEqual(prs["最大重量"]?.1, 62.5)
        XCTAssertEqual(Set(prs.keys), ["最大重量", "估算1RM"])

        let squat = try db.getRecords(exercise: "杠铃深蹲")[0]
        XCTAssertTrue(newRecords(record: squat, history: records).isEmpty)

        let rid = try db.saveRecord("2026-11-23", exercise: "杠铃卧推", sets: [SetEntry(reps: 5, weight: 60)])
        XCTAssertTrue(newRecords(record: try db.getRecord(rid)!, history: try db.getRecords()).isEmpty)

        let rid2 = try db.saveRecord(
            "2026-11-24",
            exercise: "杠铃卧推",
            sets: Array(repeating: SetEntry(reps: 8, weight: 65), count: 8)
        )
        XCTAssertTrue(newRecords(record: try db.getRecord(rid2)!, history: try db.getRecords()).isEmpty)
    }

    func testNewRecordsIgnoresLaterSessions() throws {
        let rid = try db.saveRecord(
            "2026-11-05",
            exercise: "杠铃卧推",
            sets: Array(repeating: SetEntry(reps: 8, weight: 61), count: 3)
        )
        let prs = newRecords(record: try db.getRecord(rid)!, history: try db.getRecords())
        XCTAssertEqual(prs.map(\.label), ["最大重量", "估算1RM"])
        XCTAssertEqual(prs[0].previous, 60)
    }

    func testSuggestOverload() throws {
        let hit = try db.getRecords(exercise: "杠铃卧推")[0]
        XCTAssertEqual(suggestOverload(record: hit), 67.5)
        XCTAssertTrue(overloadMessage(record: hit, suggested: 67.5).contains("67.5kg"))

        let rid = try db.saveRecord(
            "2026-11-23",
            exercise: "硬拉",
            sets: [SetEntry(reps: 5, weight: 100), SetEntry(reps: 5, weight: 100), SetEntry(reps: 3, weight: 100)]
        )
        XCTAssertNil(suggestOverload(record: try db.getRecord(rid)!))

        let planned = try db.saveRecord(
            "2026-11-24",
            exercise: "硬拉",
            sets: Array(repeating: SetEntry(reps: 5, weight: 100), count: 3)
        )
        let record = try db.getRecord(planned)!
        XCTAssertEqual(
            suggestOverload(record: record, targetReps: 5, targetSets: 3, targetWeight: 100),
            102.5
        )
        XCTAssertNil(suggestOverload(record: record, targetReps: 5, targetSets: 4, targetWeight: 100))

        try db.setBodyWeight("2026-11-01", weight: 70)
        let pull = try db.saveRecord(
            "2026-11-25",
            exercise: "引体向上",
            sets: Array(repeating: SetEntry(reps: 8, weight: -10), count: 3)
        )
        XCTAssertEqual(suggestOverload(record: try db.getRecord(pull)!), -7.5)
    }
}

final class AdherenceTests: XCTestCase {
    var db: Database!

    override func setUpWithError() throws {
        db = try Database(path: ":memory:")
        let plan = try db.createPlan("计划")
        try db.setPlanDay(plan, weekday: 0, items: [
            PlanItem(exercise: "杠铃卧推", sets: 3, reps: 8),
            PlanItem(exercise: "哑铃侧平举", sets: 3, reps: 12),
        ])
        try db.setPlanDay(plan, weekday: 2, items: [
            PlanItem(exercise: "硬拉", sets: 3, reps: 5),
        ])
    }

    override func tearDown() {
        db?.close()
        db = nil
    }

    func testWeeklyAdherence() throws {
        try db.saveRecord("2026-11-02", exercise: "杠铃卧推", sets: [SetEntry(reps: 8, weight: 60)])
        try db.saveRecord("2026-11-07", exercise: "面拉", sets: [SetEntry(reps: 15, weight: 20)])
        try db.saveRecord("2026-11-09", exercise: "杠铃卧推", sets: [SetEntry(reps: 8, weight: 60)])
        try db.saveRecord("2026-11-09", exercise: "哑铃侧平举", sets: [SetEntry(reps: 12, weight: 8)])
        try db.saveRecord("2026-11-11", exercise: "硬拉", sets: [SetEntry(reps: 5, weight: 100)])

        let today = DateISO.parse("2026-11-15")!
        let (name, weeks) = try fetchAdherence(db: db, today: today)!
        XCTAssertEqual(name, "计划")
        XCTAssertEqual(weeks.map { DateISO.string($0.week) }, ["2026-11-02", "2026-11-09"])
        let w0 = weeks[0]
        XCTAssertEqual(w0.plannedDays, 2)
        XCTAssertEqual(w0.doneDays, 1)
        XCTAssertEqual(w0.plannedItems, 3)
        XCTAssertEqual(w0.doneItems, 1)
        XCTAssertEqual(w0.extraDays, 1)
        XCTAssertEqual(adherenceTotals(weeks)["done_items"], 4)
    }

    func testUntrainedTodayIsNotCounted() throws {
        try db.saveRecord("2026-11-02", exercise: "杠铃卧推", sets: [SetEntry(reps: 8, weight: 60)])
        let (_, weeks1) = try fetchAdherence(db: db, today: DateISO.parse("2026-11-04")!)!
        XCTAssertEqual(weeks1[0].plannedDays, 1)
        let (_, weeks2) = try fetchAdherence(
            db: db,
            today: DateISO.parse("2026-11-04")!,
            since: DateISO.parse("2026-11-03")!
        )!
        XCTAssertEqual(weeks2[0].plannedDays, 0)
    }

    func testNoPlanOrNoRecords() throws {
        XCTAssertNil(try fetchAdherence(db: db))
        try db.saveRecord("2026-11-02", exercise: "杠铃卧推", sets: [SetEntry(reps: 8, weight: 60)])
        try db.setActivePlan(nil)
        XCTAssertNil(try fetchAdherence(db: db))
    }
}

final class BackupTests: XCTestCase {
    var db: Database!
    var dir: URL!

    override func setUpWithError() throws {
        db = try Database(path: ":memory:")
        try DemoData.populate(db, weeks: 4)
        try db.addExercise("壶铃摇摆", category: "核心", bwRatio: 0)
        try db.updateExercise("俯卧撑", newName: "标准俯卧撑", category: "胸", bwRatio: 0.7)
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        db?.close()
        db = nil
        if let dir {
            try? FileManager.default.removeItem(at: dir)
        }
    }

    func testFullBackupRoundTrip() throws {
        let path = dir.appendingPathComponent("full.json")
        try BackupService.saveFull(db: db, path: path)
        let other = try Database(path: ":memory:")
        defer { other.close() }
        try other.saveRecord("2026-01-01", exercise: "杠铃卧推", sets: [SetEntry(reps: 1, weight: 200)])
        try other.createPlan("会被替换的计划")
        let count = try other.restore(BackupService.loadFull(path: path))
        XCTAssertEqual(count, try db.getRecords().count)
        XCTAssertEqual(try other.dump(), try db.dump())
        XCTAssertEqual(try other.activePlanWeek()?.0, "推拉腿三分化")
        XCTAssertEqual(try other.exerciseRatio("标准俯卧撑"), 0.7)
    }

    func testBadBackupLeavesDataUntouched() throws {
        let before = try db.dump()
        var broken = try db.dump()
        broken.records.append(
            BackupDocument.BackupRecord(
                date: "2026-13-01",
                exercise: "硬拉",
                note: "",
                sets: [BackupDocument.BackupSet(reps: 5, weight: 100)]
            )
        )
        XCTAssertThrowsError(try db.restore(broken))
        XCTAssertEqual(try db.dump(), before)

        let encoder = JSONEncoder()
        var obj = try JSONSerialization.jsonObject(with: encoder.encode(try db.dump())) as! [String: Any]
        var records = obj["records"] as! [[String: Any]]
        records[0].removeValue(forKey: "sets")
        obj["records"] = records
        XCTAssertThrowsError(try db.restore(jsonObject: obj))
        XCTAssertEqual(try db.dump(), before)
    }

    func testRejectsNonBackupJSON() throws {
        let path = dir.appendingPathComponent("export.json")
        try Exporter.export(records: try db.getRecords(), to: path)
        XCTAssertThrowsError(try BackupService.loadFull(path: path))
    }

    func testAutoBackupOncePerDayAndPrunes() throws {
        let backups = dir.appendingPathComponent("backups")
        let cal = Calendar(identifier: .gregorian)
        for day in 1...5 {
            let date = cal.date(from: DateComponents(year: 2026, month: 11, day: day))!
            XCTAssertNotNil(try BackupService.autoBackup(db: db, backupDir: backups, keep: 3, today: date))
        }
        let again = cal.date(from: DateComponents(year: 2026, month: 11, day: 5))!
        XCTAssertNil(try BackupService.autoBackup(db: db, backupDir: backups, keep: 3, today: again))
        let names = try FileManager.default.contentsOfDirectory(atPath: backups.path)
            .filter { $0.hasSuffix(".db") }
            .sorted()
        XCTAssertEqual(names, ["gym_boy_20261103.db", "gym_boy_20261104.db", "gym_boy_20261105.db"])
        let copy = try Database(path: backups.appendingPathComponent(names.last!).path)
        defer { copy.close() }
        XCTAssertEqual(try copy.getRecords().count, try db.getRecords().count)
    }
}

final class ExportTests: XCTestCase {
    var db: Database!
    var records: [Record]!
    var dir: URL!

    override func setUpWithError() throws {
        db = try Database(path: ":memory:")
        try DemoData.populate(db, weeks: 4)
        records = try db.getRecords()
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        db?.close()
        db = nil
        if let dir {
            try? FileManager.default.removeItem(at: dir)
        }
    }

    func testCSVRoundTrip() throws {
        let path = dir.appendingPathComponent("data.csv")
        try Exporter.export(records: records, to: path)
        let items = try Exporter.readCSV(from: path)
        XCTAssertEqual(items.count, records.count)

        let other = try Database(path: ":memory:")
        defer { other.close() }
        let (importedCount, skipped) = try other.importRecords(items)
        XCTAssertEqual(importedCount, records.count)
        XCTAssertEqual(skipped, 0)
        let imported = try other.getRecords()
        func key(_ r: Record) -> String {
            "\(r.trainDate)|\(r.exercise)|\(r.sets.map { "\($0.reps):\($0.weight)" }.joined(separator: ","))"
        }
        XCTAssertEqual(imported.map(key).sorted(), records.map(key).sorted())
        let again = try other.importRecords(items, skipDuplicates: true)
        XCTAssertEqual(again.imported, 0)
        XCTAssertEqual(again.skipped, records.count)
    }

    /// 中文 Excel「另存为 CSV」常见 GB18030/GBK；旧逻辑回退 ISO-8859-1 会把动作名变成乱码。
    func testCSVImportGB18030() throws {
        let csv = """
        记录ID,日期,动作,部位,组号,次数,重量(kg),有效负荷(kg),备注
        1,2026-01-01,杠铃卧推,胸,1,10,60,60,热身
        1,2026-01-01,杠铃卧推,胸,2,8,70,70,
        """
        let gb18030 = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
        guard let data = csv.data(using: gb18030) else {
            return XCTFail("无法编码为 GB18030")
        }
        XCTAssertNil(String(data: data, encoding: .utf8), "样本应不是合法 UTF-8，否则测不到回退路径")

        let path = dir.appendingPathComponent("gbk.csv")
        try data.write(to: path)
        let items = try Exporter.readCSV(from: path)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].exercise, "杠铃卧推")
        XCTAssertEqual(items[0].category, "胸")
        XCTAssertEqual(items[0].note, "热身")
        XCTAssertEqual(items[0].sets.count, 2)
    }

    func testJSONExport() throws {
        let js = dir.appendingPathComponent("data.json")
        try Exporter.export(
            records: records,
            to: js,
            bodyWeights: try db.listBodyWeights(),
            height: try db.getHeight()
        )
        let data = try Data(contentsOf: js)
        let obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let exportedRecords = obj["records"] as! [Any]
        XCTAssertEqual(exportedRecords.count, records.count)
        let profile = obj["profile"] as! [String: Any]
        XCTAssertEqual(profile["height_cm"] as? Double, 176)
        let bodyWeights = obj["body_weights"] as! [[String: Any]]
        XCTAssertNotNil(bodyWeights[0]["bmi"])
    }

    func testUnsupportedFormat() throws {
        XCTAssertThrowsError(try Exporter.export(records: records, to: dir.appendingPathComponent("data.txt")))
    }

    func testExcelAndJSON() throws {
        let xlsx = dir.appendingPathComponent("data.xlsx")
        try Exporter.export(
            records: records,
            to: xlsx,
            bodyWeights: try db.listBodyWeights(),
            height: try db.getHeight()
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: xlsx.path))
        let attrs = try FileManager.default.attributesOfItem(atPath: xlsx.path)
        XCTAssertGreaterThan(attrs[.size] as? Int ?? 0, 100)

        let js = dir.appendingPathComponent("data.json")
        try Exporter.export(
            records: records,
            to: js,
            bodyWeights: try db.listBodyWeights(),
            height: try db.getHeight()
        )
        let data = try JSONSerialization.jsonObject(with: Data(contentsOf: js)) as! [String: Any]
        let exportedRecords = data["records"] as! [Any]
        XCTAssertEqual(exportedRecords.count, records.count)
        let profile = data["profile"] as! [String: Any]
        XCTAssertEqual(profile["height_cm"] as? Double, 176)
    }
}

final class DayMarkTests: XCTestCase {
    func testPlannedDayBecomesTrainedWhenLogged() {
        let day = DateISO.parse("2026-12-02")!
        let weekday = pythonWeekday(day)
        var week = Dictionary(uniqueKeysWithValues: (0..<7).map { ($0, [PlanItem]()) })
        week[weekday] = [PlanItem(exercise: "杠铃卧推", sets: 3, reps: 8, category: "胸")]

        let planned = dayMarks(from: day, to: day, trained: [:], week: week, today: day)
        XCTAssertEqual(planned["2026-12-02"], DayMark(kind: .planned, tip: "计划训练：胸（1 个动作）"))

        let trained = dayMarks(
            from: day,
            to: day,
            trained: ["2026-12-02": ["硬拉", "引体向上"]],
            week: week,
            today: day
        )
        XCTAssertEqual(trained["2026-12-02"]?.kind, .trained)
        XCTAssertEqual(trained["2026-12-02"]?.tip, "已训练：硬拉、引体向上")
    }

    func testEmptyPlanDayIsRestAndPastPlanDayIsOverdue() {
        let day = DateISO.parse("2026-12-01")!
        let today = DateISO.parse("2026-12-02")!
        let weekday = pythonWeekday(day)
        var week = Dictionary(uniqueKeysWithValues: (0..<7).map { ($0, [PlanItem]()) })
        week[weekday] = [PlanItem(exercise: "杠铃深蹲", sets: 4, reps: 6, category: "腿")]

        let overdue = dayMarks(from: day, to: day, trained: [:], week: week, today: today)
        XCTAssertEqual(overdue[DateISO.string(day)]?.kind, .planned)
        XCTAssertTrue(overdue[DateISO.string(day)]?.tip.contains("，未记录") == true)

        week[weekday] = []
        let rest = dayMarks(from: day, to: day, trained: [:], week: week, today: today)
        XCTAssertEqual(rest[DateISO.string(day)]?.kind, .rest)
    }
}

func fetchAdherence(
    db: Database,
    today: Date? = nil,
    since: Date? = nil
) throws -> (String, [WeekAdherence])? {
    let planned = try db.activePlanWeek()
    let first = try db.firstTrainDate()
    let todayDate = Calendar.current.startOfDay(for: today ?? Date())
    let trained = try db.exercisesByDate(
        start: first ?? DateISO.string(todayDate),
        end: DateISO.string(todayDate)
    )
    return activePlanAdherence(
        planName: planned?.0,
        weekPlan: planned?.1,
        firstTrainDate: first,
        trained: trained,
        today: today,
        since: since
    )
}

final class SetGroupingTests: XCTestCase {
    func testGroupSetsSumsSameWeightAndRepsInFirstSeenOrder() {
        let grouped = groupSets([
            SetEntry(reps: 8, weight: 60),
            SetEntry(reps: 8, weight: 60),
            SetEntry(reps: 5, weight: 70),
            SetEntry(reps: 8, weight: 60),
        ])
        XCTAssertEqual(grouped, [
            SetGroup(reps: 8, weight: 60, count: 3),
            SetGroup(reps: 5, weight: 70, count: 1),
        ])
        XCTAssertEqual(expandSetGroups(grouped), [
            SetEntry(reps: 8, weight: 60),
            SetEntry(reps: 8, weight: 60),
            SetEntry(reps: 8, weight: 60),
            SetEntry(reps: 5, weight: 70),
        ])
    }

    func testGroupSetsKeepsDifferentWeightOrRepsSeparate() {
        let grouped = groupSets([
            SetEntry(reps: 8, weight: 60),
            SetEntry(reps: 12, weight: 60),
            SetEntry(reps: 8, weight: 62.5),
        ])
        XCTAssertEqual(grouped, [
            SetGroup(reps: 8, weight: 60, count: 1),
            SetGroup(reps: 12, weight: 60, count: 1),
            SetGroup(reps: 8, weight: 62.5, count: 1),
        ])
    }
}

final class TrainingLogPRTests: XCTestCase {
    var db: Database!
    var training: TrainingLog!

    override func setUpWithError() throws {
        db = try Database(path: ":memory:")
        training = TrainingLog(database: db)
        try db.saveRecord(
            "2026-11-01",
            exercise: "杠铃卧推",
            sets: [SetEntry(reps: 5, weight: 100)]
        )
    }

    override func tearDown() {
        db?.close()
        db = nil
        training = nil
    }

    func testAppendReportsPROnlyWhenMetricsNewlyImprove() throws {
        let first = try training.append(
            on: "2026-11-08",
            exercise: "杠铃卧推",
            sets: [SetEntry(reps: 5, weight: 110)]
        )
        XCTAssertFalse(first.personalRecords.isEmpty)

        let sameWeight = try training.append(
            on: "2026-11-08",
            exercise: "杠铃卧推",
            sets: [SetEntry(reps: 5, weight: 110)]
        )
        XCTAssertTrue(sameWeight.personalRecords.isEmpty)

        let heavier = try training.append(
            on: "2026-11-08",
            exercise: "杠铃卧推",
            sets: [SetEntry(reps: 5, weight: 115)]
        )
        XCTAssertFalse(heavier.personalRecords.isEmpty)
        XCTAssertTrue(heavier.personalRecords.contains { $0.label == "最大重量" })
    }
}
