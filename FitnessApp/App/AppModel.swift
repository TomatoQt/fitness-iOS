import Foundation
import GymBoyCore
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    enum Tab: Hashable {
        case record, plan, history, body, charts, more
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

    func calendarMarks(from start: Date, to end: Date) -> [String: (kind: String, tip: String)] {
        let startISO = DateISO.string(start)
        let endISO = DateISO.string(end)
        let trained = (try? database.exercisesByDate(start: startISO, end: endISO)) ?? [:]
        let week = (try? database.activePlanWeek())?.1
        let today = Calendar.current.startOfDay(for: Date())
        var marks: [String: (kind: String, tip: String)] = [:]
        var day = Calendar.current.startOfDay(for: start)
        let last = Calendar.current.startOfDay(for: end)
        while day <= last {
            let key = DateISO.string(day)
            if let names = trained[key], !names.isEmpty {
                let text = names.prefix(4).joined(separator: "、")
                let suffix = names.count > 4 ? " 等 \(names.count) 个动作" : ""
                marks[key] = ("trained", "已训练：\(text)\(suffix)")
            } else if let week {
                let items = week[pythonWeekday(day)] ?? []
                if items.isEmpty {
                    marks[key] = ("rest", "计划休息日")
                } else {
                    var seen = Set<String>()
                    let parts = items.map(\.category)
                        .filter { seen.insert($0).inserted }
                        .joined(separator: "、")
                    let overdue = day < today ? "，未记录" : ""
                    marks[key] = ("planned", "计划训练：\(parts)（\(items.count) 个动作）\(overdue)")
                }
            }
            day = Calendar.current.date(byAdding: .day, value: 1, to: day)!
        }
        return marks
    }

    func openEditRecord(_ id: Int) {
        pendingEditRecordID = id
        selectedTab = .record
    }

    deinit {
        database.close()
    }
}

enum AppConstants {
    static let rangeOptions: [(String, Int?)] = [
        ("最近30天", 30),
        ("最近90天", 90),
        ("最近半年", 182),
        ("最近一年", 365),
        ("全部", nil),
    ]
    static let categoryColors: [String: Color] = [
        "胸": Color(red: 0.89, green: 0.34, blue: 0.18),
        "背": Color(red: 0.18, green: 0.44, blue: 0.87),
        "腿": Color(red: 0.16, green: 0.64, blue: 0.35),
        "肩": Color(red: 0.94, green: 0.64, blue: 0.01),
        "手臂": Color(red: 0.56, green: 0.27, blue: 0.68),
        "核心": Color(red: 0.09, green: 0.64, blue: 0.72),
        "有氧": Color(red: 0.91, green: 0.24, blue: 0.55),
        "其他": Color(red: 0.50, green: 0.55, blue: 0.55),
    ]
    static let metricsHelp = """
训练容量 = Σ（重量 × 次数），衡量一次训练的总工作量。

估算1RM 使用 Epley 公式：重量 × (1 + 次数 / 30)，用于比较不同次数区间下的力量水平。

趋势线为最小二乘线性拟合，“+x kg/周”表示平均每周的变化量。

自重动作（在“管理动作”中体重系数 > 0）：有效负荷 = 体重 × 系数 + 附加重量。附加重量填 0 为纯自重，负重填正数，弹力带/助力器填负数。最大重量、训练容量和估算1RM 都按有效负荷计算，体重取训练当天或之前最近一次的记录。

BMI = 体重(kg) ÷ 身高(m)²，按中国成人标准分类，肌肉量大的人会偏高，仅供参考。

训练计划：以一周为单位安排每天的动作，没有动作的日子即休息日；可保存多套计划，其中“当前计划”会显示在记录训练页和日历中。

数据备份：每天第一次启动时自动备份数据库，保留最近 \(BackupService.autoKeep) 天。完整备份会把动作、训练记录、身体数据和训练计划存成一个文件，可在其他设备上恢复。

渐进超负荷：上次各组重量相同且没有掉次数时（有计划则对照目标组数/次数/重量），记录页会提示可增加的重量；从计划填入动作时仍使用计划中的目标重量，需要加码时可用重量旁的 +\(formatWeight(overloadStep))kg 按钮。

破纪录：保存训练后若该动作的最大重量或估算1RM刷新个人最佳，会弹出提示（不含训练容量）。
"""
}

extension String {
    var nilIfEmpty: String? {
        let t = trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
