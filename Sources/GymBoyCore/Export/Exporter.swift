import Foundation

public enum Exporter {
    public static let flatHeaders = ["记录ID", "日期", "动作", "部位", "组号", "次数", "重量(kg)", "有效负荷(kg)", "备注"]
    public static let bodyHeaders = ["日期", "体重(kg)", "BMI", "BMI分类"]
    public static let summaryHeaders = [
        "记录ID", "日期", "动作", "部位", "组数", "总次数", "最大重量(kg)",
        "训练容量(kg)", "估算1RM(kg)", "详情", "备注",
    ]
    public static let bestHeaders = [
        "动作", "部位", "训练次数", "首次训练", "最近训练", "最大重量(kg)",
        "估算1RM(kg)", "单次最大容量(kg)", "累计容量(kg)",
    ]

    private static func chronological(_ records: [Record]) -> [Record] {
        records.sorted { ($0.trainDate, $0.id) < ($1.trainDate, $1.id) }
    }

    public static func flatRows(_ records: [Record]) -> [[Any]] {
        var rows: [[Any]] = []
        for r in chronological(records) {
            for (i, s) in r.sets.enumerated() {
                rows.append([
                    r.id, r.trainDate, r.exercise, r.category, i + 1, s.reps, s.weight,
                    (r.load(s) * 10).rounded() / 10, r.note,
                ])
            }
        }
        return rows
    }

    public static func bodyRows(
        _ bodyWeights: [(String, Double)],
        height: Double?
    ) -> [[Any]] {
        bodyWeights.map { day, weight in
            if let height {
                let value = bmi(weightKg: weight, heightCm: height)
                return [day, weight, (value * 10).rounded() / 10, bmiCategory(value)] as [Any]
            }
            return [day, weight, "", ""] as [Any]
        }
    }

    public static func summaryRows(_ records: [Record]) -> [[Any]] {
        chronological(records).map { r in
            [
                r.id, r.trainDate, r.exercise, r.category, r.setCount, r.totalReps,
                r.maxWeight, (r.volume * 10).rounded() / 10, (r.best1RM * 10).rounded() / 10,
                r.summary(), r.note,
            ] as [Any]
        }
    }

    public static func bestRows(_ records: [Record]) -> [[Any]] {
        personalBests(records).map { b in
            [
                b.exercise, b.category, b.sessions, b.firstDate, b.lastDate,
                b.maxWeight, (b.best1RM * 10).rounded() / 10, (b.maxVolume * 10).rounded() / 10,
                (b.totalVolume * 10).rounded() / 10,
            ] as [Any]
        }
    }

    public static func exportCSV(records: [Record], to path: URL) throws {
        var lines: [String] = [csvLine(flatHeaders)]
        for row in flatRows(records) {
            lines.append(csvLine(row.map(stringify)))
        }
        // utf-8-sig：Excel 直接打开时中文不乱码
        var text = "\u{FEFF}" + lines.joined(separator: "\n")
        if !text.hasSuffix("\n") { text += "\n" }
        try text.write(to: path, atomically: true, encoding: .utf8)
    }

