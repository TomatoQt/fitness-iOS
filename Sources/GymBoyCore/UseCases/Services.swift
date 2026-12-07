import Foundation

public struct SessionCard: Identifiable, Sendable {
    public var id: String { exercise }
    public var exercise: String
    public var category: String
    public var bwRatio: Double
    public var incrementKg: Double
    public var plan: PlanItem?
    public var sets: [SetEntry]
    public var lastDate: String?
    public var lastSummary: String?
    public var advice: SessionAdvice?
    public var lastWeight: Double?
    public var lastReps: Int?

    public init(
        exercise: String,
        category: String,
        bwRatio: Double,
        incrementKg: Double,
        plan: PlanItem?,
        sets: [SetEntry],
        lastDate: String?,
        lastSummary: String?,
        advice: SessionAdvice?,
        lastWeight: Double?,
        lastReps: Int?
    ) {
        self.exercise = exercise
        self.category = category
        self.bwRatio = bwRatio
        self.incrementKg = incrementKg
        self.plan = plan
        self.sets = sets
        self.lastDate = lastDate
        self.lastSummary = lastSummary
        self.advice = advice
        self.lastWeight = lastWeight
        self.lastReps = lastReps
    }

    public var workingCount: Int { sets.filter { !$0.isWarmup }.count }
    public var isBodyweight: Bool { bwRatio > 0 }
}

public struct DaySession: Sendable {
    public var date: String
    public var hasActivePlan: Bool
    public var planName: String?
    public var plannedCards: [SessionCard]
    public var extraCards: [SessionCard]
    public var bodyWeight: Double?
    public var profiles: [Database.ExerciseProfile]

    public init(
        date: String,
        hasActivePlan: Bool,
        planName: String?,
        plannedCards: [SessionCard],
        extraCards: [SessionCard],
        bodyWeight: Double?,
        profiles: [Database.ExerciseProfile]
    ) {
        self.date = date
        self.hasActivePlan = hasActivePlan
        self.planName = planName
        self.plannedCards = plannedCards
        self.extraCards = extraCards
        self.bodyWeight = bodyWeight
        self.profiles = profiles
    }
}

public struct LoggedSetResult: Sendable {
    public var personalRecords: [PRHit]

    public init(personalRecords: [PRHit]) {
        self.personalRecords = personalRecords
    }
}

public struct TrainingLog {
    public let database: Database

    public init(database: Database) {
        self.database = database
    }

    public func loadDay(_ date: String) throws -> DaySession {
        let date = try DateISO.validate(date)
        let profiles = try database.exerciseProfiles()
        let active = try database.activePlanWeek()
        let weekday = pythonWeekday(DateISO.parse(date)!)
        let planItems = active?.1[weekday] ?? []
        let today = try database.getRecords(start: date, end: date).sorted { $0.id < $1.id }
        var grouped: [String: [Record]] = [:]
        for record in today {
            grouped[record.exercise, default: []].append(record)
        }
        let profileMap = Dictionary(uniqueKeysWithValues: profiles.map { ($0.name, $0) })
        let plannedNames = Set(planItems.map(\.exercise))
        var planned: [SessionCard] = []
        for item in planItems {
            planned.append(try makeCard(
                exercise: item.exercise,
                plan: item,
                today: grouped[item.exercise] ?? [],
                profile: profileMap[item.exercise],
                date: date
            ))
        }
        var extras: [SessionCard] = []
        var seen = plannedNames
        for record in today where seen.insert(record.exercise).inserted {
            extras.append(try makeCard(
                exercise: record.exercise,
                plan: nil,
                today: grouped[record.exercise] ?? [],
                profile: profileMap[record.exercise],
                date: date
            ))
        }
        return DaySession(
            date: date,
            hasActivePlan: active != nil,
            planName: active?.0,
            plannedCards: planned,
            extraCards: extras,
            bodyWeight: try database.bodyWeightOn(date),
            profiles: profiles
        )
    }

    public func preview(exercise: String, on date: String) throws -> SessionCard {
        let date = try DateISO.validate(date)
        let profiles = try database.exerciseProfiles()
        let profile = profiles.first { $0.name == exercise }
        let active = try database.activePlanWeek()
        let weekday = pythonWeekday(DateISO.parse(date)!)
        let plan = active?.1[weekday]?.first { $0.exercise == exercise }
        let today = try database.getRecords(exercise: exercise, start: date, end: date)
        return try makeCard(exercise: exercise, plan: plan, today: today, profile: profile, date: date)
    }

