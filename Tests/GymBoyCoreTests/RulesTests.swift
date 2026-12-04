import XCTest
@testable import GymBoyCore

final class RulesTests: XCTestCase {
    func testBuiltinMusclesAndCategoryFallback() {
        XCTAssertEqual(defaultPrimaryMuscle(name: "硬拉", category: "背"), "背")
        XCTAssertEqual(builtinExerciseMuscles["硬拉"]?.secondary, "腘绳")
        XCTAssertEqual(builtinExerciseMuscles["杠铃深蹲"]?.primary, "股四")
        XCTAssertEqual(builtinExerciseMuscles["杠铃深蹲"]?.secondary, "臀")
        XCTAssertEqual(builtinExerciseMuscles["哑铃飞鸟"]?.secondary, nil)
        XCTAssertEqual(defaultPrimaryMuscle(name: "跑步", category: "有氧"), "")
        XCTAssertEqual(defaultPrimaryMuscle(name: "未知腿", category: "腿"), "股四")
        XCTAssertEqual(defaultPrimaryMuscle(name: "未知手臂", category: "手臂"), "肱二")
        XCTAssertEqual(defaultIncrementKg, 2.5)
    }

    func testWarmupIsExcludedFromScores() {
        var record = sampleRecord(sets: [
            SetEntry(reps: 10, weight: 20, isWarmup: true),
            SetEntry(reps: 5, weight: 100),
            SetEntry(reps: 5, weight: 90),
        ])
        XCTAssertEqual(record.volume, 100 * 5 + 90 * 5, accuracy: 1e-9)
        XCTAssertEqual(record.maxWeight, 100, accuracy: 1e-9)
        XCTAssertEqual(record.best1RM, estimate1RM(weight: 100, reps: 5), accuracy: 1e-9)
        XCTAssertEqual(record.setCount, 2)
        XCTAssertEqual(record.summary(), "热身 20kg×10，100kg×5，90kg×5")

        record.sets = [SetEntry(reps: 5, weight: 200, isWarmup: true)]
        XCTAssertEqual(record.volume, 0)
        XCTAssertEqual(record.maxWeight, 0)
        XCTAssertEqual(record.best1RM, 0)
    }

    func testSummaryKeepsWarmupWorkAndRIRApart() {
        let record = sampleRecord(sets: [
            SetEntry(reps: 8, weight: 60, isWarmup: true),
            SetEntry(reps: 8, weight: 60),
            SetEntry(reps: 5, weight: 60, rir: 2),
            SetEntry(reps: 5, weight: 60, rir: 2),
            SetEntry(reps: 5, weight: 60, rir: 1),
        ])
        XCTAssertEqual(record.summary(), "热身 60kg×8，60kg×8，60kg×5 RIR2×2组，60kg×5 RIR1")
    }

    func testWarmupDoesNotCreatePersonalRecord() {
        let earlier = sampleRecord(
            id: 1,
            date: "2026-11-01",
            sets: [SetEntry(reps: 5, weight: 100)]
        )
        let warmupOnly = sampleRecord(
            id: 2,
            date: "2026-11-08",
            sets: [SetEntry(reps: 3, weight: 140, isWarmup: true), SetEntry(reps: 5, weight: 100)]
        )
        XCTAssertTrue(newRecords(record: warmupOnly, history: [earlier, warmupOnly]).isEmpty)

        let heavier = sampleRecord(
            id: 3,
            date: "2026-11-15",
            sets: [SetEntry(reps: 5, weight: 110)]
        )
        XCTAssertFalse(newRecords(record: heavier, history: [earlier, heavier]).isEmpty)
    }

    func testMergeKeepsEarliestNoteAndAppendsSets() {
        let merged = mergeSameDayExercise(
            existing: [
                DayRecordSlice(id: 5, note: "累", sets: [SetEntry(reps: 5, weight: 70)]),
                DayRecordSlice(id: 2, note: "", sets: [SetEntry(reps: 8, weight: 60)]),
                DayRecordSlice(id: 9, note: "后补", sets: [SetEntry(reps: 3, weight: 80)]),
            ],
            incoming: [SetEntry(reps: 3, weight: 90)]
        )
        XCTAssertEqual(merged.keepId, 2)
        XCTAssertEqual(merged.note, "累")
        XCTAssertEqual(merged.deleteIds, [5, 9])
        XCTAssertEqual(merged.sets, [
            SetEntry(reps: 8, weight: 60),
            SetEntry(reps: 5, weight: 70),
            SetEntry(reps: 3, weight: 80),
            SetEntry(reps: 3, weight: 90),
        ])
    }

