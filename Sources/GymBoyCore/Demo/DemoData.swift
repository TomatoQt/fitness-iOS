import Foundation

public enum DemoData {
    /// 训练日 -> [(动作, 部位, 起始重量, 每周增重, 次数, 组数)]
    /// 自重动作的重量为附加重量：引体向上从弹力带助力 15kg 逐步过渡到负重
    public static let program: [Int: [(String, String, Double, Double, Int, Int)]] = [
        0: [
            ("杠铃卧推", "胸", 50, 1.25, 8, 4), ("站姿杠铃推举", "肩", 30, 0.6, 8, 3),
            ("哑铃侧平举", "肩", 7, 0.15, 12, 3), ("绳索下压", "手臂", 20, 0.5, 12, 3),
        ],
        2: [
            ("硬拉", "背", 80, 2.5, 5, 3), ("引体向上", "背", -15, 1.25, 8, 4),
            ("杠铃划船", "背", 45, 1.0, 10, 3), ("杠铃弯举", "手臂", 20, 0.5, 10, 3),
        ],
        4: [
            ("杠铃深蹲", "腿", 60, 2.0, 6, 4), ("腿举", "腿", 120, 3.0, 12, 3),
            ("罗马尼亚硬拉", "腿", 50, 1.25, 10, 3), ("悬垂举腿", "核心", 0, 0, 12, 3),
        ],
    ]

    @discardableResult
    public static func populate(_ db: Database, weeks: Int = 16, seed: UInt64 = 7) throws -> Int {
        var rng = SeededGenerator(seed: seed)
        let cal = Calendar(identifier: .gregorian)
        let today = cal.startOfDay(for: Date())
        var start = cal.date(byAdding: .weekOfYear, value: -weeks, to: today)!
        let weekday = pythonWeekday(start)
        start = cal.date(byAdding: .day, value: -weekday, to: start)!

        try db.setHeight(176)
        var items: [ImportRecordItem] = []

        for week in 0..<weeks {
            let weighDay = cal.date(byAdding: .weekOfYear, value: week, to: start)!
            if weighDay <= today {
                let noise = rng.uniform(low: -0.4, high: 0.4)
                let weight = ((76 - 0.2 * Double(week) + noise) * 10).rounded() / 10
                try db.setBodyWeight(DateISO.string(weighDay), weight: weight)
            }
            for (weekday, plan) in program {
                if rng.nextDouble() < 0.1 { continue }
                guard let day = cal.date(byAdding: .day, value: week * 7 + weekday, to: start),
                      day <= today else { continue }
                for (name, category, base, step, reps, count) in plan {
                    let noise = step != 0 ? rng.choice([-2.5, 0, 0, 2.5]) : 0
                    let raw = (base + step * Double(week) + noise) / 2.5
                    let weight = raw.rounded() * 2.5
                    let sets: [SetEntry] = (0..<count).map { i in
                        let drop = (i == count - 1) ? rng.int(in: 0...2) : 0
                        return SetEntry(reps: max(1, reps - drop), weight: weight)
                    }
                    items.append(ImportRecordItem(
                        trainDate: DateISO.string(day),
                        exercise: name,
                        category: category,
                        note: "",
                        sets: sets
                    ))
                }
            }
        }

        let (count, _) = try db.importRecords(items)
        let planId = try db.createPlan("推拉腿三分化")
        for (weekday, plan) in program {
            let items = plan.map { name, _, base, step, reps, sets -> PlanItem in
                let weight: Double? = step != 0
                    ? ((base + step * Double(weeks)) / 2.5).rounded() * 2.5
                    : nil
                return PlanItem(exercise: name, sets: sets, reps: reps, weight: weight)
            }
            try db.setPlanDay(planId, weekday: weekday, items: items)
        }
        return count
    }
}

/// 简易可复现随机数（不必与 Python MT 一致，仅保证同 seed 可复现）。
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    mutating func nextDouble() -> Double {
        Double(next() >> 11) / Double(1 << 53)
    }

    mutating func uniform(low: Double, high: Double) -> Double {
        low + (high - low) * nextDouble()
    }

    mutating func int(in range: ClosedRange<Int>) -> Int {
        let span = UInt64(range.upperBound - range.lowerBound + 1)
        return range.lowerBound + Int(next() % span)
    }

    mutating func choice<T>(_ items: [T]) -> T {
        items[int(in: 0...(items.count - 1))]
    }
}
