import Foundation

extension Database {
    // MARK: - Body

    public func setBodyWeight(_ measureDate: String, weight: Double) throws {
        _ = try db.transaction {
            try putBodyWeight(measureDate, weight: weight)
        }
    }

    func putBodyWeight(_ measureDate: String, weight: Double) throws {
        let measureDate = try DateISO.validate(measureDate)
        if !(20...400).contains(weight) {
            throw GymBoyError.message("体重应在 20 ~ 400 kg 之间")
        }
        try db.run(
            """
            INSERT INTO body_weights(measure_date, weight) VALUES (?, ?)
            ON CONFLICT(measure_date) DO UPDATE SET weight = excluded.weight
            """,
            params: [measureDate, weight]
        )
    }

    public func deleteBodyWeight(_ measureDate: String) throws {
        _ = try db.transaction {
            try db.run("DELETE FROM body_weights WHERE measure_date = ?", params: [measureDate])
        }
    }

    public func listBodyWeights() throws -> [(String, Double)] {
        try db.query(
            "SELECT measure_date, weight FROM body_weights ORDER BY measure_date"
        ).compactMap { row in
            guard let d = row["measure_date"]?.textValue,
                  let w = row["weight"]?.doubleValue else { return nil }
            return (d, w)
        }
    }

    public func bodyWeightOn(_ day: String) throws -> Double? {
        weightOn(history: try listBodyWeights(), day: day)
    }

    public func getHeight() throws -> Double? {
        let rows = try db.query("SELECT value FROM settings WHERE key = 'height_cm'")
        return rows.first?["value"]?.textValue.flatMap(Double.init)
    }

    public func setHeight(_ heightCm: Double) throws {
        _ = try db.transaction {
            try putHeight(heightCm)
        }
    }

    func putHeight(_ heightCm: Double) throws {
        if !(100...250).contains(heightCm) {
            throw GymBoyError.message("身高应在 100 ~ 250 cm 之间")
        }
        try putSetting("height_cm", String(heightCm))
    }

    func setting(_ key: String) throws -> String? {
        try db.query("SELECT value FROM settings WHERE key = ?", params: [key]).first?["value"]?.textValue
    }

    public func pinnedLifts() throws -> [String] {
        guard let text = try setting("pinned_lifts"),
              let data = text.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }

    public func setPinnedLifts(_ names: [String]) throws {
        if names.count > 4 {
            throw GymBoyError.message("主项最多 4 个")
        }
        try db.transaction {
            try writePinnedLifts(names)
        }
    }

    func writePinnedLifts(_ names: [String]) throws {
        let data = try JSONEncoder().encode(names)
        let text = String(data: data, encoding: .utf8) ?? "[]"
        try putSetting("pinned_lifts", text)
    }

    func ensureDefaultPinnedLifts() throws {
        if try setting("pinned_lifts") != nil { return }
        let rows = try db.query("SELECT name FROM exercises")
        let names = Set(rows.compactMap { $0["name"]?.textValue })
        if names.isEmpty { return }
        let picks = defaultPinnedLiftNames.filter { names.contains($0) }
        try writePinnedLifts(picks)
    }

    func renamePinnedLift(from old: String, to new: String) throws {
        var names = try pinnedLifts()
        guard names.contains(old) else { return }
        names = names.map { $0 == old ? new : $0 }
        var seen = Set<String>()
        names = names.filter { seen.insert($0).inserted }
        try writePinnedLifts(names)
    }

    func removePinnedLift(_ name: String) throws {
        var names = try pinnedLifts()
        let filtered = names.filter { $0 != name }
        guard filtered.count != names.count else { return }
        names = filtered
        try writePinnedLifts(names)
    }

    func putSetting(_ key: String, _ value: String?) throws {
        if let value {
            try db.run(
                """
                INSERT INTO settings(key, value) VALUES (?, ?)
                ON CONFLICT(key) DO UPDATE SET value = excluded.value
                """,
                params: [key, value]
            )
        } else {
            try db.run("DELETE FROM settings WHERE key = ?", params: [key])
        }
    }
}
