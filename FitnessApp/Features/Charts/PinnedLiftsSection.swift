import GymBoyCore
import SwiftUI

struct WeekMuscleBar: Identifiable, Equatable {
    var name: String
    var count: Double
    var id: String { name }
}

struct PinnedLiftsSection: View {
    let names: [String]
    let snapshots: [PinnedLiftSnapshot]
    let weekSets: [WeekMuscleBar]
    var onSelect: (String) -> Void
    var onEdit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("主项")
                    .font(.headline)
                Spacer()
                Button("编辑", action: AppHaptics.action(onEdit))
                    .font(.subheadline.weight(.semibold))
            }
            if names.isEmpty {
                Text("选择要盯的动作，最多 4 个")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(names, id: \.self) { name in
                    Button { onSelect(name) } label: {
                        row(name)
                    }
                    .buttonStyle(.appPlain)
                }
            }
            Divider()
            Text("本周工作组数")
                .font(.subheadline.weight(.semibold))
            WeekMuscleChart(rows: weekSets)
            Text("主肌群全额，副肌群 × 0.5")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    private func row(_ name: String) -> some View {
        let snap = snapshots.first { $0.exercise == name }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(name)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Text(snap.map { "\(formatWeight($0.latest1RM)) kg" } ?? "尚无记录")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(snap == nil ? .secondary : .primary)
            }
            Text(caption(snap))
                .font(.caption)
                .foregroundStyle(snap?.stallCount ?? 0 >= 2 ? .orange : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func caption(_ snap: PinnedLiftSnapshot?) -> String {
        guard let snap else { return "估算 1RM · 尚无记录" }
        var text = "估算 1RM · \(deltaLine(snap.delta))"
        if snap.stallCount >= 2 {
            text += " · 连续 \(snap.stallCount) 次未涨"
        }
        return text
    }

    private func deltaLine(_ delta: Double?) -> String {
        guard let delta else { return "较上次 —" }
        if abs(delta) < 0.05 { return "较上次 0" }
        if delta > 0 { return "较上次 +\(formatWeight(delta))" }
        return "较上次 \(formatWeight(delta))"
    }
}

private struct WeekMuscleChart: View {
    let rows: [WeekMuscleBar]

    var body: some View {
        if rows.isEmpty {
            Text("本周还没有工作组")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            let maxCount = max(rows.map(\.count).max() ?? 1, 1)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(rows) { row in
                    HStack(spacing: 8) {
                        Text(row.name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 36, alignment: .leading)
                        GeometryReader { geo in
                            let width = max(6, geo.size.width * row.count / maxCount)
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(AppConstants.categoryColors[row.name] ?? Color.accentColor)
                                .frame(width: width, height: 10)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        }
                        .frame(height: 16)
                        Text(formatSetCount(row.count))
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .frame(width: 36, alignment: .trailing)
                    }
                    .accessibilityLabel("本周\(row.name) \(formatSetCount(row.count)) 组")
                }
            }
        }
    }
}

struct PinnedLiftEditor: View {
    let exercises: [String]
    @State private var selected: [String]
    var onSave: ([String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showFull = false

    init(exercises: [String], selected: [String], onSave: @escaping ([String]) -> Void) {
        self.exercises = exercises
        _selected = State(initialValue: selected)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            List(exercises, id: \.self) { name in
                Button { toggle(name) } label: {
                    HStack {
                        Text(name)
                        Spacer()
                        if selected.contains(name) {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
                .buttonStyle(.appPlain)
            }
            .navigationTitle("编辑主项")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: AppHaptics.action { dismiss() })
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成", action: AppHaptics.action { onSave(selected) })
                }
            }
            .alert("先取消一个", isPresented: $showFull) {
                Button("好", role: .cancel) {}
            } message: {
                Text("主项最多 4 个")
            }
        }
    }

    private func toggle(_ name: String) {
        if let index = selected.firstIndex(of: name) {
            selected.remove(at: index)
        } else if selected.count >= 4 {
            showFull = true
        } else {
            selected.append(name)
        }
    }
}
