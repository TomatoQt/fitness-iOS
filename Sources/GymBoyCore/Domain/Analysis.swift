import Foundation

public enum Metric: String, CaseIterable, Sendable {
    case maxWeight = "最大重量"
    case best1RM = "估算1RM"
    case volume = "训练容量"
    case totalReps = "总次数"
    case setCount = "组数"

    public var unit: String {
        switch self {
        case .totalReps: return "次"
        case .setCount: return "组"
        default: return "kg"
        }
    }

    func value(of record: Record) -> Double {
        switch self {
        case .maxWeight: return record.maxWeight
        case .best1RM: return record.best1RM
        case .volume: return record.volume
        case .totalReps: return Double(record.totalReps)
        case .setCount: return Double(record.setCount)
        }
    }

    var combinesWithMax: Bool {
        self == .maxWeight || self == .best1RM
    }
}

public func exerciseSeries(records: [Record], metric: Metric) -> (dates: [Date], values: [Double]) {
    var byDate: [String: [Double]] = [:]
    for r in records {
        byDate[r.trainDate, default: []].append(metric.value(of: r))
    }
    let days = byDate.keys.sorted()
    let values = days.map { day -> Double in
        let vals = byDate[day]!
        return metric.combinesWithMax ? (vals.max() ?? 0) : vals.reduce(0, +)
    }
    let dates = days.compactMap { DateISO.parse($0) }
    return (dates, values)
}

public func linearTrend(dates: [Date], values: [Double]) -> (fitted: [Double], perWeek: Double)? {
    guard dates.count >= 3, dates.count == values.count else { return nil }
    let xs = dates.map { Double($0.timeIntervalSince1970 / 86400) }
    let n = Double(xs.count)
    let meanX = xs.reduce(0, +) / n
    let meanY = values.reduce(0, +) / n
    let denom = xs.reduce(0) { $0 + ($1 - meanX) * ($1 - meanX) }
    guard denom != 0 else { return nil }
    let slope = zip(xs, values).reduce(0) { $0 + ($1.0 - meanX) * ($1.1 - meanY) } / denom
    let intercept = meanY - slope * meanX
    let fitted = xs.map { slope * $0 + intercept }
    return (fitted, slope * 7)
}

public func bmi(weightKg: Double, heightCm: Double) -> Double {
    weightKg / pow(heightCm / 100, 2)
}

private let bmiLevels: [(Double, String)] = [(28, "肥胖"), (24, "超重"), (18.5, "正常"), (0, "偏瘦")]

public func bmiCategory(_ value: Double) -> String {
    bmiLevels.first { value >= $0.0 }!.1
}

public func weekStart(_ day: Date) -> Date {
    let cal = Calendar(identifier: .gregorian)
    let weekday = cal.component(.weekday, from: day) // 1=Sun ... 7=Sat
    let mondayOffset = (weekday + 5) % 7 // Mon=0
    return cal.startOfDay(for: cal.date(byAdding: .day, value: -mondayOffset, to: day)!)
}

public func weeklyVolume(records: [Record]) -> (weeks: [Date], series: [String: [Double]]) {
    guard !records.isEmpty else { return ([], [:]) }
    var totals: [Date: [String: Double]] = [:]
    for r in records {
        guard let d = DateISO.parse(r.trainDate) else { continue }
        let w = weekStart(d)
        totals[w, default: [:]][r.category, default: 0] += r.volume
    }
    let weeks = totals.keys.sorted()
    guard let first = weeks.first, let last = weeks.last else { return ([], [:]) }
    var filled: [Date] = []
    var cur = first
    while cur <= last {
        filled.append(cur)
        cur = Calendar.current.date(byAdding: .weekOfYear, value: 1, to: cur)!
    }
    let categories = Set(totals.values.flatMap(\.keys)).sorted()
    var series: [String: [Double]] = [:]
    for c in categories {
        series[c] = filled.map { totals[$0]?[c] ?? 0 }
    }
    return (filled, series)
}

public func setsByCategory(_ records: [Record]) -> [(String, Int)] {
    var result: [String: Int] = [:]
    for r in records { result[r.category, default: 0] += r.setCount }
    return result.sorted { $0.value > $1.value }
}

public func setsByExercise(_ records: [Record]) -> [(String, Int)] {
    var result: [String: Int] = [:]
    for r in records { result[r.exercise, default: 0] += r.setCount }
    return result.sorted { $0.value > $1.value }
}

public struct PersonalBest: Sendable {
    public var exercise: String
    public var category: String
    public var sessions: Int
    public var firstDate: String
    public var lastDate: String
    public var maxWeight: Double
    public var best1RM: Double
    public var maxVolume: Double
    public var totalVolume: Double
}

public func personalBests(_ records: [Record]) -> [PersonalBest] {
    var groups: [String: [Record]] = [:]
    for r in records { groups[r.exercise, default: []].append(r) }
    var result: [PersonalBest] = []
    for (name, recs) in groups {
        let dates = recs.map(\.trainDate)
        result.append(PersonalBest(
            exercise: name,
            category: recs[0].category,
            sessions: Set(dates).count,
            firstDate: dates.min()!,
            lastDate: dates.max()!,
            maxWeight: recs.map(\.maxWeight).max()!,
            best1RM: recs.map(\.best1RM).max()!,
            maxVolume: recs.map(\.volume).max()!,
            totalVolume: recs.map(\.volume).reduce(0, +)
        ))
    }
    return result.sorted { ($0.lastDate, $0.exercise) > ($1.lastDate, $1.exercise) }
}

