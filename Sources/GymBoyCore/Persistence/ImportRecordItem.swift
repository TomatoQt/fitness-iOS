import Foundation

public struct ImportRecordItem: Sendable {
    public var trainDate: String
    public var exercise: String
    public var category: String?
    public var note: String
    public var sets: [SetEntry]

    public init(
        trainDate: String,
        exercise: String,
        category: String? = nil,
        note: String = "",
        sets: [SetEntry]
    ) {
        self.trainDate = trainDate
        self.exercise = exercise
        self.category = category
        self.note = note
        self.sets = sets
    }
}
