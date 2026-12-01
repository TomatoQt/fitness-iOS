import Foundation
import SQLite3

final class SQLiteDB {
    private var db: OpaquePointer?

    init(path: String) throws {
        if path != ":memory:" {
            let dir = URL(fileURLWithPath: path).deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        if sqlite3_open(path, &db) != SQLITE_OK {
            throw GymBoyError.message("无法打开数据库")
        }
        try exec("PRAGMA foreign_keys = ON")
    }

    deinit {
        sqlite3_close(db)
    }

    func close() {
        sqlite3_close(db)
        db = nil
    }

    func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &err) != SQLITE_OK {
            let message = err.map { String(cString: $0) } ?? "SQL 错误"
            sqlite3_free(err)
            throw GymBoyError.message(message)
        }
    }

    @discardableResult
    func run(_ sql: String, params: [any Bindable] = []) throws -> Int {
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        try bind(stmt, params)
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else {
            throw GymBoyError.message(String(cString: sqlite3_errmsg(db)))
        }
        return Int(sqlite3_changes(db))
    }

    func lastInsertRowId() -> Int {
        Int(sqlite3_last_insert_rowid(db))
    }

    func query(_ sql: String, params: [any Bindable] = []) throws -> [[String: SQLiteValue]] {
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        try bind(stmt, params)
        var rows: [[String: SQLiteValue]] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            var row: [String: SQLiteValue] = [:]
            let count = sqlite3_column_count(stmt)
            for i in 0..<count {
                let name = String(cString: sqlite3_column_name(stmt, i))
                switch sqlite3_column_type(stmt, i) {
                case SQLITE_INTEGER:
                    row[name] = .int(Int(sqlite3_column_int64(stmt, i)))
                case SQLITE_FLOAT:
                    row[name] = .double(sqlite3_column_double(stmt, i))
                case SQLITE_TEXT:
                    row[name] = .text(String(cString: sqlite3_column_text(stmt, i)))
                case SQLITE_NULL:
                    row[name] = .null
                default:
                    row[name] = .null
                }
            }
            rows.append(row)
        }
        return rows
    }

    func scalarInt(_ sql: String, params: [any Bindable] = []) throws -> Int? {
        try query(sql, params: params).first?.values.first?.intValue
    }

    func scalarText(_ sql: String, params: [any Bindable] = []) throws -> String? {
        try query(sql, params: params).first?.values.first?.textValue
    }

    func transaction<T>(_ body: () throws -> T) throws -> T {
        try exec("BEGIN IMMEDIATE")
        do {
            let result = try body()
            try exec("COMMIT")
            return result
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }

    func backup(to path: String) throws {
        var dest: OpaquePointer?
        guard sqlite3_open(path, &dest) == SQLITE_OK, let dest else {
            throw GymBoyError.message("无法创建备份文件")
        }
        defer { sqlite3_close(dest) }
        let backup = sqlite3_backup_init(dest, "main", db, "main")
        guard let backup else {
            throw GymBoyError.message("备份初始化失败")
        }
        defer { sqlite3_backup_finish(backup) }
        if sqlite3_backup_step(backup, -1) != SQLITE_DONE {
            throw GymBoyError.message("备份失败")
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != SQLITE_OK {
            throw GymBoyError.message(String(cString: sqlite3_errmsg(db)))
        }
        return stmt
    }

    private func bind(_ stmt: OpaquePointer?, _ params: [any Bindable]) throws {
        for (i, p) in params.enumerated() {
            try p.bind(to: stmt, index: Int32(i + 1))
        }
    }
}

enum SQLiteValue {
    case int(Int)
    case double(Double)
    case text(String)
    case null

    var intValue: Int? {
        switch self {
        case .int(let v): return v
        case .double(let v): return Int(v)
        case .text(let v): return Int(v)
        case .null: return nil
        }
    }

    var doubleValue: Double? {
        switch self {
        case .double(let v): return v
        case .int(let v): return Double(v)
        case .text(let v): return Double(v)
        case .null: return nil
        }
    }

    var textValue: String? {
        switch self {
        case .text(let v): return v
        case .int(let v): return String(v)
        case .double(let v): return String(v)
        case .null: return nil
        }
    }
}

protocol Bindable {
    func bind(to stmt: OpaquePointer?, index: Int32) throws
}

extension Int: Bindable {
    func bind(to stmt: OpaquePointer?, index: Int32) throws {
        sqlite3_bind_int64(stmt, index, Int64(self))
    }
}

extension Double: Bindable {
    func bind(to stmt: OpaquePointer?, index: Int32) throws {
        sqlite3_bind_double(stmt, index, self)
    }
}

extension String: Bindable {
    func bind(to stmt: OpaquePointer?, index: Int32) throws {
        sqlite3_bind_text(stmt, index, self, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
    }
}

extension Optional: Bindable where Wrapped: Bindable {
    func bind(to stmt: OpaquePointer?, index: Int32) throws {
        if let value = self {
            try value.bind(to: stmt, index: index)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }
}

struct SQLNull: Bindable {
    func bind(to stmt: OpaquePointer?, index: Int32) throws {
        sqlite3_bind_null(stmt, index)
    }
}