public struct PRHit: Sendable {
    public var label: String
    public var value: Double
    public var previous: Double
    public var unit: String
}

public func newRecords(record: Record, history: [Record]) -> [PRHit] {
    let key = (record.trainDate, record.id)
    let earlier = history.filter {
        $0.exercise == record.exercise && ($0.trainDate, $0.id) < key
    }
    guard !earlier.isEmpty else { return [] }
    var result: [PRHit] = []
    let metrics: [(KeyPath<Record, Double>, String, String)] = [
        (\.maxWeight, "最大重量", "kg"),
        (\.best1RM, "估算1RM", "kg"),
    ]
    for (kp, label, unit) in metrics {
        let value = record[keyPath: kp]
        let best = earlier.map { $0[keyPath: kp] }.max()!
        if value > best + 1e-9 {
            result.append(PRHit(label: label, value: value, previous: best, unit: unit))
        }
    }
    return result
}

public func suggestOverload(
    record: Record,
    targetReps: Int? = nil,
    targetSets: Int? = nil,
    targetWeight: Double? = nil,
    step: Double = overloadStep
) -> Double? {
    let sets = record.sets.filter { !$0.isWarmup }
    guard !sets.isEmpty else { return nil }
    if targetReps != nil || targetSets != nil || targetWeight != nil {
        let needSets = targetSets ?? sets.count
        let needReps = targetReps ?? 1
        let base: Double
        let qualifying: [SetEntry]
        if let targetWeight {
            base = targetWeight
            qualifying = sets.filter { $0.weight + 1e-9 >= targetWeight && $0.reps >= needReps }
        } else {
            guard Set(sets.map(\.weight)).count == 1 else { return nil }
            base = sets[0].weight
            qualifying = sets.filter { $0.reps >= needReps }
        }
        guard qualifying.count >= needSets else { return nil }
        return base + step
    }
    guard sets.count >= 2 else { return nil }
    guard Set(sets.map(\.weight)).count == 1 else { return nil }
    guard !sets.contains(where: { $0.reps < sets[0].reps }) else { return nil }
    return sets[0].weight + step
}

public func overloadMessage(record: Record, suggested: Double) -> String {
    let current = describeWeight(record.sets[0].weight, bodyweight: record.isBodyweight)
    let next = describeWeight(suggested, bodyweight: record.isBodyweight)
    return "建议渐进超负荷：上次已达标（\(current)），本次可试 \(next)（+\(formatWeight(overloadStep)) kg）。"
}

public struct WeekAdherence: Sendable {
    public var week: Date
    public var plannedDays: Int
    public var doneDays: Int
    public var plannedItems: Int
    public var doneItems: Int
    public var extraDays: Int
}

public func planAdherence(
    weekPlan: [Int: [PlanItem]],
    trained: [String: [String]],
    start: Date,
    end: Date
) -> [WeekAdherence] {
    var weeks: [Date: WeekAdherence] = [:]
    var day = Calendar.current.startOfDay(for: start)
    let endDay = Calendar.current.startOfDay(for: end)
    while day <= endDay {
        let monday = weekStart(day)
        var w = weeks[monday] ?? WeekAdherence(
            week: monday, plannedDays: 0, doneDays: 0, plannedItems: 0, doneItems: 0, extraDays: 0
        )
        let iso = DateISO.string(day)
        let names = Set(trained[iso] ?? [])
        let weekday = pythonWeekday(day)
        let planned = Set((weekPlan[weekday] ?? []).map(\.exercise))
        if !planned.isEmpty {
            w.plannedDays += 1
            w.doneDays += names.isEmpty ? 0 : 1
            w.plannedItems += planned.count
            w.doneItems += planned.intersection(names).count
        } else if !names.isEmpty {
            w.extraDays += 1
        }
        weeks[monday] = w
        day = Calendar.current.date(byAdding: .day, value: 1, to: day)!
    }
    return weeks.keys.sorted().compactMap { weeks[$0] }
}

public func adherenceTotals(_ weeks: [WeekAdherence]) -> [String: Int] {
    [
        "planned_days": weeks.reduce(0) { $0 + $1.plannedDays },
        "done_days": weeks.reduce(0) { $0 + $1.doneDays },
        "planned_items": weeks.reduce(0) { $0 + $1.plannedItems },
        "done_items": weeks.reduce(0) { $0 + $1.doneItems },
        "extra_days": weeks.reduce(0) { $0 + $1.extraDays },
    ]
}

/// Python date.weekday(): Mon=0 ... Sun=6
public func pythonWeekday(_ date: Date) -> Int {
    let wd = Calendar(identifier: .gregorian).component(.weekday, from: date)
    return (wd + 5) % 7
}

public enum DateISO {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyy-MM-dd"
        f.isLenient = false
        return f
    }()

    public static func parse(_ s: String) -> Date? { formatter.date(from: s) }
    public static func string(_ d: Date) -> String { formatter.string(from: d) }
    public static func validate(_ value: String) throws -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        // 与 Python date.fromisoformat 一致：只接受严格的 YYYY-MM-DD
        guard trimmed.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil,
              let d = parse(trimmed), string(d) == trimmed else {
            throw GymBoyError.message("日期“\(value)”格式不正确，应为 YYYY-MM-DD")
        }
        return trimmed
    }
}
