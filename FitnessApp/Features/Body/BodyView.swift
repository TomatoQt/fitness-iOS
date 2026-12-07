import GymBoyCore
import SwiftUI

struct BodyView: View {
    @EnvironmentObject private var model: AppModel

    @State private var heightText = ""
    @State private var date = Date()
    @State private var weightText = ""
    @State private var rows: [(date: String, weight: Double, delta: Double?, bmi: Double?, category: String)] = []
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false
    @State private var heightSavedTick = 0
    @State private var weightSavedTick = 0
    @State private var saveFeedback = 0
    @State private var deleteFeedback = 0
    @State private var loadError: String?

    var body: some View {
        List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("身高")
                            .font(.subheadline.weight(.semibold))
                        HStack(spacing: 10) {
                            TextField("身高 (cm)", text: $heightText)
                                .keyboardType(.decimalPad)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            Button("保存") { saveHeight() }
                                .buttonStyle(AppFilledButtonStyle(prominent: true, expands: false))
                            if heightSavedTick > 0 {
                                Text("已保存")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .surfaceCard()
                    .plainListCard()
                }

                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("每日体重")
                            .font(.subheadline.weight(.semibold))
                        DatePicker("日期", selection: $date, displayedComponents: .date)
                        HStack(spacing: 10) {
                            TextField("体重 (kg)", text: $weightText)
                                .keyboardType(.decimalPad)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            Button("保存 / 更新") { saveWeight() }
                                .buttonStyle(AppFilledButtonStyle(prominent: true, expands: false))
                            if weightSavedTick > 0 {
                                Text("已保存")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .surfaceCard()
                    .plainListCard()
                }

                Section("体重记录") {
                    if loadError != nil {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("身体数据没有加载出来")
                            Button("重试", action: AppHaptics.action(refresh))
                        }
                    } else if rows.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "scalemass")
                                .foregroundStyle(.secondary)
                            Text("暂无体重数据")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(rows, id: \.date) { row in
                            HStack {
                                Text(row.date).font(.subheadline.monospacedDigit())
                                Spacer()
                                Text("\(formatWeight(row.weight)) kg")
                                if let delta = row.delta {
                                    Text(String(format: "%+.1f", delta))
                                        .font(.caption)
                                        .foregroundStyle(delta >= 0 ? .orange : .green)
                                }
                                if let bmi = row.bmi {
                                    Text(String(format: "%.1f", bmi))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(row.category)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .swipeActions {
                                Button("删除", role: .destructive) {
                                    AppHaptics.lightTap()
                                    delete(row.date)
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color(.systemGroupedBackground))
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("身体数据")
            .sensoryFeedback(.success, trigger: saveFeedback)
            .sensoryFeedback(.warning, trigger: deleteFeedback)
            .alert(alertTitle, isPresented: $showAlert) {
                Button("好", role: .cancel) {}
            } message: { Text(alertMessage) }
            .onAppear(perform: refresh)
            .onChange(of: model.bodyRevision) { _, _ in refresh() }
            .task(id: heightSavedTick) { await clearSavedTick($heightSavedTick) }
            .task(id: weightSavedTick) { await clearSavedTick($weightSavedTick) }
    }

    private func refresh() {
        do {
            if let h = try model.body.height() {
                heightText = formatWeight(h)
            }
            loadError = nil
            fillRows(try model.body.weights())
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func fillRows(_ weights: [(String, Double)]) {
        let height = Double(heightText)
        var computed: [(date: String, weight: Double, delta: Double?, bmi: Double?, category: String)] = []
        for (i, pair) in weights.enumerated() {
            let delta = i == 0 ? nil : pair.1 - weights[i - 1].1
            let bmiValue = height.map { bmi(weightKg: pair.1, heightCm: $0) }
            computed.append((
                date: pair.0,
                weight: pair.1,
                delta: delta.map { ($0 * 10).rounded() / 10 },
                bmi: bmiValue.map { ($0 * 10).rounded() / 10 },
                category: bmiValue.map(bmiCategory) ?? ""
            ))
        }
        rows = computed.reversed()
    }

    private func saveHeight() {
        guard let value = Double(heightText) else {
            present("提示", "请输入有效身高")
            return
        }
        do {
            try model.body.setHeight(value)
            model.didChange(.body, message: "已保存身高")
            saveFeedback += 1
            heightSavedTick += 1
        } catch {
            present("失败", error.localizedDescription)
        }
    }

    private func saveWeight() {
        guard let value = Double(weightText) else {
            present("提示", "请输入有效体重")
            return
        }
        do {
            try model.body.setWeight(DateISO.string(date), value)
            weightText = ""
            model.didChange(.body, message: "已保存体重")
            saveFeedback += 1
            weightSavedTick += 1
        } catch {
            present("失败", error.localizedDescription)
        }
    }

    private func delete(_ day: String) {
        do {
            try model.body.deleteWeight(day)
            deleteFeedback += 1
            model.didChange(.body, message: "已删除体重记录")
        } catch {
            present("失败", error.localizedDescription)
        }
    }

    private func clearSavedTick(_ tick: Binding<Int>) async {
        guard tick.wrappedValue > 0 else { return }
        let current = tick.wrappedValue
        try? await Task.sleep(nanoseconds: 1_600_000_000)
        guard !Task.isCancelled, tick.wrappedValue == current else { return }
        tick.wrappedValue = 0
    }

    private func present(_ title: String, _ message: String) {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }
}
