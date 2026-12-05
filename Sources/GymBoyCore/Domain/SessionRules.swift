import Foundation

public let defaultRestSeconds = 90
public let defaultBarbellKg = 20.0
public let minRestSeconds = 15
public let maxRestSeconds = 5 * 60

public func clampedRestSeconds(_ value: Int) -> Int {
    min(maxRestSeconds, max(minRestSeconds, value))
}

public enum SessionAdvice: Equatable, Sendable {
    case numeric(weight: Double, reps: Int)
    case hold(weight: Double, reps: Int)

    public var weight: Double {
        switch self {
        case .numeric(let weight, _), .hold(let weight, _): return weight
        }
    }

    public var reps: Int {
        switch self {
        case .numeric(_, let reps), .hold(_, let reps): return reps
        }
    }

    public var detailLine: String {
        switch self {
        case .numeric(let weight, let reps):
            return "本次可试 \(formatWeight(weight)) kg × \(reps)"
        case .hold:
            return "上次已接近力竭，本次保持原重量"
        }
    }

    /// 收起卡片上的「建议」。接近力竭时不写数字建议。
    public var suggestionLabel: String? {
        switch self {
        case .numeric(let weight, let reps):
            return "\(formatWeight(weight)) kg × \(reps)"
        case .hold:
            return nil
        }
    }
}

public func sessionAdvice(sets: [SetEntry], plan: PlanItem?, incrementKg: Double) -> SessionAdvice? {
    let working = sets.filter { !$0.isWarmup }
    guard !working.isEmpty else { return nil }
    guard Set(working.map(\.weight)).count == 1 else { return nil }
    let weight = working[0].weight

    if let plan {
        let lower = plan.repsMin
        let upper = plan.repsMax
        let hitLower = working.filter { $0.reps >= lower }
        if hitLower.count < plan.sets { return nil }
        let hitUpper = working.filter { $0.reps >= upper }
        if hitUpper.count >= plan.sets {
            if nearFailure(hitUpper) {
                return .hold(weight: weight, reps: hitUpper.map(\.reps).min() ?? upper)
            }
            let nextReps = lower == upper ? upper : lower
            return .numeric(weight: weight + incrementKg, reps: nextReps)
        }
        if nearFailure(hitLower) {
            return .hold(weight: weight, reps: hitLower.map(\.reps).min() ?? lower)
        }
        let lowest = hitLower.map(\.reps).min() ?? lower
        return .numeric(weight: weight, reps: min(upper, lowest + 1))
    }

    guard working.count >= 2 else { return nil }
    guard !working.contains(where: { $0.reps < working[0].reps }) else { return nil }
    return .numeric(weight: weight + incrementKg, reps: working[0].reps)
}

private func nearFailure(_ sets: [SetEntry]) -> Bool {
    sets.contains { set in
        guard let rir = set.rir else { return false }
        return rir <= 1
    }
}

public struct DayRecordSlice: Equatable, Sendable {
    public var id: Int
    public var note: String
    public var sets: [SetEntry]

    public init(id: Int, note: String, sets: [SetEntry]) {
        self.id = id
        self.note = note
        self.sets = sets
    }
}

public struct MergedDayExercise: Equatable, Sendable {
    public var keepId: Int
    public var note: String
    public var sets: [SetEntry]
    public var deleteIds: [Int]

    public init(keepId: Int, note: String, sets: [SetEntry], deleteIds: [Int]) {
        self.keepId = keepId
        self.note = note
        self.sets = sets
        self.deleteIds = deleteIds
    }
}

public func mergeSameDayExercise(existing: [DayRecordSlice], incoming: [SetEntry]) -> MergedDayExercise {
    let ordered = existing.sorted { $0.id < $1.id }
    let note: String
    if let first = ordered.first, !first.note.isEmpty {
        note = first.note
    } else {
        note = ordered.first(where: { !$0.note.isEmpty })?.note ?? ""
    }
    return MergedDayExercise(
        keepId: ordered.first?.id ?? 0,
        note: note,
        sets: ordered.flatMap(\.sets) + incoming,
        deleteIds: ordered.dropFirst().map(\.id)
    )
}

public func stallCount(_ values: [Double]) -> Int {
    guard values.count >= 2 else { return 0 }
    var count = 0
    var index = values.count - 1
    while index >= 1 {
        if values[index] > values[index - 1] + 1e-9 { break }
        count += 1
        index -= 1
    }
    return count
}

public func liftDelta(_ values: [Double]) -> Double? {
    guard values.count >= 2 else { return nil }
    return values[values.count - 1] - values[values.count - 2]
}

public struct PinnedLiftSnapshot: Equatable, Sendable {
    public var exercise: String
    public var latest1RM: Double
    public var delta: Double?
    public var stallCount: Int

    public init(exercise: String, latest1RM: Double, delta: Double?, stallCount: Int) {
        self.exercise = exercise
        self.latest1RM = latest1RM
        self.delta = delta
        self.stallCount = stallCount
    }
}

public func sessionBest1RMs(records: [Record], exercise: String) -> [Double] {
    let relevant = records.filter { $0.exercise == exercise && !$0.workingSets.isEmpty }
    let grouped = Dictionary(grouping: relevant, by: \.trainDate)
    return grouped.keys.sorted().map { day in
        grouped[day]?.map(\.best1RM).max() ?? 0
    }
}

public func pinnedLiftSnapshots(records: [Record], names: [String]) -> [PinnedLiftSnapshot] {
    names.compactMap { name in
        let sessions = sessionBest1RMs(records: records, exercise: name)
        guard let latest = sessions.last else { return nil }
        return PinnedLiftSnapshot(
            exercise: name,
            latest1RM: latest,
            delta: liftDelta(sessions),
            stallCount: stallCount(sessions)
        )
    }
}

