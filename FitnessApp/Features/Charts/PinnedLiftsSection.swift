import GymBoyCore
import SwiftUI

struct PinnedLiftsSection: View {
    let names: [String]
    let snapshots: [PinnedLiftSnapshot]
    var onSelect: (String) -> Void
    var onEdit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("主项")
                    .font(.headline)
                Spacer()
                Button("编辑", action: onEdit)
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
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func row(_ name: String) -> some View {
        let snap = snapshots.first { $0.exercise == name }
        return VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .font(.subheadline.weight(.semibold))
            if let snap {
                Text("估算 1RM \(formatWeight(snap.latest1RM)) kg")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let delta = snap.delta {
                    Text(deltaLine(delta))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if snap.stallCount >= 2 {
                    Text("连续 \(snap.stallCount) 次未涨")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            } else {
                Text("尚无记录")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func deltaLine(_ delta: Double) -> String {
        if abs(delta) < 0.05 { return "与上次相同" }
        if delta > 0 { return "比上次 +\(formatWeight(delta)) kg" }
        return "比上次 \(formatWeight(delta)) kg"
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
                .buttonStyle(.plain)
            }
            .navigationTitle("编辑主项")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { onSave(selected) }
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
