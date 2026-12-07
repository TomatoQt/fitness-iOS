import GymBoyCore
import SwiftUI

struct CalendarSheet: View {
    @Binding var selectedDate: Date
    let marks: [String: DayMark]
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
                    Button("完成", action: AppHaptics.action { dismiss() })
                }
            }
        }
    }

    private func color(for kind: DayMark.Kind) -> Color {
        switch kind {
        case .trained: return .green
        case .planned: return .orange
        case .rest: return .gray.opacity(0.5)
        }
    }
}
