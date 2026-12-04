import GymBoyCore
import SwiftUI

struct SetDraft: Equatable {
    var weight = ""
    var reps = "8"
    var count = "1"
    var rir: Int?
    var warmup = false
}

struct RestTimerBar: View {
    let remaining: Int
    var onAdjust: (Int) -> Void
    var onSkip: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(remaining == 0 ? "休息结束" : clock(remaining))
                .font(.title3.monospacedDigit().weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("-15") { onAdjust(-15) }
                .buttonStyle(.bordered)
            Button("+15") { onAdjust(15) }
                .buttonStyle(.bordered)
            Button("跳过", action: onSkip)
                .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    private func clock(_ seconds: Int) -> String {
        String(format: "%02d:%02d", max(0, seconds) / 60, max(0, seconds) % 60)
    }
}

struct PlateCalculatorSheet: View {
    let initial: Double
    var onApply: (Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage("gymboy.barbellKg") private var barKg = defaultBarbellKg
    @State private var targetText: String
    @State private var didApply = false

    init(initial: Double, onApply: @escaping (Double) -> Void) {
        self.initial = initial
        self.onApply = onApply
        _targetText = State(initialValue: formatWeight(initial))
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("按杠铃总重量计算，含杠铃杆。哑铃和固定器械不用这个。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                LabeledContent("目标重量") {
                    TextField("kg", text: $targetText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
                Picker("杠铃杆", selection: $barKg) {
                    Text("20 kg").tag(20.0)
                    Text("15 kg").tag(15.0)
                }
                .pickerStyle(.segmented)
                Text(resultText)
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer()
            }
            .padding()
            .navigationTitle("配片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .onDisappear(perform: applyIfNeeded)
        }
        .presentationDetents([.medium])
    }

    private var resultText: String {
        guard let target = Double(targetText.trimmingCharacters(in: .whitespaces)) else {
            return "请输入目标重量"
        }
        return plateLoadText(targetKg: target, barKg: barKg)
    }

    private func applyIfNeeded() {
        guard !didApply else { return }
        didApply = true
        guard let value = Double(targetText.trimmingCharacters(in: .whitespaces)),
              abs(value - initial) > 1e-9 else { return }
        onApply(value)
    }
}

struct AddExerciseSheet: View {
    let profiles: [Database.ExerciseProfile]
    var onPick: (String) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(categories, id: \.self) { category in
                    let items = profiles.filter { $0.category == category }
                    if !items.isEmpty {
                        Section(category) {
                            ForEach(items, id: \.name) { item in
                                Button(item.name) {
                                    onPick(item.name)
                                    dismiss()
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("加动作")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}

func loggedSetLine(_ set: SetEntry, bodyweight: Bool) -> String {
    let weight = bodyweight
        ? describeWeight(set.weight, bodyweight: true)
        : "\(formatWeight(set.weight)) kg"
    var text = set.isWarmup ? "热身 \(weight) × \(set.reps)" : "\(weight) × \(set.reps)"
    if let rir = set.rir {
        text += " · RIR \(rir)"
    }
    return text
}

func effectiveLoad(weight: Double, ratio: Double, bodyWeight: Double?) -> Double {
    let load = max(0, (bodyWeight ?? 0) * ratio + weight)
    return (load * 10).rounded() / 10
}