    func testMergePrefersEarliestNonEmptyNote() {
        let merged = mergeSameDayExercise(
            existing: [DayRecordSlice(id: 1, note: "先写的", sets: [SetEntry(reps: 5, weight: 100)])],
            incoming: [SetEntry(reps: 5, weight: 100, isWarmup: true)]
        )
        XCTAssertEqual(merged.note, "先写的")
        XCTAssertEqual(merged.sets.count, 2)
        XCTAssertNotEqual(merged.sets[0], merged.sets[1])
    }

    func testSessionAdviceExamples() {
        let plan = PlanItem(exercise: "杠铃卧推", sets: 3, reps: 12, repsMin: 8, repsMax: 12)
        func advice(_ sets: [SetEntry], increment: Double = 2.5, planned: PlanItem? = plan) -> SessionAdvice? {
            sessionAdvice(sets: sets, plan: planned, incrementKg: increment)
        }

        XCTAssertEqual(
            advice([
                SetEntry(reps: 12, weight: 60),
                SetEntry(reps: 12, weight: 60),
                SetEntry(reps: 12, weight: 60),
            ]),
            .numeric(weight: 62.5, reps: 8)
        )
        XCTAssertEqual(
            advice([
                SetEntry(reps: 10, weight: 60),
                SetEntry(reps: 10, weight: 60),
                SetEntry(reps: 9, weight: 60),
            ]),
            .numeric(weight: 60, reps: 10)
        )
        XCTAssertEqual(
            advice([
                SetEntry(reps: 12, weight: 60, rir: 1),
                SetEntry(reps: 12, weight: 60),
                SetEntry(reps: 12, weight: 60),
            ]),
            .hold(weight: 60, reps: 12)
        )
        XCTAssertNil(advice([
            SetEntry(reps: 12, weight: 60),
            SetEntry(reps: 12, weight: 60),
        ]))
        XCTAssertNil(advice([
            SetEntry(reps: 12, weight: 60),
            SetEntry(reps: 10, weight: 62.5),
            SetEntry(reps: 8, weight: 62.5),
        ]))
        XCTAssertEqual(
            advice([
                SetEntry(reps: 8, weight: 20, isWarmup: true),
                SetEntry(reps: 12, weight: 60),
                SetEntry(reps: 12, weight: 60),
                SetEntry(reps: 12, weight: 60, rir: 3),
            ]),
            .numeric(weight: 62.5, reps: 8)
        )
        XCTAssertEqual(
            advice(
                [SetEntry(reps: 8, weight: 12), SetEntry(reps: 8, weight: 12)],
                increment: 2,
                planned: nil
            ),
            .numeric(weight: 14, reps: 8)
        )
        XCTAssertNil(advice(
            [SetEntry(reps: 8, weight: 12)],
            increment: 2,
            planned: nil
        ))
    }

    func testNearFailureBlocksRepIncrease() {
        let plan = PlanItem(exercise: "杠铃卧推", sets: 3, reps: 12, repsMin: 8, repsMax: 12)
        let advice = sessionAdvice(
            sets: [
                SetEntry(reps: 10, weight: 60, rir: 1),
                SetEntry(reps: 10, weight: 60),
                SetEntry(reps: 9, weight: 60),
            ],
            plan: plan,
            incrementKg: 2.5
        )
        XCTAssertEqual(advice, .hold(weight: 60, reps: 9))
        XCTAssertEqual(advice?.detailLine, "上次已接近力竭，本次保持原重量")
        XCTAssertNil(advice?.suggestionLabel)
        XCTAssertEqual(
            SessionAdvice.numeric(weight: 62.5, reps: 8).detailLine,
            "本次可试 62.5 kg × 8"
        )
    }

    func testFixedRepsHoldTheSameRepsWhenIncreasing() {
        let plan = PlanItem(exercise: "杠铃深蹲", sets: 5, reps: 5)
        let advice = sessionAdvice(
            sets: Array(repeating: SetEntry(reps: 5, weight: 100, rir: 2), count: 5),
            plan: plan,
            incrementKg: 2.5
        )
        XCTAssertEqual(advice, .numeric(weight: 102.5, reps: 5))
    }

