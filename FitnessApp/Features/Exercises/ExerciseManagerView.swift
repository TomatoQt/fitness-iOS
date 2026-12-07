import GymBoyCore
import SwiftUI

struct ExerciseManagerView: View {
    @EnvironmentObject private var model: AppModel

    @State private var exercises: [Database.ExerciseProfile] = []
    @State private var counts: [String: Int] = [:]
    @State private var name = ""
    @State private var category = "其他"
    @State private var primaryMuscle = "其他"
    @State private var secondaryMuscle = ""
    @State private var incrementText = "2.5"
    @State private var bwRatioText = "0"
    @State private var editingName: String?
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false
    @State private var pendingMerge: PendingMerge?
    @State private var showMergeConfirm = false
    @State private var loadError: String?

    var body: some View {
        List {
            if let loadError {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("动作库没有加载出来")
                        Text(loadError).font(.caption).foregroundStyle(.secondary)
                        Button("重试", action: AppHaptics.action(refresh))
                    }
                }
            }
            Section(editingName == nil ? "新增动作" : "编辑动作") {
                TextField("名称", text: $name)
                Picker("部位", selection: $category) {
                    ForEach(categories, id: \.self) { Text($0).tag($0) }
                }
                .onChange(of: category) { _, newValue in
                    if editingName == nil {
                        primaryMuscle = defaultPrimaryMuscle(name: name, category: newValue)
                    }
                }
                Picker("主肌群", selection: $primaryMuscle) {
                    Text("不统计").tag("")
                    ForEach(muscleGroupNames, id: \.self) { Text($0).tag($0) }
                }
                Picker("副肌群", selection: $secondaryMuscle) {
                    Text("无").tag("")
                    ForEach(muscleGroupNames, id: \.self) { Text($0).tag($0) }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("加重量")
                        .font(.subheadline)
                    HStack {
                        ForEach(incrementChoices, id: \.self) { value in
                            Button(formatWeight(value)) { incrementText = formatWeight(value) }
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(incrementText == formatWeight(value) ? Color.accentColor.opacity(0.2) : Color(.tertiarySystemFill))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .buttonStyle(.appPlain)
                        }
                    }
                }
                LabeledContent("每次加重") {
                    TextField("kg", text: $incrementText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
                LabeledContent("体重系数") {
                    TextField("0 为非自重", text: $bwRatioText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
                HStack {
                    if editingName != nil {
                        Button("取消", action: AppHaptics.action(resetForm))
                    }
                    Spacer()
                    Button(editingName == nil ? "添加" : "保存", action: AppHaptics.action(save))
                        .buttonStyle(.borderedProminent)
                }
            }

            Section("动作列表") {
                ForEach(exercises, id: \.name) { item in
                    Button {
                        editingName = item.name
                        name = item.name
                        category = item.category
                        primaryMuscle = item.primaryMuscle
                        secondaryMuscle = item.secondaryMuscle ?? ""
                        incrementText = formatWeight(item.incrementKg)
                        bwRatioText = formatWeight(item.bwRatio)
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(item.name)
                                Text(subtitle(item))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let n = counts[item.name], n > 0 {
                                Text("\(n) 条").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.appPlain)
                    .swipeActions {
                        Button("删除", role: .destructive) {
                            AppHaptics.lightTap()
                            delete(item.name)
                        }
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("管理动作")
        .alert(alertTitle, isPresented: $showAlert) {
            Button("好", role: .cancel) {}
        } message: { Text(alertMessage) }
        .confirmationDialog(
            "已存在同名动作，是否合并？",
            isPresented: $showMergeConfirm,
            titleVisibility: .visible
        ) {
            Button("合并到已有动作", role: .destructive) {
                AppHaptics.lightTap()
                if let pending = pendingMerge {
                    performUpdate(pending, merge: true)
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("合并后，原动作的训练记录与计划项会归属到新名称。")
        }
        .onAppear(perform: refresh)
        .onChange(of: model.exerciseRevision) { _, _ in refresh() }
    }

    private func subtitle(_ item: Database.ExerciseProfile) -> String {
        var text = item.category
        text += " · \(muscleTitle(item.primaryMuscle))"
        if let secondary = item.secondaryMuscle {
            text += " / \(secondary)"
        }
        if item.bwRatio > 0 {
            text += " · 自重×\(formatWeight(item.bwRatio))"
        }
        text += " · +\(formatWeight(item.incrementKg))kg"
        return text
    }

    private func refresh() {
        do {
            exercises = try model.library.profiles()
            counts = try model.library.counts()
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func resetForm() {
        editingName = nil
        name = ""
        category = "其他"
        primaryMuscle = "其他"
        secondaryMuscle = ""
        incrementText = "2.5"
        bwRatioText = "0"
    }

    private func currentFields() -> (ratio: Double, increment: Double, secondary: String?)? {
        guard let ratio = Double(bwRatioText), let increment = Double(incrementText) else {
            present("失败", "请填写有效的加重量和体重系数")
            return nil
        }
        let secondary = secondaryMuscle.isEmpty ? nil : secondaryMuscle
        return (ratio, increment, secondary)
    }

    private func save() {
        guard let fields = currentFields() else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let old = editingName {
            if old != trimmed, exercises.contains(where: { $0.name == trimmed }) {
                pendingMerge = PendingMerge(
                    old: old, new: trimmed, category: category, ratio: fields.ratio,
                    increment: fields.increment, primary: primaryMuscle, secondary: fields.secondary
                )
                showMergeConfirm = true
                return
            }
            performUpdate(
                PendingMerge(
                    old: old, new: name, category: category, ratio: fields.ratio,
                    increment: fields.increment, primary: primaryMuscle, secondary: fields.secondary
                ),
                merge: false
            )
        } else {
            do {
                try model.library.add(
                    name,
                    category: category,
                    bwRatio: fields.ratio,
                    incrementKg: fields.increment,
                    primaryMuscle: primaryMuscle,
                    secondaryMuscle: fields.secondary
                )
                resetForm()
                model.didChange(.exercises, message: "已添加动作")
            } catch {
                present("失败", error.localizedDescription)
            }
        }
    }

    private func performUpdate(_ pending: PendingMerge, merge: Bool) {
        do {
            try model.library.update(
                pending.old,
                newName: pending.new,
                category: pending.category,
                bwRatio: pending.ratio,
                merge: merge,
                incrementKg: pending.increment,
                primaryMuscle: pending.primary,
                secondaryMuscle: pending.secondary
            )
            resetForm()
            model.didChange(.exercises, .training, .plans, message: merge ? "已合并动作" : "已更新动作")
        } catch let error as GymBoyError {
            if !merge, case .message(let msg) = error, msg.contains("已存在") {
                pendingMerge = pending
                showMergeConfirm = true
            } else {
                present("失败", error.localizedDescription)
            }
        } catch {
            present("失败", error.localizedDescription)
        }
    }

    private func delete(_ name: String) {
        do {
            try model.library.delete(name)
            if editingName == name { resetForm() }
            model.didChange(.exercises, .plans, message: "已删除动作")
        } catch {
            present("无法删除", error.localizedDescription)
        }
    }

    private func present(_ title: String, _ message: String) {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }
}

private struct PendingMerge {
    var old: String
    var new: String
    var category: String
    var ratio: Double
    var increment: Double
    var primary: String
    var secondary: String?
}
