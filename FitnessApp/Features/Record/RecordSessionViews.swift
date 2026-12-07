import GymBoyCore
import SwiftUI

struct SetDraft: Equatable {
    var weight = ""
    var reps = "8"
    var count = "1"
    var rir: Int?
    var warmup = false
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
                                    AppHaptics.lightTap()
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
                    Button("取消", action: AppHaptics.action { dismiss() })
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

struct NoteSwipeRow<Content: View>: View {
    var title: String
    var action: () -> Void
    @ViewBuilder var content: () -> Content

    @State private var offset: CGFloat = 0

    var body: some View {
        content()
            .offset(x: offset)
            .background(alignment: .trailing) {
                Button(title, role: .destructive) {
                    AppHaptics.lightTap()
                    withAnimation(.snappy) { offset = 0 }
                    action()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(maxHeight: .infinity)
                .background(Color.red, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .opacity(offset < -12 ? 1 : 0)
            }
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(drag)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 18)
            .onChanged { value in
                let dx = value.translation.width
                let dy = value.translation.height
                guard dx < 0, abs(dx) > abs(dy) else { return }
                offset = max(dx, -96)
            }
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                withAnimation(.snappy) {
                    offset = dx < -56 && abs(dx) > abs(dy) ? -88 : 0
                }
            }
    }
}

struct NoteLabeledRow<Content: View>: View {
    let label: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            content()
        }
    }
}

extension View {
    func noteValueChip() -> some View {
        font(.subheadline.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    func noteCapsule(prominent: Bool = false, selected: Bool = false, expands: Bool = false) -> some View {
        font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .foregroundStyle(prominent || selected ? Color.white : Color.primary)
            .frame(maxWidth: expands ? .infinity : nil)
            .background {
                Capsule().fill(prominent || selected ? Color.accentColor : Color(.tertiarySystemFill))
            }
    }
}