    func testStallCountStopsWhenTheLiftGoesUp() {
        XCTAssertEqual(stallCount([100, 110, 110, 108]), 2)
        XCTAssertEqual(stallCount([100, 105, 104, 106]), 0)
        XCTAssertEqual(stallCount([100, 100]), 1)
        XCTAssertEqual(stallCount([100]), 0)
        XCTAssertNil(liftDelta([100]))
        XCTAssertEqual(liftDelta([100, 110, 108]), -2)
    }

    func testMuscleSetMath() {
        let side = sampleRecord(exercise: "哑铃侧平举", category: "肩", sets: [
            SetEntry(reps: 12, weight: 6),
            SetEntry(reps: 12, weight: 6),
            SetEntry(reps: 12, weight: 6),
        ])
        let dead = sampleRecord(id: 2, exercise: "硬拉", category: "背", sets: [
            SetEntry(reps: 5, weight: 60, isWarmup: true),
            SetEntry(reps: 5, weight: 140),
            SetEntry(reps: 5, weight: 140),
        ])
        let cardio = sampleRecord(id: 3, exercise: "跑步", category: "有氧", sets: [
            SetEntry(reps: 1, weight: 0),
        ])
        let muscles: [String: ExerciseMuscles] = [
            "哑铃侧平举": ExerciseMuscles(primary: "肩", secondary: nil),
            "硬拉": ExerciseMuscles(primary: "背", secondary: "腘绳"),
            "跑步": ExerciseMuscles(primary: "", secondary: nil),
        ]
        let totals = muscleSetTotals(records: [side, dead, cardio], muscles: muscles)
        XCTAssertEqual(totals["肩"], 3)
        XCTAssertEqual(totals["背"], 2)
        XCTAssertEqual(totals["腘绳"], 1)
        XCTAssertNil(totals["有氧"])
        XCTAssertNil(totals[""])
        XCTAssertEqual(formatSetCount(1), "1")
        XCTAssertEqual(formatSetCount(1.5), "1.5")
        XCTAssertEqual(formatSetCount(0.5), "0.5")
        XCTAssertEqual(dead.volume, 140 * 10, accuracy: 1e-9)
        XCTAssertEqual(setsByCategory([dead]).first?.0, "背")
        XCTAssertEqual(setsByCategory([dead]).first?.1, 2)
    }

    func testPlateLoad() {
        XCTAssertEqual(plateLoad(targetKg: 60, barKg: 20), .plates(perSideKg: 20, plates: [20]))
        XCTAssertEqual(plateLoadText(targetKg: 60, barKg: 20), "每侧 20 kg：20")
        XCTAssertEqual(plateLoad(targetKg: 50, barKg: 20), .plates(perSideKg: 15, plates: [15]))
        XCTAssertEqual(plateLoad(targetKg: 62.5, barKg: 20), .plates(perSideKg: 21.25, plates: [20, 1.25]))
        XCTAssertEqual(plateLoadText(targetKg: 62.5, barKg: 20), "每侧 21.25 kg：20 + 1.25")
        XCTAssertEqual(plateLoad(targetKg: 15, barKg: 20), .lighterThanBar)
        XCTAssertEqual(plateLoadText(targetKg: 15, barKg: 20), "目标轻于杠铃杆，不用加片，或改用更轻的杆")
        XCTAssertEqual(plateLoad(targetKg: 61, barKg: 20), .cannotMatch(perSideKg: 20.5))
        XCTAssertEqual(plateLoadText(targetKg: 61, barKg: 20), "每侧 20.5 kg，现有杠铃片无法配齐")
        XCTAssertEqual(clampedRestSeconds(0), 15)
        XCTAssertEqual(clampedRestSeconds(90), 90)
        XCTAssertEqual(clampedRestSeconds(400), 300)
        XCTAssertEqual(defaultRestSeconds, 90)
        XCTAssertEqual(defaultBarbellKg, 20)
    }

