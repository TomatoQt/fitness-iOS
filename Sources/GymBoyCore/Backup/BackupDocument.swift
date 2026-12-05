import Foundation

public struct BackupDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var profile: Profile
    public var exercises: [Exercise]
    public var bodyWeights: [BodyWeight]
    public var records: [BackupRecord]
    public var plans: [Plan]
    public var pinnedLifts: [String]? = nil
    public var appVersion: String?
    public var exportedAt: String?

    public struct Profile: Codable, Equatable, Sendable {
        public var heightCm: Double?
        enum CodingKeys: String, CodingKey {
            case heightCm = "height_cm"
        }
    }

    public struct Exercise: Codable, Equatable, Sendable {
        public var name: String
        public var category: String
        public var bwRatio: Double
        public var incrementKg: Double
        public var primaryMuscle: String
        public var secondaryMuscle: String?

        public init(
            name: String,
            category: String,
            bwRatio: Double,
            incrementKg: Double = defaultIncrementKg,
            primaryMuscle: String? = nil,
            secondaryMuscle: String? = nil
        ) {
            self.name = name
            self.category = category
            self.bwRatio = bwRatio
            self.incrementKg = incrementKg
            self.primaryMuscle = primaryMuscle ?? defaultPrimaryMuscle(name: name, category: category)
            self.secondaryMuscle = secondaryMuscle ?? (primaryMuscle == nil ? builtinExerciseMuscles[name]?.secondary : nil)
        }

        enum CodingKeys: String, CodingKey {
            case name, category
            case bwRatio = "bw_ratio"
            case incrementKg = "increment_kg"
            case primaryMuscle = "primary_muscle"
            case secondaryMuscle = "secondary_muscle"
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            name = try container.decode(String.self, forKey: .name)
            category = try container.decode(String.self, forKey: .category)
            bwRatio = try container.decode(Double.self, forKey: .bwRatio)
            incrementKg = try container.decodeIfPresent(Double.self, forKey: .incrementKg) ?? defaultIncrementKg
            if container.contains(.primaryMuscle) {
                primaryMuscle = try container.decode(String.self, forKey: .primaryMuscle)
            } else {
                primaryMuscle = defaultPrimaryMuscle(name: name, category: category)
            }
            if container.contains(.secondaryMuscle) {
                secondaryMuscle = try container.decodeIfPresent(String.self, forKey: .secondaryMuscle)
            } else if !container.contains(.primaryMuscle) {
                secondaryMuscle = builtinExerciseMuscles[name]?.secondary
            } else {
                secondaryMuscle = nil
            }
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(name, forKey: .name)
            try container.encode(category, forKey: .category)
            try container.encode(bwRatio, forKey: .bwRatio)
            try container.encode(incrementKg, forKey: .incrementKg)
            try container.encode(primaryMuscle, forKey: .primaryMuscle)
            if let secondaryMuscle {
                try container.encode(secondaryMuscle, forKey: .secondaryMuscle)
            } else {
                try container.encodeNil(forKey: .secondaryMuscle)
            }
        }
    }

    public struct BodyWeight: Codable, Equatable, Sendable {
        public var date: String
        public var weight: Double
    }

    public struct BackupSet: Codable, Equatable, Sendable {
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

        enum CodingKeys: String, CodingKey {
            case reps, weight, rir
            case isWarmup = "is_warmup"
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            reps = try container.decode(Int.self, forKey: .reps)
            weight = try container.decode(Double.self, forKey: .weight)
            isWarmup = try container.decodeIfPresent(Bool.self, forKey: .isWarmup) ?? false
            rir = try container.decodeIfPresent(Int.self, forKey: .rir)
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(reps, forKey: .reps)
            try container.encode(weight, forKey: .weight)
            try container.encode(isWarmup, forKey: .isWarmup)
            if let rir {
                try container.encode(rir, forKey: .rir)
            } else {
                try container.encodeNil(forKey: .rir)
            }
        }
    }

    public struct BackupRecord: Codable, Equatable, Sendable {
        public var date: String
        public var exercise: String
        public var note: String
        public var sets: [BackupSet]
    }

    public struct PlanItemBackup: Codable, Equatable, Sendable {
        public var exercise: String
        public var sets: Int
        public var reps: Int
        public var weight: Double?
        public var repsMin: Int
        public var repsMax: Int

        public init(
            exercise: String,
            sets: Int,
            reps: Int,
            weight: Double? = nil,
            repsMin: Int? = nil,
            repsMax: Int? = nil
        ) {
            self.exercise = exercise
            self.sets = sets
            self.reps = repsMax ?? reps
            self.weight = weight
            self.repsMin = repsMin ?? reps
            self.repsMax = repsMax ?? reps
        }

        enum CodingKeys: String, CodingKey {
            case exercise, sets, reps, weight
            case repsMin = "reps_min"
            case repsMax = "reps_max"
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            exercise = try container.decode(String.self, forKey: .exercise)
            sets = try container.decode(Int.self, forKey: .sets)
            reps = try container.decode(Int.self, forKey: .reps)
            weight = try container.decodeIfPresent(Double.self, forKey: .weight)
            repsMin = try container.decodeIfPresent(Int.self, forKey: .repsMin) ?? reps
            repsMax = try container.decodeIfPresent(Int.self, forKey: .repsMax) ?? reps
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(exercise, forKey: .exercise)
            try container.encode(sets, forKey: .sets)
            try container.encode(repsMax, forKey: .reps)
            if let weight {
                try container.encode(weight, forKey: .weight)
            } else {
                try container.encodeNil(forKey: .weight)
            }
            try container.encode(repsMin, forKey: .repsMin)
            try container.encode(repsMax, forKey: .repsMax)
        }
    }

    public struct Plan: Codable, Equatable, Sendable {
        public var name: String
        public var active: Bool
        public var week: [[PlanItemBackup]]
    }

    enum CodingKeys: String, CodingKey {
        case format, version, profile, exercises, records, plans
        case bodyWeights = "body_weights"
        case pinnedLifts = "pinned_lifts"
        case appVersion = "app_version"
        case exportedAt = "exported_at"
    }
}
