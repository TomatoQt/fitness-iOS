import GymBoyCore
import SwiftUI

struct PlanView: View {
    @EnvironmentObject private var model: AppModel

    @State private var plans: [(Int, String)] = []
    @State private var selectedPlanID: Int?
    @State private var activePlanID: Int?
    @State private var week: [Int: [PlanItem]] = Dictionary(uniqueKeysWithValues: (0..<7).map { ($0, []) })
    @State private var weekday = pythonWeekday(Date())
    @State private var namePrompt = ""
    @State private var showCreate = false
    @State private var showRename = false
    @State private var showCopy = false
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false
    @State private var adherenceText = ""
    @State private var showDayEditor = false
    @State private var showCopyWeekdays = false
    @State private var copyTargets: Set<Int> = []
    @State private var activePlanFeedback = 0
    @State private var profiles: [Database.ExerciseProfile] = []
    @State private var loadError: String?

    private var dayItems: [PlanItem] {
        week[weekday] ?? []
    }

    private var planChoices: [FilterChoice<Int>] {
        if plans.isEmpty {
            return [FilterChoice(value: -1, title: "暂无计划")]
        }
        return plans.map { id, name in
            FilterChoice(value: id, title: name + (id == activePlanID ? "（当前）" : ""))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        FilterMenuChip(
                            caption: "计划",
                            choices: planChoices,
                            selection: Binding(
                                get: { selectedPlanID ?? -1 },
                                set: { selectedPlanID = $0 < 0 ? nil : $0; loadPlan() }
                            ),
                            emptyTitle: "暂无计划"
                        )
                        HStack(spacing: 8) {
                            Button("新建") { namePrompt = ""; showCreate = true }
                                .buttonStyle(AppTextButtonStyle())
                            Button("复制") { namePrompt = ""; showCopy = true }
                                .buttonStyle(AppTextButtonStyle())
                                .disabled(selectedPlanID == nil)
                            Button("重命名") {
                                namePrompt = plans.first { $0.0 == selectedPlanID }?.1 ?? ""
                                showRename = true
                            }
                            .buttonStyle(AppTextButtonStyle())
                            .disabled(selectedPlanID == nil)
                            Button("删除", role: .destructive) { deletePlan() }
                                .buttonStyle(AppTextButtonStyle(destructive: true))
                                .disabled(selectedPlanID == nil)
                        }
                        Button(selectedPlanID == activePlanID ? "已是当前计划" : "设为当前计划") {
                            setActive()
                        }
                        .buttonStyle(AppFilledButtonStyle(prominent: true))
                        .disabled(selectedPlanID == nil || selectedPlanID == activePlanID)
                    }
                    .surfaceCard()
                    .plainListCard()
                }