    func testPlanTargetLineAndCollapsedSuggestion() {
        let ranged = PlanItem(exercise: "杠铃卧推", sets: 3, reps: 12, repsMin: 8, repsMax: 12)
        XCTAssertEqual(ranged.describe(), "3组×8–12次")
        XCTAssertEqual(ranged.reps, 12)
        XCTAssertEqual(sessionTargetLine(ranged), "3 组 × 8–12 次")
        let fixed = PlanItem(exercise: "杠铃深蹲", sets: 4, reps: 5, weight: 100)
        XCTAssertEqual(fixed.describe(), "4组×5次 100kg")
        XCTAssertEqual(sessionTargetLine(fixed), "4 组 × 5 次 100kg")
        XCTAssertEqual(
            collapsedCardLine(name: "杠铃深蹲", workingSets: 0, plannedSets: 5, suggestion: "100 kg × 5"),
            "杠铃深蹲 · 0/5 组 · 建议 100 kg × 5"
        )
        XCTAssertEqual(
            collapsedCardLine(name: "杠铃深蹲", workingSets: 1, plannedSets: 5, suggestion: nil),
            "杠铃深蹲 · 1/5 组"
        )
    }

    private func sampleRecord(
        id: Int = 1,
        date: String = "2026-12-01",
        exercise: String = "杠铃卧推",
        category: String = "胸",
        sets: [SetEntry]
    ) -> Record {
        Record(
            id: id,
            trainDate: date,
            exercise: exercise,
            category: category,
            sets: sets
        )
    }
}

final class SchemaV2Tests: XCTestCase {
    func testFreshDatabaseSeedsMusclesIncrementAndPins() throws {
        let db = try Database(path: ":memory:")
        defer { db.close() }
        XCTAssertEqual(try db.schemaVersion(), 2)
        let bench = try db.exerciseProfiles().first { $0.name == "杠铃卧推" }
        XCTAssertEqual(bench?.incrementKg, 2.5)
        XCTAssertEqual(bench?.primaryMuscle, "胸")
        XCTAssertEqual(bench?.secondaryMuscle, "肱三")
        XCTAssertEqual(try db.pinnedLifts(), ["杠铃深蹲", "杠铃卧推", "硬拉", "站姿杠铃推举"])
    }

    func testMigratesUserVersion1() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let path = tmp.appendingPathComponent("v1.db").path
        let raw = try SQLiteDB(path: path)
        try raw.exec("""
            PRAGMA user_version = 1;
            CREATE TABLE exercises (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL UNIQUE,
                category TEXT NOT NULL DEFAULT '其他',
                bw_ratio REAL NOT NULL DEFAULT 0
            );
            CREATE TABLE records (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                train_date TEXT NOT NULL,
                exercise_id INTEGER NOT NULL,
                note TEXT NOT NULL DEFAULT '',
                created_at TEXT NOT NULL DEFAULT (datetime('now', 'localtime'))
            );
            CREATE TABLE sets (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                record_id INTEGER NOT NULL,
                set_no INTEGER NOT NULL,
                reps INTEGER NOT NULL,
                weight REAL NOT NULL
            );
            CREATE TABLE body_weights (measure_date TEXT PRIMARY KEY, weight REAL NOT NULL);
            CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);
            CREATE TABLE plans (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE);
            CREATE TABLE plan_items (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                plan_id INTEGER NOT NULL,
                weekday INTEGER NOT NULL,
                position INTEGER NOT NULL,
                exercise_id INTEGER NOT NULL,
                sets INTEGER NOT NULL,
                reps INTEGER NOT NULL,
                weight REAL
            );
            INSERT INTO exercises(name, category, bw_ratio) VALUES ('硬拉', '背', 0), ('自编', '手臂', 0);
            INSERT INTO plans(name) VALUES ('旧计划');
            INSERT INTO plan_items(plan_id, weekday, position, exercise_id, sets, reps, weight)
                VALUES (1, 0, 1, 1, 3, 5, 100);
            INSERT INTO records(train_date, exercise_id, note) VALUES ('2026-11-01', 1, '');
            INSERT INTO sets(record_id, set_no, reps, weight) VALUES (1, 1, 5, 100);
            """)
        raw.close()

