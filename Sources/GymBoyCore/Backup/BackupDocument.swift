import Foundation

public struct BackupDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var profile: Profile
    public var exercises: [Exercise]
    public var bodyWeights: [BodyWeight]
    public var records: [BackupRecord]
    public var plans: [Plan]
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
        enum CodingKeys: String, CodingKey {
            case name, category
            case bwRatio = "bw_ratio"
        }
    }

    public struct BodyWeight: Codable, Equatable, Sendable {
        public var date: String
        public var weight: Double
    }

    public struct BackupSet: Codable, Equatable, Sendable {
        public var reps: Int
        public var weight: Double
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
    }

    public struct Plan: Codable, Equatable, Sendable {
        public var name: String
        public var active: Bool
        public var week: [[PlanItemBackup]]
    }

    enum CodingKeys: String, CodingKey {
        case format, version, profile, exercises, records, plans
        case bodyWeights = "body_weights"
        case appVersion = "app_version"
        case exportedAt = "exported_at"
    }
}
