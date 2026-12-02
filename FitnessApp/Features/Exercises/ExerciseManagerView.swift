import GymBoyCore
import SwiftUI

struct ExerciseManagerView: View {
    @EnvironmentObject private var model: AppModel

    @State private var exercises: [(String, String, Double)] = []
    @State private var counts: [String: Int] = [:]
    @State private var name = ""
    @State private var category = "其他"
    @State private var bwRatioText = "0"
    @State private var editingName: String?
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false
    @State private var pendingMerge: (old: String, new: String, category: String, ratio: Double)?
    @State private var showMergeConfirm = false

    var body: some View {
        List {
            Section(editingName == nil ? "新增动作" : "编辑动作") {
                TextField("名称", text: $name)
                Picker("部位", selection: $category) {
                    ForEach(categories, id: \.self) { Text($0).tag($0) }
                }
                TextField("体重系数（0=非自重）", text: $bwRatioText)
                    .keyboardType(.decimalPad)
                HStack {
                    if editingName != nil {
                        Button("取消") { resetForm() }
                    }
                    Spacer()
                    Button(editingName == nil ? "添加" : "保存") { save() }
                        .buttonStyle(.borderedProminent)
                }
            }

            Section("动作列表") {
                ForEach(exercises, id: \.0) { item in
                    Button {
                        editingName = item.0
                        name = item.0
                        category = item.1
                        bwRatioText = formatWeight(item.2)
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(item.0)
                                Text(item.1 + (item.2 > 0 ? " · 自重×\(formatWeight(item.2))" : ""))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let n = counts[item.0], n > 0 {
                                Text("\(n) 条").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button("删除", role: .destructive) { delete(item.0) }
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
                if let pending = pendingMerge {
                    performUpdate(pending.old, newName: pending.new, category: pending.category, ratio: pending.ratio, merge: true)
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("合并后，原动作的训练记录与计划项会归属到新名称。")
        }
        .onAppear(perform: refresh)
        .onChange(of: model.refreshToken) { _, _ in refresh() }
    }

    private func refresh() {
        exercises = (try? model.database.exerciseDetails()) ?? []
        counts = (try? model.database.exerciseRecordCounts()) ?? [:]
    }

    private func resetForm() {
        editingName = nil
        name = ""
        category = "其他"
        bwRatioText = "0"
    }

    private func save() {
        let ratio = Double(bwRatioText) ?? 0
        if let old = editingName {
            if old != name.trimmingCharacters(in: .whitespacesAndNewlines),
               exercises.contains(where: { $0.0 == name.trimmingCharacters(in: .whitespacesAndNewlines) }) {
                pendingMerge = (old, name, category, ratio)
                showMergeConfirm = true
                return
            }
            performUpdate(old, newName: name, category: category, ratio: ratio, merge: false)
        } else {
            do {
                try model.database.addExercise(name, category: category, bwRatio: ratio)
                resetForm()
                model.bumpRefresh("已添加动作")
            } catch {
                present("失败", error.localizedDescription)
            }
        }
    }

    private func performUpdate(_ old: String, newName: String, category: String, ratio: Double, merge: Bool) {
        do {
            try model.database.updateExercise(old, newName: newName, category: category, bwRatio: ratio, merge: merge)
            resetForm()
            model.bumpRefresh(merge ? "已合并动作" : "已更新动作")
        } catch let error as GymBoyError {
            if !merge, case .message(let msg) = error, msg.contains("已存在") {
                pendingMerge = (old, newName, category, ratio)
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
            try model.database.deleteExercise(name)
            if editingName == name { resetForm() }
            model.bumpRefresh("已删除动作")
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