        let db = try Database(path: path)
        defer { db.close() }
        XCTAssertEqual(try db.schemaVersion(), 2)
        let dead = try db.exerciseProfiles().first { $0.name == "硬拉" }
        XCTAssertEqual(dead?.primaryMuscle, "背")
        XCTAssertEqual(dead?.secondaryMuscle, "腘绳")
        XCTAssertEqual(dead?.incrementKg, 2.5)
        let custom = try db.exerciseProfiles().first { $0.name == "自编" }
        XCTAssertEqual(custom?.primaryMuscle, "肱二")
        XCTAssertNil(custom?.secondaryMuscle)
        let item = try db.getPlanWeek(1)[0]?.first
        XCTAssertEqual(item?.repsMin, 5)
        XCTAssertEqual(item?.repsMax, 5)
        XCTAssertEqual(item?.reps, 5)
        let record = try db.getRecords()[0]
        XCTAssertEqual(record.sets, [SetEntry(reps: 5, weight: 100)])
        XCTAssertFalse(record.sets[0].isWarmup)
        XCTAssertEqual(record.volume, 500, accuracy: 1e-9)
        XCTAssertEqual(try db.pinnedLifts(), ["硬拉"])
    }

    func testAppendSetsMergesSameDayAndRemoveSetDropsTheRecord() throws {
        let db = try Database(path: ":memory:")
        defer { db.close() }
        _ = try db.saveRecord(
            "2026-12-01",
            exercise: "杠铃卧推",
            sets: [SetEntry(reps: 8, weight: 60)],
            note: ""
        )
        _ = try db.appendSets(
            on: "2026-12-01",
            exercise: "杠铃卧推",
            sets: [
                SetEntry(reps: 8, weight: 60, isWarmup: true),
                SetEntry(reps: 5, weight: 80, rir: 2),
            ]
        )
        let records = try db.getRecords(exercise: "杠铃卧推")
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records[0].sets, [
            SetEntry(reps: 8, weight: 60),
            SetEntry(reps: 8, weight: 60, isWarmup: true),
            SetEntry(reps: 5, weight: 80, rir: 2),
        ])
        XCTAssertEqual(records[0].volume, 60 * 8 + 80 * 5, accuracy: 1e-9)
        try db.removeSet(on: "2026-12-01", exercise: "杠铃卧推", at: 0)
        XCTAssertEqual(try db.getRecord(records[0].id)?.sets.count, 2)
        try db.removeSet(on: "2026-12-01", exercise: "杠铃卧推", at: 0)
        try db.removeSet(on: "2026-12-01", exercise: "杠铃卧推", at: 0)
        XCTAssertTrue(try db.getRecords(exercise: "杠铃卧推").isEmpty)
    }

    func testPlanRangePersistsRepsAsUpperBound() throws {
        let db = try Database(path: ":memory:")
        defer { db.close() }
        let plan = try db.createPlan("区间")
        try db.setPlanDay(plan, weekday: 1, items: [
            PlanItem(exercise: "杠铃卧推", sets: 3, reps: 8, weight: nil, repsMin: 8, repsMax: 12),
        ])
        let item = try db.getPlanWeek(plan)[1]?.first
        XCTAssertEqual(item?.repsMin, 8)
        XCTAssertEqual(item?.repsMax, 12)
        XCTAssertEqual(item?.reps, 12)
        XCTAssertEqual(item?.describe(), "3组×8–12次")
        let reps = try db.db.scalarInt("SELECT reps FROM plan_items WHERE plan_id = ?", params: [plan])
        XCTAssertEqual(reps, 12)
        XCTAssertThrowsError(try db.setPlanDay(plan, weekday: 1, items: [
            PlanItem(exercise: "杠铃卧推", sets: 3, reps: 10, repsMin: 12, repsMax: 8),
        ]))
    }

    func testIncrementAndPinnedLimits() throws {
        let db = try Database(path: ":memory:")
        defer { db.close() }
        XCTAssertThrowsError(try db.addExercise("坏步长", incrementKg: 0))
        XCTAssertThrowsError(try db.addExercise("太大", incrementKg: 21))
        try db.addExercise("哑铃推举", category: "肩", incrementKg: 2, primaryMuscle: "肩")
        XCTAssertEqual(try db.exerciseProfiles().first { $0.name == "哑铃推举" }?.incrementKg, 2)
        try db.setPinnedLifts(["哑铃推举", "硬拉"])
        XCTAssertEqual(try db.pinnedLifts(), ["哑铃推举", "硬拉"])
        XCTAssertThrowsError(try db.setPinnedLifts(["1", "2", "3", "4", "5"]))
        try db.updateExercise("哑铃推举", newName: "坐姿哑铃推举", category: "肩", bwRatio: 0)
        XCTAssertEqual(try db.pinnedLifts(), ["坐姿哑铃推举", "硬拉"])
    }

    func testBackupReadsV1WritesV2AndRejectsNewer() throws {
        let db = try Database(path: ":memory:")
        defer { db.close() }
        let v1: [String: Any] = [
            "format": backupFormat,
            "version": 1,
            "profile": ["height_cm": 180],
            "exercises": [
                ["name": "杠铃卧推", "category": "胸", "bw_ratio": 0],
                ["name": "自编弯举", "category": "手臂", "bw_ratio": 0],
            ],
            "body_weights": [],
            "records": [[
                "date": "2026-11-01",
                "exercise": "杠铃卧推",
                "note": "",
                "sets": [["reps": 8, "weight": 60], ["reps": 8, "weight": 60]],
            ]],
            "plans": [[
                "name": "旧",
                "active": true,
                "week": [
                    [["exercise": "杠铃卧推", "sets": 4, "reps": 8, "weight": 60]],
                    [], [], [], [], [], [],
                ],
            ]],
        ]
        _ = try db.restore(jsonObject: v1)
        let restored = try db.getRecords()[0]
        XCTAssertEqual(restored.volume, 60 * 16, accuracy: 1e-9)
        XCTAssertFalse(restored.sets[0].isWarmup)
        XCTAssertNil(restored.sets[0].rir)
        let bench = try db.exerciseProfiles().first { $0.name == "杠铃卧推" }
        XCTAssertEqual(bench?.incrementKg, 2.5)
        XCTAssertEqual(bench?.primaryMuscle, "胸")
        XCTAssertEqual(bench?.secondaryMuscle, "肱三")
        let custom = try db.exerciseProfiles().first { $0.name == "自编弯举" }
        XCTAssertEqual(custom?.primaryMuscle, "肱二")
        let planItem = try db.activePlanWeek()?.1[0]?.first
        XCTAssertEqual(planItem?.repsMin, 8)
        XCTAssertEqual(planItem?.repsMax, 8)

        _ = try db.appendSets(on: "2026-11-01", exercise: "杠铃卧推", sets: [
            SetEntry(reps: 10, weight: 20, isWarmup: true, rir: 5),
        ])
        try db.setPlanDay(try db.activePlanId()!, weekday: 0, items: [
            PlanItem(exercise: "杠铃卧推", sets: 4, reps: 12, weight: 60, repsMin: 8, repsMax: 12),
        ])
        let dumped = try db.dump()
        XCTAssertEqual(dumped.version, 2)
        XCTAssertEqual(dumped.records[0].sets.last?.isWarmup, true)
        XCTAssertEqual(dumped.records[0].sets.last?.rir, 5)
        XCTAssertEqual(dumped.plans[0].week[0][0].repsMin, 8)
        XCTAssertEqual(dumped.plans[0].week[0][0].repsMax, 12)

        let other = try Database(path: ":memory:")
        defer { other.close() }
        _ = try other.restore(dumped)
        XCTAssertEqual(try other.getRecords()[0].sets.last?.isWarmup, true)
        XCTAssertEqual(try other.getRecords()[0].sets.last?.rir, 5)
        XCTAssertEqual(try other.activePlanWeek()?.1[0]?.first?.repsMax, 12)

        var tooNew = v1
        tooNew["version"] = 3
        XCTAssertThrowsError(try db.restore(jsonObject: tooNew)) { error in
            XCTAssertTrue(String(describing: error).contains("更新"))
        }
        XCTAssertEqual(try db.getRecords().count, 1)
    }
}

final class AdherenceDataTests: XCTestCase {
    func testActivePlanAdherenceUsesFetchedDataOnly() throws {
        let db = try Database(path: ":memory:")
        defer { db.close() }
        let plan = try db.createPlan("计划")
        try db.setPlanDay(plan, weekday: 0, items: [
            PlanItem(exercise: "杠铃卧推", sets: 3, reps: 8),
        ])
        try db.saveRecord("2026-11-02", exercise: "杠铃卧推", sets: [SetEntry(reps: 8, weight: 60)])
        let planned = try db.activePlanWeek()!
        let first = try db.firstTrainDate()
        let trained = try db.exercisesByDate(start: "2026-11-02", end: "2026-11-04")
        let result = activePlanAdherence(
            planName: planned.0,
            weekPlan: planned.1,
            firstTrainDate: first,
            trained: trained,
            today: DateISO.parse("2026-11-04")!
        )
        XCTAssertEqual(result?.1.first?.plannedDays, 1)
        XCTAssertEqual(result?.1.first?.doneItems, 1)
        XCTAssertNil(activePlanAdherence(
            planName: nil,
            weekPlan: nil,
            firstTrainDate: first,
            trained: trained,
            today: DateISO.parse("2026-11-04")!
        ))
    }
}