                if !adherenceText.isEmpty {
                    Section("近四周执行") {
                        Text(adherenceText)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                if let loadError {
                    Section {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("计划没有加载出来")
                            Text(loadError)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button("重试", action: AppHaptics.action(refresh))
                        }
                    }
                }

                Section("一周安排") {
                    ForEach(0..<7, id: \.self) { day in
                        let items = week[day] ?? []
                        Button {
                            weekday = day
                            showDayEditor = true
                        } label: {
                            HStack {
                                Text(weekdays[day])
                                    .fontWeight(day == pythonWeekday(Date()) ? .bold : .regular)
                                    .frame(width: 44, alignment: .leading)
                                if items.isEmpty {
                                    Text("休息日").foregroundStyle(.secondary)
                                } else {
                                    // 按动作出现顺序去重部位，避免 Set 无序导致每次点击后展示顺序跳动
                                    var seen = Set<String>()
                                    let parts = items.map(\.category)
                                        .filter { seen.insert($0).inserted }
                                        .joined(separator: "、")
                                    Text("\(parts) · \(items.count) 动作 / \(items.reduce(0) { $0 + $1.sets }) 组")
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.appPlain)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color(.systemGroupedBackground))
            .scrollDismissesKeyboard(.immediately)
            .sensoryFeedback(.success, trigger: activePlanFeedback)
            .navigationTitle("训练计划")
            .sheet(isPresented: $showDayEditor) {
                PlanDayEditor(
                    weekday: weekday,
                    items: Binding(
                        get: { week[weekday] ?? [] },
                        set: { week[weekday] = $0 }
                    ),
                    exercises: profiles,
                    onSave: saveDay,
                    onRest: markRest,
                    onCopyToWeekdays: {
                        copyTargets = []
                        showCopyWeekdays = true
                    }
                )
            }
            .alert("新建计划", isPresented: $showCreate) {
                TextField("名称", text: $namePrompt)
                Button("取消", role: .cancel) {}
                Button("创建", action: AppHaptics.action { createPlan(copyFrom: nil) })
            }
            .alert("复制计划", isPresented: $showCopy) {
                TextField("新名称", text: $namePrompt)
                Button("取消", role: .cancel) {}
                Button("复制", action: AppHaptics.action { createPlan(copyFrom: selectedPlanID) })
            }
            .alert("重命名", isPresented: $showRename) {
                TextField("名称", text: $namePrompt)
                Button("取消", role: .cancel) {}
                Button("保存", action: AppHaptics.action(renamePlan))
            }
            .sheet(isPresented: $showCopyWeekdays) {
                NavigationStack {
                    List {
                        ForEach(0..<7, id: \.self) { day in
                            if day != weekday {
                                Toggle(weekdays[day], isOn: Binding(
                                    get: { copyTargets.contains(day) },
                                    set: { on in
                                        if on { copyTargets.insert(day) } else { copyTargets.remove(day) }
                                    }
                                ))
                            }
                        }
                    }
                    .navigationTitle("复制到其他日")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消", action: AppHaptics.action { showCopyWeekdays = false })
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("复制", action: AppHaptics.action {
                                do {
                                    for day in copyTargets {
                                        week[day] = dayItems
                                        if let id = selectedPlanID {
                                            try model.plans.setDay(id, weekday: day, items: dayItems)
                                        }
                                    }
                                    showCopyWeekdays = false
                                    model.didChange(.plans, message: "已复制到其他工作日")
                                } catch {
                                    present("复制失败", error.localizedDescription)
                                }
                            })
                        }
                    }
                }
            }
            .alert(alertTitle, isPresented: $showAlert) {
                Button("好", role: .cancel) {}
            } message: { Text(alertMessage) }
            .onAppear(perform: refresh)
            .onChange(of: model.planRevision) { _, _ in refresh() }
            .onChange(of: model.exerciseRevision) { _, _ in refresh() }
            .onChange(of: model.trainingRevision) { _, _ in refreshAdherence() }
        }
    }

    private func refresh() {
        do {
            plans = try model.plans.list()
            activePlanID = try model.plans.activeID()
            profiles = try model.library.profiles()
            loadError = nil
            if selectedPlanID == nil {
                selectedPlanID = activePlanID ?? plans.first?.0
            } else if !plans.contains(where: { $0.0 == selectedPlanID }) {
                selectedPlanID = activePlanID ?? plans.first?.0
            }
            loadPlan()
            refreshAdherence()
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func loadPlan() {
        guard let id = selectedPlanID else {
            week = Dictionary(uniqueKeysWithValues: (0..<7).map { ($0, []) })
            return
        }
        do {
            week = try model.plans.week(id)
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func refreshAdherence() {
        adherenceText = ""
        guard selectedPlanID == activePlanID,
              let result = try? model.plans.adherence() else { return }
        let recent = Array(result.1.suffix(4))
        guard !recent.isEmpty else { return }
        let totals = adherenceTotals(recent)
        let dayRate = totals["planned_days", default: 0] == 0
            ? "—"
            : String(format: "%.0f%%", Double(totals["done_days", default: 0]) / Double(totals["planned_days", default: 1]) * 100)
        let itemRate = totals["planned_items", default: 0] == 0
            ? "—"
            : String(format: "%.0f%%", Double(totals["done_items", default: 0]) / Double(totals["planned_items", default: 1]) * 100)
        adherenceText = "「\(result.0)」近 \(recent.count) 周：训练日完成 \(dayRate)，动作完成 \(itemRate)，额外训练日 \(totals["extra_days", default: 0]) 天。"
    }

    private func createPlan(copyFrom: Int?) {
        do {
            let id = try model.plans.create(namePrompt, copyFrom: copyFrom)
            selectedPlanID = id
            model.didChange(.plans, message: "已创建计划")
            refresh()
        } catch {
            present("失败", error.localizedDescription)
        }
    }

    private func renamePlan() {
        guard let id = selectedPlanID else { return }
        do {
            try model.plans.rename(id, name: namePrompt)
            model.didChange(.plans, message: "已重命名")
            refresh()
        } catch {
            present("失败", error.localizedDescription)
        }
    }

    private func deletePlan() {
        guard let id = selectedPlanID else { return }
        do {
            try model.plans.delete(id)
            selectedPlanID = nil
            model.didChange(.plans, message: "已删除计划")
            refresh()
        } catch {
            present("失败", error.localizedDescription)
        }
    }

    private func setActive() {
        guard let id = selectedPlanID else { return }
        do {
            try model.plans.setActive(id)
            activePlanFeedback += 1
            model.didChange(.plans, message: "已设为当前计划")
            refresh()
        } catch {
            present("失败", error.localizedDescription)
        }
    }

    private func saveDay() {
        guard let id = selectedPlanID else { return }
        do {
            try model.plans.setDay(id, weekday: weekday, items: dayItems)
            showDayEditor = false
            model.didChange(.plans, message: "已保存当日安排")
            refresh()
        } catch {
            present("保存失败", error.localizedDescription)
        }
    }

    private func markRest() {
        week[weekday] = []
        saveDay()
    }

    private func present(_ title: String, _ message: String) {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }
}

struct PlanDayEditor: View {
    let weekday: Int
    @Binding var items: [PlanItem]
    let exercises: [Database.ExerciseProfile]
    let onSave: () -> Void
    let onRest: () -> Void
    let onCopyToWeekdays: () -> Void

    @State private var exercise = ""
    @State private var setsText = "3"
    @State private var repsFromText = "8"
    @State private var repsToText = ""
    @State private var weightText = ""
    @State private var formError = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("\(weekdays[weekday]) 动作") {
                    ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(item.exercise)
                                    if !item.category.isEmpty {
                                        Text(item.category)
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(AppConstants.categoryColors[item.category]?.opacity(0.2) ?? Color.gray.opacity(0.15))
                                            .clipShape(Capsule())
                                    }
                                }
                                Text(item.describe()).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                AppHaptics.lightTap()
                                items.remove(at: index)
                            } label: { Text("删除") }
                        }
                    }
                    .onDelete { offsets in
                        AppHaptics.lightTap()
                        items.remove(atOffsets: offsets)
                    }
                    .onMove { source, dest in
                        items.move(fromOffsets: source, toOffset: dest)
                    }
                }

