import Foundation

public let schemaVersion = 2
public let backupFormat = "gym-boy-backup"
public let backupVersion = 2
public let maxBwRatio = 1.5
public let overloadStep = 2.5

public let categories = ["胸", "背", "腿", "肩", "手臂", "核心", "有氧", "其他"]
public let weekdays = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]

/// (名称, 部位, 体重系数)
public let defaultExercises: [(String, String, Double)] = [
    ("杠铃卧推", "胸", 0), ("上斜哑铃卧推", "胸", 0), ("哑铃飞鸟", "胸", 0),
    ("双杠臂屈伸", "胸", 0.95), ("俯卧撑", "胸", 0.65),
    ("硬拉", "背", 0), ("引体向上", "背", 0.95), ("杠铃划船", "背", 0), ("高位下拉", "背", 0),
    ("杠铃深蹲", "腿", 0), ("腿举", "腿", 0), ("罗马尼亚硬拉", "腿", 0), ("保加利亚分腿蹲", "腿", 0),
    ("站姿杠铃推举", "肩", 0), ("哑铃侧平举", "肩", 0), ("面拉", "肩", 0),
    ("杠铃弯举", "手臂", 0), ("锤式弯举", "手臂", 0), ("绳索下压", "手臂", 0),
    ("卷腹", "核心", 0.3), ("悬垂举腿", "核心", 0.35), ("平板支撑", "核心", 0),
]

public struct SetEntry: Hashable, Codable, Sendable {
    public var reps: Int
    public var weight: Double
    public var isWarmup: Bool
    public var rir: Int?

    public init(reps: Int, weight: Double, isWarmup: Bool = false, rir: Int? = nil) {
        self.reps = reps
        self.weight = weight
        self.isWarmup = isWarmup
        self.rir = rir
    }
}

/// 同一重量、同一次数的连续训练组合。顺序按第一次出现，相同组合只累加组数。
public struct SetGroup: Hashable, Sendable {
    public var reps: Int
    public var weight: Double
    public var count: Int
    public var isWarmup: Bool
    public var rir: Int?

    public init(reps: Int, weight: Double, count: Int, isWarmup: Bool = false, rir: Int? = nil) {
        self.reps = reps
        self.weight = weight
        self.count = count
        self.isWarmup = isWarmup
        self.rir = rir
    }

    public var entry: SetEntry { SetEntry(reps: reps, weight: weight, isWarmup: isWarmup, rir: rir) }
}

public func groupSets(_ sets: [SetEntry]) -> [SetGroup] {
    var order: [SetEntry] = []
    var counts: [SetEntry: Int] = [:]
    for set in sets {
        if counts[set] == nil {
            order.append(set)
        }
        counts[set, default: 0] += 1
    }
    return order.map {
        SetGroup(reps: $0.reps, weight: $0.weight, count: counts[$0] ?? 0, isWarmup: $0.isWarmup, rir: $0.rir)
    }
}

public func expandSetGroups(_ groups: [SetGroup]) -> [SetEntry] {
    groups.flatMap { group in
        Array(repeating: group.entry, count: max(0, group.count))
    }
}

public struct PlanItem: Hashable, Sendable {
    public var exercise: String
    public var sets: Int
    /// 与 repsMax 相同，方便仍按单一次数读取的路径。
    public var reps: Int
    public var weight: Double?
    public var category: String
    public var bwRatio: Double
    public var repsMin: Int
    public var repsMax: Int

    public init(
        exercise: String,
        sets: Int,
        reps: Int,
        weight: Double? = nil,
        category: String = "",
        bwRatio: Double = 0,
        repsMin: Int? = nil,
        repsMax: Int? = nil
    ) {
        let lower = repsMin ?? reps
        let upper = repsMax ?? reps
        self.exercise = exercise
        self.sets = sets
        self.reps = upper
        self.weight = weight
        self.category = category
        self.bwRatio = bwRatio
        self.repsMin = lower
        self.repsMax = upper
    }

    public var isBodyweight: Bool { bwRatio > 0 }

    public func describe() -> String {
        let repsText = repsMax > repsMin ? "\(repsMin)–\(repsMax)次" : "\(repsMin)次"
        var text = "\(sets)组×\(repsText)"
        if let weight {
            text += " \(describeWeight(weight, bodyweight: isBodyweight))"
        }
        return text
    }
}

public struct Record: Identifiable, Sendable {
    public var id: Int
    public var trainDate: String
    public var exercise: String
    public var category: String
    public var note: String
    public var sets: [SetEntry]
    public var bwRatio: Double
    public var bodyWeight: Double?

    public init(
        id: Int,
        trainDate: String,
        exercise: String,
        category: String,
        note: String = "",
        sets: [SetEntry] = [],
        bwRatio: Double = 0,
        bodyWeight: Double? = nil
    ) {
        self.id = id
        self.trainDate = trainDate
        self.exercise = exercise
        self.category = category
        self.note = note
        self.sets = sets
        self.bwRatio = bwRatio
        self.bodyWeight = bodyWeight
    }

    public var isBodyweight: Bool { bwRatio > 0 }
    public var workingSets: [SetEntry] { sets.filter { !$0.isWarmup } }

    public func load(_ set: SetEntry) -> Double {
        if !isBodyweight { return set.weight }
        return max(0, (bodyWeight ?? 0) * bwRatio + set.weight)
    }

    public var setCount: Int { workingSets.count }
    public var totalReps: Int { workingSets.reduce(0) { $0 + $1.reps } }

    public var maxWeight: Double {
        let value = workingSets.map(load).max() ?? 0
        return isBodyweight ? (value * 10).rounded() / 10 : value
    }

    public var volume: Double {
        workingSets.reduce(0) { $0 + Double($1.reps) * load($1) }
    }

    public var best1RM: Double {
        workingSets.map { estimate1RM(weight: load($0), reps: $0.reps) }.max() ?? 0
    }

    public func summary() -> String {
        var parts: [String] = []
        var i = 0
        while i < sets.count {
            let current = sets[i]
            var j = i
            while j + 1 < sets.count && sets[j + 1] == current {
                j += 1
            }
            var text = ""
            if current.isWarmup { text += "热身 " }
            text += "\(describeWeight(current.weight, bodyweight: isBodyweight))×\(current.reps)"
            if let rir = current.rir {
                text += " RIR\(rir)"
            }
            if j > i {
                text += "×\(j - i + 1)组"
            }
            parts.append(text)
            i = j + 1
        }
        return parts.joined(separator: "，")
    }
}

public func formatWeight(_ value: Double) -> String {
    if value.rounded() == value {
        return String(Int(value))
    }
    return String(format: "%g", value)
}

public func describeWeight(_ weight: Double, bodyweight: Bool) -> String {
    if !bodyweight {
        return "\(formatWeight(weight))kg"
    }
    if weight == 0 {
        return "自重"
    }
    let sign = weight > 0 ? "+" : ""
    return "自重\(sign)\(formatWeight(weight))kg"
}

public func estimate1RM(weight: Double, reps: Int) -> Double {
    if weight <= 0 || reps <= 0 { return 0 }
    if reps == 1 { return weight }
    return weight * (1 + Double(reps) / 30)
}

public enum GymBoyError: LocalizedError, Equatable {
    case message(String)

    public var errorDescription: String? {
        switch self {
        case .message(let s): return s
        }
    }
}
