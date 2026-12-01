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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    dateBar
                    planQuickFill
                    exerciseSection
                    tipSection
                    setsEditor
                    dayList
                }
                .padding()
            }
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
            Button {
                showCalendar = true
            } label: {
                Text(dateISO)
                    .font(.headline.monospacedDigit())
                    .frame(minWidth: 110)
            }
            Button {
                selectedDate = Calendar.current.date(byAdding: .day, value: 1, to: selectedDate)!
            } label: { Image(systemName: "chevron.right") }
            Spacer()
            Button("今天") { selectedDate = Date() }
                .buttonStyle(.bordered)
        }
    }

    @ViewBuilder
    private var planQuickFill: some View {
        if !planItems.isEmpty {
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
    }

    private var exerciseSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("动作", selection: $exerciseName) {
                    ForEach(exercises, id: \.0) { item in
                        Text(item.0).tag(item.0)
                    }
                }
                .onChange(of: exerciseName) { _, _ in onExerciseChanged() }

                Picker("部位", selection: $category) {
                    ForEach(categories, id: \.self) { Text($0).tag($0) }
                }
                .frame(maxWidth: 120)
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
            Text("每组数据").font(.headline)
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
                HStack(spacing: 8) {
                    Text("次数")
                    TextField("次", text: $repsText)
                        .keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 48)
                    Text("组数")
                    TextField("组", text: $countText)
                        .keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 40)
                    Spacer(minLength: 0)
                    Button("添加") { addSets() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .font(.subheadline)

            ForEach(Array(sets.enumerated()), id: \.offset) { index, set in
                HStack {
                    Text("第 \(index + 1) 组")
                    Spacer()
                    Text(describeWeight(set.weight, bodyweight: isBodyweight))
                    Text("× \(set.reps)")
                    let load = isBodyweight
                        ? max(0, (bodyWeightToday ?? 0) * bwRatio + set.weight)
                        : set.weight
                    Text("负荷 \(formatWeight((load * 10).rounded() / 10))")
                        .foregroundStyle(.secondary)
                    Button(role: .destructive) {
                        sets.remove(at: index)
                    } label: {
                        Image(systemName: "trash")
                    }
                }
                .font(.subheadline)
            }

            HStack {
                if editingID != nil {
                    Button("取消编辑") { resetForm() }
                }
                Spacer()
                if let editingID {
                    Button("删除", role: .destructive) { deleteCurrent(editingID) }
                }
                Button(editingID == nil ? "保存" : "更新") { save() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var dayList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("当日记录").font(.headline)
            if dayRecords.isEmpty {
                Text("当天还没有训练记录").foregroundStyle(.secondary)
            } else {
                let volume = dayRecords.reduce(0) { $0 + $1.volume }
                let setsCount = dayRecords.reduce(0) { $0 + $1.setCount }
                Text("共 \(dayRecords.count) 个动作 · \(setsCount) 组 · 容量 \(formatWeight((volume * 10).rounded() / 10)) kg")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(dayRecords) { record in
                    Button {
                        loadForEdit(record.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(record.exercise).font(.subheadline.weight(.semibold))
                                Text(record.category)
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(AppConstants.categoryColors[record.category]?.opacity(0.2) ?? .gray.opacity(0.15))
                                    .clipShape(Capsule())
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
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("编辑") { loadForEdit(record.id) }
                        Button("删除", role: .destructive) {
                            try? model.database.deleteRecord(record.id)
                            if editingID == record.id { resetForm() }
                            model.bumpRefresh("已删除记录")
                        }
                    }
                }
            }
        }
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
    }

    private func save() {
        do {
            let id = try model.database.saveRecord(
                dateISO,
                exercise: exerciseName,
                sets: sets,
                note: note,
                category: category,
                recordId: editingID
            )
            let saved = try model.database.getRecord(id)!
            let history = try model.database.getRecords(exercise: exerciseName)
            let hits = newRecords(record: saved, history: history)
            resetForm()
            model.bumpRefresh("已保存 \(saved.exercise)")
            if !hits.isEmpty {
                prHits = hits
                showPR = true
            }
        } catch {
            present("保存失败", error.localizedDescription)
        }
    }

    private func deleteCurrent(_ id: Int) {
        do {
            try model.database.deleteRecord(id)
            resetForm()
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
