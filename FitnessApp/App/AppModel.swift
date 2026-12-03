import Combine
import Foundation
import GymBoyCore

@MainActor
final class AppModel: ObservableObject {
    enum Tab: Hashable {
        case record, plan, history, body, charts, export, exercises, backup, more
    }

    let database: Database
    let dataDirectory: URL
    let backupDirectory: URL

    @Published var selectedTab: Tab = .record
    @Published var refreshToken: UInt = 0
    @Published var statusMessage: String = ""
    @Published var pendingEditRecordID: Int?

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
        do {
            self.database = try Database(path: dbURL.path)
        } catch {
            fatalError("无法打开数据库：\(error.localizedDescription)")
        }
        self.dataDirectory = root
        self.backupDirectory = backups
        self.statusMessage = "数据文件：\(dbURL.path)"
    }

    func bumpRefresh(_ message: String = "") {
        refreshToken &+= 1
        if !message.isEmpty {
            statusMessage = message
        }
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

    func openEditRecord(_ id: Int) {
        pendingEditRecordID = id
        selectedTab = .record
    }

    deinit {
        database.close()
    }
}
