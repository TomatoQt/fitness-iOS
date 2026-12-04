import Foundation

func weightOn(history: [(String, Double)], day: String) -> Double? {
    guard !history.isEmpty else { return nil }
    let dates = history.map(\.0)
    var index = dates.firstIndex { $0 > day }.map { $0 - 1 } ?? (dates.count - 1)
    if index < 0 { index = 0 }
    return history[index].1
}

func validateSets(_ sets: [SetEntry], bodyweight: Bool) throws -> [SetEntry] {
    var result: [SetEntry] = []
    for (i, s) in sets.enumerated() {
        let reps = s.reps
        let weight = s.weight
        if reps <= 0 {
            throw GymBoyError.message("第 \(i + 1) 组的次数必须大于 0")
        }
        if weight < 0 && !bodyweight {
            throw GymBoyError.message("第 \(i + 1) 组的重量不能为负数（只有自重动作可以用负数表示助力）")
        }
        if let rir = s.rir, !(0...5).contains(rir) {
            throw GymBoyError.message("第 \(i + 1) 组的 RIR 应在 0 ~ 5 之间")
        }
        result.append(SetEntry(reps: reps, weight: weight, isWarmup: s.isWarmup, rir: s.rir))
    }
    if result.isEmpty {
        throw GymBoyError.message("至少需要一组数据")
    }
    return result
}

func validatePlanItem(_ item: PlanItem, bodyweight: Bool) throws -> PlanItem {
    let sets = item.sets
    if !(1...50).contains(sets) {
        throw GymBoyError.message("“\(item.exercise)”的组数应在 1 ~ 50 之间")
    }
    if !(1...1000).contains(item.repsMin) || !(1...1000).contains(item.repsMax) {
        throw GymBoyError.message("“\(item.exercise)”的次数应在 1 ~ 1000 之间")
    }
    if item.repsMax < item.repsMin {
        throw GymBoyError.message("“\(item.exercise)”的次数范围不对")
    }
    let weight = item.weight
    if let weight {
        let lower = bodyweight ? -300.0 : 0.0
        if !(lower...1000).contains(weight) {
            let hint = bodyweight ? "" : "（不能为负数）"
            throw GymBoyError.message("“\(item.exercise)”的目标重量超出范围\(hint)")
        }
    }
    return PlanItem(
        exercise: item.exercise,
        sets: sets,
        reps: item.repsMax,
        weight: weight,
        category: item.category,
        bwRatio: item.bwRatio,
        repsMin: item.repsMin,
        repsMax: item.repsMax
    )
}
