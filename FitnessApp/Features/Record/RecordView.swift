import GymBoyCore
import SwiftUI

struct RecordView: View {
    @EnvironmentObject private var model: AppModel

    @State private var selectedDate = Date()
    @State private var showCalendar = false
    @State private var exercises: [(String, String, Double)] = []
    @State private var exerciseName = ""
    @State private var category = "其他"
    @State private var note = ""
    @State private var sets: [SetEntry] = []
    @State private var weightText = ""
    @State private var repsText = "8"
    @State private var countText = "1"
    @State private var editingID: Int?
    @State private var dayRecords: [Record] = []
    @State private var lastTip = ""
    @State private var overloadTip = ""
    @State private var planItems: [PlanItem] = []
    @State private var planName = ""
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false
    @State private var prHits: [PRHit] = []
    @State private var showPR = false
    @State private var bwRatio: Double = 0
    @State private var bodyWeightToday: Double?

    private var dateISO: String { DateISO.string(selectedDate) }
    private var isBodyweight: Bool { bwRatio > 0 }
    private let repPresets = [5, 8, 10, 12]
    private let setPresets = [4, 5]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    dateBar
                        .recordFormRow()
                }
                if !planItems.isEmpty {
                    Section {
                        planQuickFill
                            .recordFormRow()
                    }
                }
                Section {
                    exerciseSection
                        .recordFormRow()
                }
                if !lastTip.isEmpty || !overloadTip.isEmpty {
                    Section {
                        tipSection
                            .recordFormRow()
                    }
                }
                Section {
                    setsEditor
                        .recordFormRow()
                }
                Section {
                    dayHeader
                        .recordFormRow()
                    ForEach(dayRecords) { record in
                        dayRecordRow(record)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button("删除", role: .destructive) {
                                    deleteSaved(record.id)
                                }
                            }
                    }
                }
            }
            .listStyle(.plain)
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("记录训练")
            .sheet(isPresented: $showCalendar) {
                CalendarSheet(
                    selectedDate: $selectedDate,
                    marks: model.calendarMarks(
                        from: Calendar.current.date(byAdding: .month, value: -2, to: selectedDate)!,
                        to: Calendar.current.date(byAdding: .month, value: 2, to: selectedDate)!
                    )
                )
                .presentationDetents([.medium, .large])
            }
            .alert(alertTitle, isPresented: $showAlert) {
                Button("好", role: .cancel) {}
            } message: {
                Text(alertMessage)
            }
            .alert("破纪录！", isPresented: $showPR) {
                Button("太棒了", role: .cancel) {}
            } message: {
                Text(prHits.map {
                    "\($0.label)：\(formatWeight($0.value))\($0.unit)（此前 \(formatWeight($0.previous))\($0.unit)）"
                }.joined(separator: "\n"))
            }
            .onAppear(perform: reloadAll)
            .onChange(of: model.refreshToken) { _, _ in reloadAll() }
            .onChange(of: selectedDate) { _, _ in
                refreshDay()
                updateLastRecord()
            }
            .onChange(of: model.pendingEditRecordID) { _, id in
                guard let id else { return }
                loadForEdit(id)
                model.pendingEditRecordID = nil
            }
        }
    }

    private var dateBar: some View {
        HStack {
            Button {
                selectedDate = Calendar.current.date(byAdding: .day, value: -1, to: selectedDate)!
            } label: { Image(systemName: "chevron.left") }
                .buttonStyle(.plain)
            Button {
                showCalendar = true
            } label: {
                Text(dateISO)
                    .font(.headline.monospacedDigit())
                    .frame(minWidth: 110)
            }
            .buttonStyle(.plain)
            Button {
                selectedDate = Calendar.current.date(byAdding: .day, value: 1, to: selectedDate)!
            } label: { Image(systemName: "chevron.right") }
                .buttonStyle(.plain)
            Spacer()
            Button("今天") { selectedDate = Date() }
                .buttonStyle(.bordered)
        }
    }

    private var planQuickFill: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(planName.isEmpty ? "今日计划" : "今日计划 · \(planName)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(Array(planItems.enumerated()), id: \.offset) { _, item in
                        Button {
                            fillFromPlan(item)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.exercise).font(.caption.weight(.semibold))
                                Text(item.describe()).font(.caption2).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(AppConstants.categoryColors[item.category]?.opacity(0.15) ?? Color.gray.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var exerciseSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Picker("动作", selection: $exerciseName) {
                    ForEach(exercises, id: \.0) { item in
                        Text(item.0).tag(item.0)
                    }
                }
                .layoutPriority(1)
                .onChange(of: exerciseName) { _, _ in onExerciseChanged() }
                categoryBadge(category)
                    .fixedSize()
            }
            TextField("备注", text: $note)
                .textFieldStyle(.roundedBorder)
        }
    }

    private var tipSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !lastTip.isEmpty {
                Text(lastTip)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !overloadTip.isEmpty {
                Text(overloadTip)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color(red: 0.70, green: 0.36, blue: 0))
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(red: 1, green: 0.96, blue: 0.86))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private var setsEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("每组数据").font(.headline)
                Spacer(minLength: 8)
                if editingID != nil {
                    Button("删除", role: .destructive) {
                        if let editingID { deleteSaved(editingID) }
                    }
                    .font(.subheadline)
                    .buttonStyle(.borderless)
                    Button("取消编辑") { resetForm() }
                        .font(.subheadline)
                        .buttonStyle(.borderless)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(isBodyweight ? "附加重量" : "重量")
                    TextField("kg", text: $weightText)
                        .keyboardType(.decimalPad)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 72)
                    Button("+\(formatWeight(overloadStep))kg") {
                        let cur = Double(weightText) ?? 0
                        weightText = formatWeight(cur + overloadStep)
                    }
                    .buttonStyle(.bordered)
                    Spacer(minLength: 0)
                }
                quickCountRow(title: "次数", text: $repsText, presets: repPresets)
                quickCountRow(title: "组数", text: $countText, presets: setPresets)
            }
            .font(.subheadline)

            ForEach(groupSets(sets), id: \.entry) { group in
                HStack {
                    Text("\(describeWeight(group.weight, bodyweight: isBodyweight)) × \(group.reps) × \(group.count)组")
                    Spacer()
                    Text("负荷 \(formatWeight(setLoad(group.weight)))")
                        .foregroundStyle(.secondary)
                    Button(role: .destructive) {
                        removeOneSet(group.entry)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                }
                .font(.subheadline)
            }

            HStack(spacing: 8) {
                Button("添加") { addSets() }
                    .buttonStyle(EqualActionButtonStyle(prominent: false))
                Button(editingID == nil ? "保存" : "更新") { save() }
                    .buttonStyle(EqualActionButtonStyle(prominent: true))
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var dayHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("当日记录").font(.headline)
            if dayRecords.isEmpty {
                Text("当天还没有训练记录").foregroundStyle(.secondary)
            } else {
                let volume = dayRecords.reduce(0.0) { $0 + $1.volume }
                let setsCount = dayRecords.reduce(0) { $0 + $1.setCount }
                Text("共 \(dayRecords.count) 个动作 · \(setsCount) 组 · 容量 \(formatWeight((volume * 10).rounded() / 10)) kg")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func dayRecordRow(_ record: Record) -> some View {
        Button {
            loadForEdit(record.id)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(record.exercise).font(.subheadline.weight(.semibold))
                    categoryBadge(record.category)
                    Spacer()
                    Text("\(record.setCount)组 · 最大\(formatWeight(record.maxWeight))kg")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(record.summary())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("编辑") { loadForEdit(record.id) }
            Button("删除", role: .destructive) { deleteSaved(record.id) }
        }
    }

    private func categoryBadge(_ name: String) -> some View {
        Text(name)
            .font(.caption2)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(AppConstants.categoryColors[name]?.opacity(0.2) ?? Color.gray.opacity(0.15))
            .clipShape(Capsule())
    }

    private func quickCountRow(title: String, text: Binding<String>, presets: [Int]) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .frame(width: 32, alignment: .leading)
            TextField(title == "次数" ? "次" : "组", text: text)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)
                .frame(width: 48)
            stepButton(systemName: "minus") { adjust(text, by: -1) }
            ForEach(presets, id: \.self) { value in
                let selected = Int(text.wrappedValue) == value
                Button("\(value)") { text.wrappedValue = String(value) }
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 32)
                    .background(selected ? Color.accentColor.opacity(0.2) : Color(.tertiarySystemFill))
                    .foregroundStyle(selected ? Color.accentColor : Color.primary)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .buttonStyle(.plain)
            }
            stepButton(systemName: "plus") { adjust(text, by: 1) }
        }
    }

    private func stepButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .frame(width: 28, height: 32)
                .background(Color(.tertiarySystemFill))
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }

    private func adjust(_ text: Binding<String>, by delta: Int) {
        let current = Int(text.wrappedValue) ?? 1
        text.wrappedValue = String(max(1, current + delta))
    }

    private func setLoad(_ weight: Double) -> Double {
        let load = isBodyweight
            ? max(0, (bodyWeightToday ?? 0) * bwRatio + weight)
            : weight
        return (load * 10).rounded() / 10
    }

    // MARK: - Logic

    private func reloadAll() {
        refreshExercises()
        refreshPlan()
        refreshDay()
        updateLastRecord()
        bodyWeightToday = try? model.database.bodyWeightOn(dateISO)
    }

    private func refreshExercises() {
        exercises = (try? model.database.exerciseDetails()) ?? []
        if exerciseName.isEmpty, let first = exercises.first {
            exerciseName = first.0
            category = first.1
            bwRatio = first.2
        } else if let match = exercises.first(where: { $0.0 == exerciseName }) {
            category = match.1
            bwRatio = match.2
        }
    }

    private func refreshPlan() {
        guard let active = try? model.database.activePlanWeek() else {
            planItems = []
            planName = ""
            return
        }
        planName = active.0
        planItems = active.1[pythonWeekday(selectedDate)] ?? []
    }

    private func refreshDay() {
        dayRecords = (try? model.database.getRecords(start: dateISO, end: dateISO)) ?? []
        refreshPlan()
        bodyWeightToday = try? model.database.bodyWeightOn(dateISO)
    }

    private func onExerciseChanged() {
        if let match = exercises.first(where: { $0.0 == exerciseName }) {
            category = match.1
            bwRatio = match.2
        }
        updateLastRecord()
    }

    private func updateLastRecord() {
        lastTip = ""
        overloadTip = ""
        guard !exerciseName.isEmpty else { return }
        let last = try? model.database.lastRecord(
            exerciseName,
            before: dateISO,
            excludeId: editingID
        )
        if let last {
            lastTip = "上次 \(last.trainDate)：\(last.summary())"
            let plan = planItems.first { $0.exercise == exerciseName }
            if let suggested = suggestOverload(
                record: last,
                targetReps: plan?.reps,
                targetSets: plan?.sets,
                targetWeight: plan?.weight
            ) {
                overloadTip = overloadMessage(record: last, suggested: suggested)
            }
        } else {
            lastTip = "尚无该动作的历史记录"
        }
    }

    private func fillFromPlan(_ item: PlanItem) {
        editingID = nil
        exerciseName = item.exercise
        category = item.category.isEmpty
            ? ((try? model.database.exerciseCategory(item.exercise)) ?? "其他")
            : item.category
        bwRatio = (try? model.database.exerciseRatio(item.exercise)) ?? item.bwRatio
        sets = []
        weightText = item.weight.map(formatWeight) ?? ""
        repsText = String(item.reps)
        countText = String(item.sets)
        updateLastRecord()
    }

    private func addSets() {
        guard let reps = Int(repsText), reps > 0 else {
            present("提示", "请输入有效次数")
            return
        }
        let weight = Double(weightText) ?? 0
        let count = max(1, Int(countText) ?? 1)
        for _ in 0..<count {
            sets.append(SetEntry(reps: reps, weight: weight))
        }
        sets = expandSetGroups(groupSets(sets))
        persist(resetAfter: false)
    }

    private func save() {
        persist(resetAfter: true)
    }

    private func removeOneSet(_ entry: SetEntry) {
        guard let index = sets.lastIndex(of: entry) else { return }
        sets.remove(at: index)
    }

    private func persist(resetAfter: Bool) {
        do {
            let today = (try? model.database.getRecords(start: dateISO, end: dateISO)) ?? dayRecords
            let sameDay = today
                .filter { $0.exercise == exerciseName && $0.id != editingID }
                .sorted { $0.id < $1.id }
            let combined: [SetEntry]
            let survivor: Int?
            if editingID == nil {
                combined = expandSetGroups(groupSets(sameDay.flatMap(\.sets) + sets))
                survivor = sameDay.first?.id
            } else {
                combined = expandSetGroups(groupSets(sets + sameDay.flatMap(\.sets)))
                survivor = editingID
            }
            let preserved = today.first { $0.id == survivor }?.note
                ?? sameDay.first { !$0.note.isEmpty }?.note
                ?? ""
            let noteToSave = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? preserved : note
            let id = try model.database.saveRecord(
                dateISO,
                exercise: exerciseName,
                sets: combined,
                note: noteToSave,
                category: nil,
                recordId: survivor
            )
            for extra in sameDay where extra.id != id {
                try model.database.deleteRecord(extra.id)
            }
            guard let saved = try model.database.getRecord(id) else {
                throw GymBoyError.message("保存后未能读回记录")
            }
            let history = try model.database.getRecords(exercise: exerciseName)
            let hits = newRecords(record: saved, history: history)
            if resetAfter {
                resetForm()
            } else {
                editingID = id
                sets = saved.sets
                note = saved.note
                if let match = exercises.first(where: { $0.0 == exerciseName }) {
                    category = match.1
                    bwRatio = match.2
                }
                updateLastRecord()
            }
            model.bumpRefresh("已保存 \(saved.exercise)")
            if !hits.isEmpty {
                prHits = hits
                showPR = true
            }
        } catch {
            present("保存失败", error.localizedDescription)
        }
    }

    private func deleteSaved(_ id: Int) {
        do {
            try model.database.deleteRecord(id)
            if editingID == id { resetForm() }
            model.bumpRefresh("已删除记录")
        } catch {
            present("删除失败", error.localizedDescription)
        }
    }

    private func loadForEdit(_ id: Int) {
        guard let record = try? model.database.getRecord(id) else { return }
        editingID = id
        if let d = DateISO.parse(record.trainDate) {
            selectedDate = d
        }
        exerciseName = record.exercise
        category = record.category
        note = record.note
        sets = record.sets
        bwRatio = record.bwRatio
        weightText = record.sets.last.map { formatWeight($0.weight) } ?? ""
        repsText = record.sets.last.map { String($0.reps) } ?? "8"
        countText = "1"
        updateLastRecord()
    }

    private func resetForm() {
        editingID = nil
        note = ""
        sets = []
        weightText = ""
        repsText = "8"
        countText = "1"
        updateLastRecord()
    }

    private func present(_ title: String, _ message: String) {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }
}

private struct EqualActionButtonStyle: ButtonStyle {
    var prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(prominent ? Color.accentColor : Color(.tertiarySystemFill))
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

private extension View {
    func recordFormRow() -> some View {
        listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
    }
}

struct CalendarSheet: View {
    @Binding var selectedDate: Date
    let marks: [String: (kind: String, tip: String)]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            DatePicker(
                "选择日期",
                selection: $selectedDate,
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .padding()

            List {
                ForEach(marks.keys.sorted().suffix(14), id: \.self) { key in
                    if let mark = marks[key] {
                        HStack {
                            Circle()
                                .fill(color(for: mark.kind))
                                .frame(width: 10, height: 10)
                            VStack(alignment: .leading) {
                                Text(key).font(.subheadline.monospacedDigit())
                                Text(mark.tip).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("日历标记")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func color(for kind: String) -> Color {
        switch kind {
        case "trained": return .green
        case "planned": return .orange
        case "rest": return .gray.opacity(0.5)
        default: return .blue
        }
    }
}