                Section("添加动作") {
                    FilterMenuChip(
                        caption: "动作",
                        choices: exercises.map { FilterChoice(value: $0.name, title: $0.name) },
                        selection: $exercise,
                        emptyTitle: "选择动作",
                        preferUpward: true
                    )
                }

                Section {
                    LabeledContent("组数") {
                        TextField("组", text: $setsText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("次数从") {
                        TextField("次", text: $repsFromText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("次数到") {
                        TextField("可空", text: $repsToText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("目标重量") {
                        HStack(spacing: 8) {
                            TextField("可选", text: $weightText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                            Text("kg")
                                .foregroundStyle(.secondary)
                        }
                    }
                    if !formError.isEmpty {
                        Text(formError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                    Button("添加", action: AppHaptics.action(addItem))
                }

                Section {
                    Button("设为休息日", role: .destructive, action: AppHaptics.action(onRest))
                    Button("复制到其他工作日…", action: AppHaptics.action(onCopyToWeekdays))
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .environment(\.editMode, .constant(.active))
            .navigationTitle("编辑日程")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", action: AppHaptics.action { dismiss() })
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: AppHaptics.action(commit))
                }
            }
            .onAppear {
                if exercise.isEmpty { exercise = exercises.first?.name ?? "" }
            }
        }
    }

    private func parsedRange() -> (Int, Int)? {
        guard let from = Int(repsFromText), from > 0 else { return nil }
        if repsToText.trimmingCharacters(in: .whitespaces).isEmpty {
            return (from, from)
        }
        guard let to = Int(repsToText), to > 0 else { return nil }
        return (from, to)
    }

    private func commit() {
        if let range = parsedRange(), range.1 < range.0 {
            formError = "次数范围不对"
            return
        }
        formError = ""
        onSave()
    }

    private func addItem() {
        guard !exercise.isEmpty, let sets = Int(setsText), sets > 0, let range = parsedRange() else {
            formError = "请填写组数和次数"
            return
        }
        if range.1 < range.0 {
            formError = "次数范围不对"
            return
        }
        formError = ""
        let weight = weightText.trimmingCharacters(in: .whitespaces).isEmpty ? nil : Double(weightText)
        let detail = exercises.first { $0.name == exercise }
        items.append(PlanItem(
            exercise: exercise,
            sets: sets,
            reps: range.1,
            weight: weight,
            category: detail?.category ?? "",
            bwRatio: detail?.bwRatio ?? 0,
            repsMin: range.0,
            repsMax: range.1
        ))
    }
}
