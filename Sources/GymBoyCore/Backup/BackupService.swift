import Foundation

public enum BackupService {
    public static let autoPrefix = "gym_boy_"
    public static let autoKeep = 10
    public static let appVersion = "1.3.0"

    /// 每天第一次调用时把数据库复制为 backupDir/gym_boy_YYYYMMDD.db，只保留最近 keep 份。
    /// 当天已备份过则不再覆盖，返回 nil。
    @discardableResult
    public static func autoBackup(
        db: Database,
        backupDir: URL,
        keep: Int = autoKeep,
        today: Date? = nil
    ) throws -> URL? {
        let day = today ?? Date()
        let stamp = Self.dayStamp(day)
        let target = backupDir.appendingPathComponent("\(autoPrefix)\(stamp).db")
        if FileManager.default.fileExists(atPath: target.path) {
            return nil
        }
        try FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)
        try db.backupTo(path: target.path)
        let existing = try FileManager.default.contentsOfDirectory(
            at: backupDir,
            includingPropertiesForKeys: nil
        )
        .filter { $0.lastPathComponent.hasPrefix(autoPrefix) && $0.pathExtension == "db" }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
        if existing.count > keep {
            for old in existing.prefix(existing.count - keep) {
                try? FileManager.default.removeItem(at: old)
            }
        }
        return target
    }

    /// 立即备份一份带时间戳的数据库副本（不参与自动清理）。
    @discardableResult
    public static func snapshot(db: Database, backupDir: URL, reason: String) throws -> URL {
        try FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)
        let stamp = Self.dateTimeStamp(Date())
        let target = backupDir.appendingPathComponent("\(reason)_\(stamp).db")
        try db.backupTo(path: target.path)
        return target
    }

    /// 把全部数据写成完整备份文件，返回写入的数据。
    @discardableResult
    public static func saveFull(db: Database, path: URL) throws -> BackupDocument {
        var data = try db.dump()
        data.appVersion = appVersion
        data.exportedAt = Self.isoDateTime(Date())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.nonConformingFloatEncodingStrategy = .throw
        let json = try encoder.encode(data)
        try json.write(to: path, options: .atomic)
        return data
    }

    /// 读取完整备份文件（只检查格式，内容在 Database.restore 中校验）。
    public static func loadFull(path: URL) throws -> BackupDocument {
        let data: Data
        do {
            data = try Data(contentsOf: path)
        } catch {
            throw GymBoyError.message("无法读取备份文件")
        }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           (obj["format"] as? String) == backupFormat {
            let version = (obj["version"] as? Int) ?? (obj["version"] as? NSNumber)?.intValue ?? 0
            if version > backupVersion {
                throw GymBoyError.message("该备份来自更新版本的 Gym Boy，请先升级程序")
            }
        }
        let decoded: BackupDocument
        do {
            decoded = try JSONDecoder().decode(BackupDocument.self, from: data)
        } catch {
            // 区分「不是 JSON」与「JSON 但不是备份格式」
            if (try? JSONSerialization.jsonObject(with: data)) == nil {
                throw GymBoyError.message("文件不是有效的 JSON")
            }
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               (obj["format"] as? String) != backupFormat {
                throw GymBoyError.message(
                    "这不是 Gym Boy 的完整备份文件。\n“导出”功能生成的 JSON 只用于查看和分析，恢复请使用“文件 → 完整备份…”生成的文件。"
                )
            }
            throw GymBoyError.message(
                "这不是 Gym Boy 的完整备份文件。\n“导出”功能生成的 JSON 只用于查看和分析，恢复请使用“文件 → 完整备份…”生成的文件。"
            )
        }
        if decoded.format != backupFormat {
            throw GymBoyError.message(
                "这不是 Gym Boy 的完整备份文件。\n“导出”功能生成的 JSON 只用于查看和分析，恢复请使用“文件 → 完整备份…”生成的文件。"
            )
        }
        return decoded
    }

    private static func dayStamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyyMMdd"
        return f.string(from: date)
    }

    private static func dateTimeStamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyyMMdd_HHmmss"
        return f.string(from: date)
    }

    private static func isoDateTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f.string(from: date)
    }
}