    @discardableResult
    public func append(on date: String, exercise: String, sets: [SetEntry]) throws -> LoggedSetResult {
        let date = try DateISO.validate(date)
        let before = try database.getRecords(exercise: exercise, start: date, end: date)
        let previous: [String: Double] = [
            "最大重量": before.map(\.maxWeight).max() ?? 0,
            "估算1RM": before.map(\.best1RM).max() ?? 0,
        ]
        let id = try database.appendSets(on: date, exercise: exercise, sets: sets)
        guard let saved = try database.getRecord(id) else {
            throw GymBoyError.message("保存后未能读回记录")
        }
        let history = try database.getRecords(exercise: exercise)
        let hits = sets.contains(where: { !$0.isWarmup })
            ? newRecords(record: saved, history: history).filter {
                $0.value > (previous[$0.label] ?? 0) + 1e-9
            }
            : []
        return LoggedSetResult(personalRecords: hits)
    }

    public func removeSet(on date: String, exercise: String, at index: Int) throws {
        try database.removeSet(on: date, exercise: exercise, at: index)
    }

    public func deleteDay(on date: String, exercise: String) throws {
        try database.deleteExerciseDay(on: date, exercise: exercise)
    }

    public func history(start: String?, end: String?) throws -> [Record] {
        try database.getRecords(start: start, end: end)
    }

    public func deleteRecord(_ id: Int) throws {
        try database.deleteRecord(id)
    }

    public func record(_ id: Int) throws -> Record? {
        try database.getRecord(id)
    }

    private func makeCard(
        exercise: String,
        plan: PlanItem?,
        today: [Record],
        profile: Database.ExerciseProfile?,
        date: String
    ) throws -> SessionCard {
        let merged = mergeSameDayExercise(
            existing: today.map { DayRecordSlice(id: $0.id, note: $0.note, sets: $0.sets) },
            incoming: []
        )
        let last = try database.lastRecord(exercise, before: date)
        let increment = profile?.incrementKg ?? defaultIncrementKg
        let advice = last.flatMap { sessionAdvice(sets: $0.sets, plan: plan, incrementKg: increment) }
        let lastWorking = last?.workingSets.last
        return SessionCard(
            exercise: exercise,
            category: profile?.category ?? plan?.category ?? today.first?.category ?? "",
            bwRatio: profile?.bwRatio ?? plan?.bwRatio ?? today.first?.bwRatio ?? 0,
            incrementKg: increment,
            plan: plan,
            sets: merged.sets,
            lastDate: last?.trainDate,
            lastSummary: last?.summary(),
            advice: advice,
            lastWeight: lastWorking?.weight,
            lastReps: lastWorking?.reps
        )
    }
}

public struct PlanBoard {
    public let database: Database
    public init(database: Database) { self.database = database }

    public func list() throws -> [(Int, String)] { try database.listPlans() }
    public func activeID() throws -> Int? { try database.activePlanId() }
    public func week(_ id: Int) throws -> [Int: [PlanItem]] { try database.getPlanWeek(id) }
    public func activeWeek() throws -> (String, [Int: [PlanItem]])? { try database.activePlanWeek() }
    public func create(_ name: String, copyFrom: Int? = nil) throws -> Int {
        try database.createPlan(name, copyFrom: copyFrom)
    }
    public func rename(_ id: Int, name: String) throws { try database.renamePlan(id, name: name) }
    public func delete(_ id: Int) throws { try database.deletePlan(id) }
    public func setActive(_ id: Int?) throws { try database.setActivePlan(id) }
    public func setDay(_ id: Int, weekday: Int, items: [PlanItem]) throws {
        try database.setPlanDay(id, weekday: weekday, items: items)
    }
    public func adherence(today: Date = Date(), since: Date? = nil) throws -> (String, [WeekAdherence])? {
        let planned = try database.activePlanWeek()
        let first = try database.firstTrainDate()
        let todayDay = Calendar.current.startOfDay(for: today)
        let trained = try database.exercisesByDate(
            start: first ?? DateISO.string(todayDay),
            end: DateISO.string(todayDay)
        )
        return activePlanAdherence(
            planName: planned?.0,
            weekPlan: planned?.1,
            firstTrainDate: first,
            trained: trained,
            today: today,
            since: since
        )
    }
}

