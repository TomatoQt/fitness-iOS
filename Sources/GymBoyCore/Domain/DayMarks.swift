import Foundation

public struct DayMark: Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable {
        case trained
        case planned
        case rest
    }

    public var kind: Kind
    public var tip: String

    public init(kind: Kind, tip: String) {
        self.kind = kind
        self.tip = tip
    }
}

/// 把已训练动作和当前计划铺成日历标记。没有计划时，未训练的日子不标记。
public func dayMarks(
    from start: Date,
    to end: Date,
    trained: [String: [String]],
    week: [Int: [PlanItem]]?,
    today: Date = Date()
) -> [String: DayMark] {
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: today)
    var marks: [String: DayMark] = [:]
    var day = calendar.startOfDay(for: start)
    let last = calendar.startOfDay(for: end)
    while day <= last {
        let key = DateISO.string(day)
        if let names = trained[key], !names.isEmpty {
            let text = names.prefix(4).joined(separator: "、")
            let suffix = names.count > 4 ? " 等 \(names.count) 个动作" : ""
            marks[key] = DayMark(kind: .trained, tip: "已训练：\(text)\(suffix)")
        } else if let week {
            let items = week[pythonWeekday(day)] ?? []
            if items.isEmpty {
                marks[key] = DayMark(kind: .rest, tip: "计划休息日")
            } else {
                var seen = Set<String>()
                let parts = items.map(\.category)
                    .filter { seen.insert($0).inserted }
                    .joined(separator: "、")
                let overdue = day < today ? "，未记录" : ""
                marks[key] = DayMark(
                    kind: .planned,
                    tip: "计划训练：\(parts)（\(items.count) 个动作）\(overdue)"
                )
            }
        }
        day = calendar.date(byAdding: .day, value: 1, to: day)!
    }
    return marks
}