public func muscleSetTotals(records: [Record], muscles: [String: ExerciseMuscles]) -> [String: Double] {
    var totals: [String: Double] = [:]
    for record in records {
        addMuscleSets(of: record, muscles: muscles, into: &totals)
    }
    return totals
}

public func weeklyMuscleSets(
    records: [Record],
    muscles: [String: ExerciseMuscles]
) -> (weeks: [Date], series: [String: [Double]]) {
    guard !records.isEmpty else { return ([], [:]) }
    var totals: [Date: [String: Double]] = [:]
    for record in records {
        guard let day = DateISO.parse(record.trainDate) else { continue }
        var bucket: [String: Double] = [:]
        addMuscleSets(of: record, muscles: muscles, into: &bucket)
        guard !bucket.isEmpty else { continue }
        let week = weekStart(day)
        for (muscle, count) in bucket {
            totals[week, default: [:]][muscle, default: 0] += count
        }
    }
    let weeks = totals.keys.sorted()
    guard let first = weeks.first, let last = weeks.last else { return ([], [:]) }
    var filled: [Date] = []
    var cursor = first
    while cursor <= last {
        filled.append(cursor)
        cursor = Calendar.current.date(byAdding: .weekOfYear, value: 1, to: cursor)!
    }
    let names = muscleGroupNames.filter { name in
        totals.values.contains { ($0[name] ?? 0) > 0 }
    }
    var series: [String: [Double]] = [:]
    for name in names {
        series[name] = filled.map { totals[$0]?[name] ?? 0 }
    }
    return (filled, series)
}

public func formatSetCount(_ value: Double) -> String {
    if abs(value - value.rounded()) < 1e-9 {
        return String(Int(value.rounded()))
    }
    return String(format: "%.1f", value)
}

private func addMuscleSets(
    of record: Record,
    muscles: [String: ExerciseMuscles],
    into totals: inout [String: Double]
) {
    guard let spec = muscles[record.exercise], !spec.primary.isEmpty else { return }
    let count = Double(record.workingSets.count)
    guard count > 0 else { return }
    totals[spec.primary, default: 0] += count
    if let secondary = spec.secondary, !secondary.isEmpty {
        totals[secondary, default: 0] += count * 0.5
    }
}

public enum PlateLoad: Equatable, Sendable {
    case plates(perSideKg: Double, plates: [Double])
    case lighterThanBar
    case cannotMatch(perSideKg: Double)
}

public let plateDenominations: [Double] = [25, 20, 15, 10, 5, 2.5, 1.25]

public func plateLoad(targetKg: Double, barKg: Double) -> PlateLoad {
    if targetKg + 1e-9 < barKg {
        return .lighterThanBar
    }
    let perSide = (targetKg - barKg) / 2
    let units = perSide / 0.25
    let rounded = units.rounded()
    if abs(units - rounded) > 1e-6 || Int(rounded) % 5 != 0 {
        return .cannotMatch(perSideKg: perSide)
    }
    var left = Int(rounded)
    if left == 0 {
        return .plates(perSideKg: 0, plates: [])
    }
    let denomUnits = [100, 80, 60, 40, 20, 10, 5]
    var plates: [Double] = []
    for (unit, kg) in zip(denomUnits, plateDenominations) {
        while left >= unit {
            plates.append(kg)
            left -= unit
        }
    }
    if left != 0 {
        return .cannotMatch(perSideKg: perSide)
    }
    return .plates(perSideKg: Double(Int(rounded)) * 0.25, plates: plates)
}

public func plateLoadText(targetKg: Double, barKg: Double) -> String {
    switch plateLoad(targetKg: targetKg, barKg: barKg) {
    case .plates(let perSide, let plates):
        if plates.isEmpty {
            return "每侧 \(formatWeight(perSide)) kg"
        }
        let list = plates.map(formatWeight).joined(separator: " + ")
        return "每侧 \(formatWeight(perSide)) kg：\(list)"
    case .lighterThanBar:
        return "目标轻于杠铃杆，不用加片，或改用更轻的杆"
    case .cannotMatch(let perSide):
        return "每侧 \(formatWeight(perSide)) kg，现有杠铃片无法配齐"
    }
}

public func sessionTargetLine(_ item: PlanItem) -> String {
    let repsText = item.repsMax > item.repsMin
        ? "\(item.repsMin)–\(item.repsMax) 次"
        : "\(item.repsMin) 次"
    var text = "\(item.sets) 组 × \(repsText)"
    if let weight = item.weight {
        text += " " + describeWeight(weight, bodyweight: item.isBodyweight)
    }
    return text
}

public func collapsedCardLine(
    name: String,
    workingSets: Int,
    plannedSets: Int?,
    suggestion: String?
) -> String {
    var text = name
    if let plannedSets {
        text += " · \(workingSets)/\(plannedSets) 组"
    } else {
        text += " · \(workingSets) 组"
    }
    if let suggestion, !suggestion.isEmpty {
        text += " · 建议 \(suggestion)"
    }
    return text
}

public func lastPerformanceLine(date: String?, summary: String?) -> String {
    guard let date, let summary, !summary.isEmpty else {
        return "尚无该动作的历史记录"
    }
    let parts = date.split(separator: "-")
    let short = parts.count == 3 ? "\(parts[1])-\(parts[2])" : date
    return "上次 \(short) · \(summary)"
}
