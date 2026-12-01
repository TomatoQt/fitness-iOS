import Foundation

/// 当前计划从 since（不早于第一次训练）到今天的逐周执行情况，返回 (计划名, 每周统计)。
/// 统一按当前计划的安排回看历史；今天若还没训练则不计入，避免把“还没去练”算作缺勤。
/// 没有当前计划或没有任何训练记录时返回 nil。
public func activePlanAdherence(
    db: Database,
    today: Date? = nil,
    since: Date? = nil
) throws -> (String, [WeekAdherence])? {
    guard let planned = try db.activePlanWeek(),
          let first = try db.firstTrainDate(),
          let begin0 = DateISO.parse(first) else {
        return nil
    }
    let today = Calendar.current.startOfDay(for: today ?? Date())
    var begin = Calendar.current.startOfDay(for: begin0)
    if let since {
        let sinceDay = Calendar.current.startOfDay(for: since)
        if sinceDay > begin {
            begin = sinceDay
        }
    }
    let trained = try db.exercisesByDate(start: DateISO.string(begin), end: DateISO.string(today))
    let end: Date
    if trained[DateISO.string(today)] != nil {
        end = today
    } else {
        end = Calendar.current.date(byAdding: .day, value: -1, to: today)!
    }
    let weeks = planAdherence(weekPlan: planned.1, trained: trained, start: begin, end: end)
    return (planned.0, weeks)
}