    public static func exportJSON(
        records: [Record],
        to path: URL,
        bodyWeights: [(String, Double)]? = nil,
        height: Double? = nil
    ) throws {
        let recordObjs: [[String: Any]] = chronological(records).map { r in
            [
                "id": r.id,
                "date": r.trainDate,
                "exercise": r.exercise,
                "category": r.category,
                "note": r.note,
                "bodyweight_ratio": r.bwRatio,
                "body_weight": r.bodyWeight as Any,
                "sets": r.sets.enumerated().map { i, s in
                    [
                        "set_no": i + 1,
                        "reps": s.reps,
                        "weight": s.weight,
                        "load": (r.load(s) * 10).rounded() / 10,
                    ] as [String: Any]
                },
                "stats": [
                    "set_count": r.setCount,
                    "total_reps": r.totalReps,
                    "max_weight": r.maxWeight,
                    "volume": (r.volume * 10).rounded() / 10,
                    "estimated_1rm": (r.best1RM * 10).rounded() / 10,
                ] as [String: Any],
            ]
        }
        let body: [[String: Any]] = bodyRows(bodyWeights ?? [], height: height).map { row in
            [
                "date": row[0],
                "weight": row[1],
                "bmi": row[2],
                "bmi_category": row[3],
            ]
        }
        let root: [String: Any] = [
            "profile": ["height_cm": height as Any],
            "body_weights": body,
            "records": recordObjs,
        ]
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: path, options: .atomic)
    }

    public static func exportExcel(
        records: [Record],
        to path: URL,
        bodyWeights: [(String, Double)]? = nil,
        height: Double? = nil
    ) throws {
        var sheets: [(name: String, headers: [String], rows: [[Any]])] = [
            ("训练明细", flatHeaders, flatRows(records)),
            ("记录汇总", summaryHeaders, summaryRows(records)),
            ("个人最佳", bestHeaders, bestRows(records)),
        ]
        if let bodyWeights, !bodyWeights.isEmpty {
            sheets.append(("身体数据", bodyHeaders, bodyRows(bodyWeights, height: height)))
        }
        try XLSXWriter.write(sheets: sheets, to: path)
    }

    public static func export(
        records: [Record],
        to path: URL,
        bodyWeights: [(String, Double)]? = nil,
        height: Double? = nil
    ) throws {
        let suffix = path.pathExtension.lowercased()
        switch suffix {
        case "xlsx":
            try exportExcel(records: records, to: path, bodyWeights: bodyWeights, height: height)
        case "csv":
            try exportCSV(records: records, to: path)
        case "json":
            try exportJSON(records: records, to: path, bodyWeights: bodyWeights, height: height)
        default:
            let label = suffix.isEmpty ? "（无扩展名）" : ".\(suffix)"
            throw GymBoyError.message("不支持的导出格式：\(label)，可选 .xlsx / .csv / .json")
        }
    }

    /// 读取本程序导出的 CSV（训练明细格式），按记录分组返回。
    public static func readCSV(from path: URL) throws -> [ImportRecordItem] {
        let data = try Data(contentsOf: path)
        var text = try decodeCSVText(data)
        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
        }
        let rows = parseCSV(text)
        guard let header = rows.first else {
            throw GymBoyError.message("CSV 缺少必要的列：次数、日期、动作、重量(kg)")
        }
        var fieldIndex: [String: Int] = [:]
        for (i, name) in header.enumerated() {
            if fieldIndex[name] == nil { fieldIndex[name] = i }
        }
        let required = ["日期", "动作", "次数", "重量(kg)"]
        let missing = required.filter { fieldIndex[$0] == nil }
        if !missing.isEmpty {
            throw GymBoyError.message("CSV 缺少必要的列：" + missing.sorted().joined(separator: "、"))
        }

        var groups: [String: ImportRecordItem] = [:]
        var order: [String] = []
        var setRows: [String: [(Int, SetEntry)]] = [:]

        for (lineNo, row) in rows.dropFirst().enumerated() {
            func field(_ name: String) -> String {
                guard let i = fieldIndex[name], i < row.count else { return "" }
                return row[i]
            }
            let repsText = field("次数")
            let weightText = field("重量(kg)")
            guard let repsValue = Double(repsText), !repsValue.isNaN else {
                throw GymBoyError.message("第 \(lineNo + 2) 行的次数/重量不是有效数字")
            }
            let reps = Int(repsValue)
            guard let weight = Double(weightText.isEmpty ? "0" : weightText) else {
                throw GymBoyError.message("第 \(lineNo + 2) 行的次数/重量不是有效数字")
            }
            let setNo = Int(Double(field("组号")) ?? 0)
            let exercise = field("动作").trimmingCharacters(in: .whitespacesAndNewlines)
            if exercise.isEmpty {
                throw GymBoyError.message("第 \(lineNo + 2) 行缺少动作名称")
            }
            let date = field("日期").trimmingCharacters(in: .whitespacesAndNewlines)
            let key = "\(field("记录ID"))|\(date)|\(exercise)"
            if groups[key] == nil {
                groups[key] = ImportRecordItem(
                    trainDate: date,
                    exercise: exercise,
                    category: field("部位").trimmingCharacters(in: .whitespacesAndNewlines),
                    note: field("备注").trimmingCharacters(in: .whitespacesAndNewlines),
                    sets: []
                )
                order.append(key)
            }
            setRows[key, default: []].append((setNo, SetEntry(reps: reps, weight: weight)))
        }

        return order.compactMap { key in
            guard var item = groups[key] else { return nil }
            item.sets = (setRows[key] ?? []).sorted { $0.0 < $1.0 }.map(\.1)
            return item
        }
    }

    // MARK: - CSV helpers

    /// 解码 CSV 文本。优先 UTF-8（含 BOM），再试 UTF-16，最后兼容中文 Excel 常见的 GB18030/GBK。
    /// 不要回退到 ISO-8859-1：它对任意字节都能“成功”，会把中文静默变成乱码。
    static func decodeCSVText(_ data: Data) throws -> String {
        if let text = String(data: data, encoding: .utf8) {
            return text
        }
        if let text = String(data: data, encoding: .utf16) {
            return text
        }
        let gb18030 = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
        if let text = String(data: data, encoding: gb18030) {
            return text
        }
        throw GymBoyError.message("无法识别 CSV 文件编码，请用 UTF-8 重新导出后再导入")
    }

    private static func stringify(_ value: Any) -> String {
        switch value {
        case let s as String: return s
        case let i as Int: return String(i)
        case let d as Double:
            if d.rounded() == d { return String(Int(d)) }
            return String(format: "%g", d)
        default: return "\(value)"
        }
    }

    private static func csvLine(_ fields: [String]) -> String {
        fields.map(escapeCSV).joined(separator: ",")
    }

    private static func escapeCSV(_ field: String) -> String {
        if field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r") {
            return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return field
    }

    private static func parseCSV(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 2
                        continue
                    }
                    inQuotes = false
                    i += 1
                    continue
                }
                field.append(c)
                i += 1
            } else if c == "\"" {
                inQuotes = true
                i += 1
            } else if c == "," {
                row.append(field)
                field = ""
                i += 1
            } else if c == "\n" {
                row.append(field)
                rows.append(row)
                row = []
                field = ""
                i += 1
            } else if c == "\r" {
                row.append(field)
                rows.append(row)
                row = []
                field = ""
                i += 1
                if i < chars.count, chars[i] == "\n" { i += 1 }
            } else {
                field.append(c)
                i += 1
            }
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows.filter { !($0.count == 1 && $0[0].isEmpty) }
    }
}
