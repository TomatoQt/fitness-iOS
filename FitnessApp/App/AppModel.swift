import Combine
import Foundation
import GymBoyCore

@MainActor
final class AppModel: ObservableObject {
    enum Tab: Hashable {
        case record, plan, history, charts, more
    }

    enum Change {
        case training, exercises, plans, body
    }

    struct RecordFocus: Equatable {
        var date: String
        var exercise: String
    }

    private let database: Database
    let training: TrainingLog
    let plans: PlanBoard
    let library: ExerciseLibrary
    let body: BodyLog
    let charts: ChartQueries

    let dataDirectory: URL
    let backupDirectory: URL

    @Published var selectedTab: Tab = .record
    @Published var trainingRevision: UInt = 0
    @Published var exerciseRevision: UInt = 0
    @Published var planRevision: UInt = 0
    @Published var bodyRevision: UInt = 0
    @Published var statusMessage: String = ""
    @Published var pendingRecordFocus: RecordFocus?

    init() {
        let fm = FileManager.default
        let support = (try? fm.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let root = support.appendingPathComponent("FitnessApp", isDirectory: true)
        let backups = root.appendingPathComponent("backups", isDirectory: true)
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        try? fm.createDirectory(at: backups, withIntermediateDirectories: true)

        let dbURL = root.appendingPathComponent("gym_boy.db")
        let database: Database
        do {
            database = try Database(path: dbURL.path)
        } catch {
            fatalError("无法打开数据库：\(error.localizedDescription)")
        }
        self.database = database
        self.training = TrainingLog(database: database)
        self.plans = PlanBoard(database: database)
        self.library = ExerciseLibrary(database: database)
        self.body = BodyLog(database: database)
        self.charts = ChartQueries(database: database)
        self.dataDirectory = root
        self.backupDirectory = backups
        self.statusMessage = "数据文件：\(dbURL.path)"
    }

    func didChange(_ changes: Change..., message: String = "") {
        for change in changes {
            switch change {
            case .training: trainingRevision &+= 1
            case .exercises: exerciseRevision &+= 1
            case .plans: planRevision &+= 1
            case .body: bodyRevision &+= 1
            }
        }
        if !message.isEmpty {
            statusMessage = message
        }
    }

    func didChangeAll(_ message: String = "") {
        didChange(.training, .exercises, .plans, .body, message: message)
    }

    func runAutoBackup() {
        do {
            if let url = try BackupService.autoBackup(
                db: database,
                backupDir: backupDirectory,
                keep: BackupService.autoKeep
            ) {
                statusMessage = "已自动备份：\(url.lastPathComponent)"
            }
        } catch {
            statusMessage = "自动备份失败：\(error.localizedDescription)"
        }
    }

    func calendarMarks(from start: Date, to end: Date) -> [String: DayMark] {
        let startISO = DateISO.string(start)
        let endISO = DateISO.string(end)
        let trained = (try? database.exercisesByDate(start: startISO, end: endISO)) ?? [:]
        let week = (try? database.activePlanWeek())?.1
        return dayMarks(from: start, to: end, trained: trained, week: week)
    }

    func openRecord(date: String, exercise: String) {
        pendingRecordFocus = RecordFocus(date: date, exercise: exercise)
        selectedTab = .record
    }

    func recordsForExport() throws -> [GymBoyCore.Record] {
        try database.getRecords()
    }

    func exportContext() throws -> (records: [GymBoyCore.Record], weights: [(String, Double)], height: Double?) {
        (try database.getRecords(), try database.listBodyWeights(), try database.getHeight())
    }

    func importRecords(_ items: [ImportRecordItem], skipDuplicates: Bool) throws -> (imported: Int, skipped: Int) {
        let result = try database.importRecords(items, skipDuplicates: skipDuplicates)
        didChange(.training, .exercises, message: "已导入 \(result.imported) 条，跳过 \(result.skipped) 条")
        return result
    }

    func makeFullBackup(at url: URL) throws {
        _ = try BackupService.saveFull(db: database, path: url)
    }

    func restoreFull(from url: URL) throws -> (count: Int, snapshotName: String) {
        let safety = try BackupService.snapshot(
            db: database,
            backupDir: backupDirectory,
            reason: "before_restore"
        )
        let doc = try BackupService.loadFull(path: url)
        let count = try database.restore(doc)
        didChangeAll("已从完整备份恢复 \(count) 条训练记录（恢复前已备份为 \(safety.lastPathComponent)）")
        return (count, safety.lastPathComponent)
    }

    func loadDemo() throws -> Int {
        _ = try BackupService.snapshot(db: database, backupDir: backupDirectory, reason: "before_demo")
        let exercisesJSON: [[String: Any]] = defaultExercises.map {
            ["name": $0.0, "category": $0.1, "bw_ratio": $0.2]
        }
        let empty: [String: Any] = [
            "format": backupFormat,
            "version": 1,
            "profile": [String: Any](),
            "exercises": exercisesJSON,
            "body_weights": [[String: Any]](),
            "records": [[String: Any]](),
            "plans": [[String: Any]](),
        ]
        _ = try database.restore(jsonObject: empty)
        let count = try DemoData.populate(database)
        didChangeAll("已加载演示数据（\(count) 条记录）")
        return count
    }

    deinit {
        database.close()
    }
}