public struct ExerciseLibrary {
    public let database: Database
    public init(database: Database) { self.database = database }

    public func profiles() throws -> [Database.ExerciseProfile] { try database.exerciseProfiles() }
    public func counts() throws -> [String: Int] { try database.exerciseRecordCounts() }
    public func add(
        _ name: String,
        category: String,
        bwRatio: Double,
        incrementKg: Double,
        primaryMuscle: String,
        secondaryMuscle: String?
    ) throws {
        try database.addExercise(
            name,
            category: category,
            bwRatio: bwRatio,
            incrementKg: incrementKg,
            primaryMuscle: primaryMuscle,
            secondaryMuscle: secondaryMuscle
        )
    }
    public func update(
        _ name: String,
        newName: String,
        category: String,
        bwRatio: Double,
        merge: Bool,
        incrementKg: Double,
        primaryMuscle: String,
        secondaryMuscle: String?
    ) throws {
        try database.updateExercise(
            name,
            newName: newName,
            category: category,
            bwRatio: bwRatio,
            merge: merge,
            incrementKg: incrementKg,
            primaryMuscle: primaryMuscle,
            secondaryMuscle: secondaryMuscle,
            updateSecondary: true
        )
    }
    public func delete(_ name: String) throws { try database.deleteExercise(name) }
}

public struct BodyLog {
    public let database: Database
    public init(database: Database) { self.database = database }

    public func weights() throws -> [(String, Double)] { try database.listBodyWeights() }
    public func height() throws -> Double? { try database.getHeight() }
    public func setWeight(_ day: String, _ weight: Double) throws { try database.setBodyWeight(day, weight: weight) }
    public func setHeight(_ cm: Double) throws { try database.setHeight(cm) }
    public func deleteWeight(_ day: String) throws { try database.deleteBodyWeight(day) }
}

public struct TrainingChartData: Sendable {
    public var records: [Record]
    public var exerciseNames: [String]
    public var muscles: [String: ExerciseMuscles]
    public var pinnedNames: [String]
    public var pinned: [PinnedLiftSnapshot]
    public var adherenceName: String?
    public var adherence: [WeekAdherence]

    public init(
        records: [Record],
        exerciseNames: [String],
        muscles: [String: ExerciseMuscles],
        pinnedNames: [String],
        pinned: [PinnedLiftSnapshot],
        adherenceName: String?,
        adherence: [WeekAdherence]
    ) {
        self.records = records
        self.exerciseNames = exerciseNames
        self.muscles = muscles
        self.pinnedNames = pinnedNames
        self.pinned = pinned
        self.adherenceName = adherenceName
        self.adherence = adherence
    }
}

public struct BodyChartData: Sendable {
    public var weights: [(String, Double)]
    public var height: Double?

    public init(weights: [(String, Double)], height: Double?) {
        self.weights = weights
        self.height = height
    }
}

public struct ChartQueries {
    public let database: Database
    public init(database: Database) { self.database = database }

    public func loadTraining(today: Date = Date()) throws -> TrainingChartData {
        let records = try database.getRecords()
        let profiles = try database.exerciseProfiles()
        let known = Set(profiles.map(\.name))
        let pinnedNames = try database.pinnedLifts().filter { known.contains($0) }
        let muscles = Dictionary(uniqueKeysWithValues: profiles.map { ($0.name, $0.muscles) })
        let adherence = try PlanBoard(database: database).adherence(today: today)
        return TrainingChartData(
            records: records,
            exerciseNames: try database.exercisesWithRecords(),
            muscles: muscles,
            pinnedNames: pinnedNames,
            pinned: pinnedLiftSnapshots(records: records, names: pinnedNames),
            adherenceName: adherence?.0,
            adherence: adherence?.1 ?? []
        )
    }

    public func loadBody() throws -> BodyChartData {
        BodyChartData(weights: try database.listBodyWeights(), height: try database.getHeight())
    }

    public func loadAdherence(today: Date = Date()) throws -> (String, [WeekAdherence])? {
        try PlanBoard(database: database).adherence(today: today)
    }

    public func setPinned(_ names: [String]) throws {
        try database.setPinnedLifts(names)
    }
}
