import Foundation

public let defaultIncrementKg = 2.5
public let muscleGroupNames = ["胸", "背", "肩", "肱二", "肱三", "股四", "腘绳", "臀", "核心", "其他"]
public let defaultPinnedLiftNames = ["杠铃深蹲", "杠铃卧推", "硬拉", "站姿杠铃推举"]
public let incrementChoices: [Double] = [0.5, 1, 1.25, 2, 2.5, 5]

public struct ExerciseMuscles: Equatable, Sendable {
    public var primary: String
    public var secondary: String?

    public init(primary: String, secondary: String?) {
        self.primary = primary
        self.secondary = secondary
    }
}

/// 主肌群、副肌群。副肌群为 nil 表示「无」。
public let builtinExerciseMuscles: [String: ExerciseMuscles] = [
    "杠铃卧推": ExerciseMuscles(primary: "胸", secondary: "肱三"),
    "上斜哑铃卧推": ExerciseMuscles(primary: "胸", secondary: "肩"),
    "哑铃飞鸟": ExerciseMuscles(primary: "胸", secondary: nil),
    "双杠臂屈伸": ExerciseMuscles(primary: "胸", secondary: "肱三"),
    "俯卧撑": ExerciseMuscles(primary: "胸", secondary: nil),
    "硬拉": ExerciseMuscles(primary: "背", secondary: "腘绳"),
    "引体向上": ExerciseMuscles(primary: "背", secondary: "肱二"),
    "杠铃划船": ExerciseMuscles(primary: "背", secondary: "肱二"),
    "高位下拉": ExerciseMuscles(primary: "背", secondary: "肱二"),
    "杠铃深蹲": ExerciseMuscles(primary: "股四", secondary: "臀"),
    "腿举": ExerciseMuscles(primary: "股四", secondary: nil),
    "罗马尼亚硬拉": ExerciseMuscles(primary: "腘绳", secondary: "臀"),
    "保加利亚分腿蹲": ExerciseMuscles(primary: "股四", secondary: "臀"),
    "站姿杠铃推举": ExerciseMuscles(primary: "肩", secondary: "肱三"),
    "哑铃侧平举": ExerciseMuscles(primary: "肩", secondary: nil),
    "面拉": ExerciseMuscles(primary: "肩", secondary: nil),
    "杠铃弯举": ExerciseMuscles(primary: "肱二", secondary: nil),
    "锤式弯举": ExerciseMuscles(primary: "肱二", secondary: nil),
    "绳索下压": ExerciseMuscles(primary: "肱三", secondary: nil),
    "卷腹": ExerciseMuscles(primary: "核心", secondary: nil),
    "悬垂举腿": ExerciseMuscles(primary: "核心", secondary: nil),
    "平板支撑": ExerciseMuscles(primary: "核心", secondary: nil),
]

public func defaultPrimaryMuscle(name: String, category: String) -> String {
    if let builtin = builtinExerciseMuscles[name] {
        return builtin.primary
    }
    switch category {
    case "胸": return "胸"
    case "背": return "背"
    case "肩": return "肩"
    case "手臂": return "肱二"
    case "腿": return "股四"
    case "核心": return "核心"
    case "其他": return "其他"
    default: return ""
    }
}

public func muscleTitle(_ stored: String) -> String {
    stored.isEmpty ? "不统计" : stored
}

public func secondaryTitle(_ stored: String?) -> String {
    guard let stored, !stored.isEmpty else { return "无" }
    return stored
}

public func validateIncrementKg(_ value: Double) throws -> Double {
    if value <= 0 || value > 20 {
        throw GymBoyError.message("加重量必须大于 0 且不超过 20")
    }
    return value
}
