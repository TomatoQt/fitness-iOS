import GymBoyCore
import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel

    @State private var exerciseFilter = "全部动作"
    @State private var exercises: [String] = []
    @State private var useStart = false
    @State private var useEnd = false
    @State private var startDate = Calendar.current.date(byAdding: .day, value: -90, to: Date())!
    @State private var endDate = Date()
    @State private var records: [Record] = []
    @State private var sharePayload: SharePayload?
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false
    @State private var showExportPicker = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        FilterMenuChip(
                            caption: "动作",
                            choices: [FilterChoice(value: "全部动作", title: "全部动作")]
                                + exercises.map { FilterChoice(value: $0, title: $0) },
                            selection: $exerciseFilter
                        )
                        DateFilterChip(caption: "开始", date: $startDate, isActive: $useStart)
                        DateFilterChip(caption: "结束", date: $endDate, isActive: $useEnd)
                    }
                    .surfaceCard()
                    .plainListCard()
                }

                Section {
                    if records.isEmpty {
                        Text("没有匹配的记录").foregroundStyle(.secondary)
                    } else {
                        let volume = records.reduce(0) { $0 + $1.volume }
                        Text("\(records.count) 条 · 容量 \(formatWeight((volume * 10).rounded() / 10)) kg")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(records) { record in
                            Button {
                                model.openEditRecord(record.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(record.trainDate).font(.caption.monospacedDigit())
                                        Text(record.exercise).font(.subheadline.weight(.semibold))
                                        Spacer()
                                        Text("最大 \(formatWeight(record.maxWeight))kg")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(record.summary())
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button("编辑") { model.openEditRecord(record.id) }
                                Button("删除", role: .destructive) { delete(record.id) }
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("历史记录")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("导出筛选") { showExportPicker = true }
                        .disabled(records.isEmpty)
                }
            }
            .confirmationDialog("导出格式", isPresented: $showExportPicker) {
                Button("CSV") { exportFiltered(ext: "csv") }
                Button("JSON") { exportFiltered(ext: "json") }
                Button("取消", role: .cancel) {}
            }
            .sheet(item: $sharePayload) { payload in
                ActivityView(items: [payload.url])
            }
            .alert(alertTitle, isPresented: $showAlert) {
                Button("好", role: .cancel) {}
            } message: { Text(alertMessage) }
            .onAppear(perform: bootstrap)
            .onChange(of: model.refreshToken) { _, _ in refresh() }
            .onChange(of: exerciseFilter) { _, _ in refresh() }
            .onChange(of: useStart) { _, _ in refresh() }
            .onChange(of: useEnd) { _, _ in refresh() }
            .onChange(of: startDate) { _, _ in
                if useStart { refresh() }
            }
            .onChange(of: endDate) { _, _ in
                if useEnd { refresh() }
            }
        }
    }

    private func bootstrap() {
        exercises = (try? model.database.exercisesWithRecords()) ?? []
        refresh()
    }

    private func refresh() {
        exercises = (try? model.database.exercisesWithRecords()) ?? []
        let exercise = exerciseFilter == "全部动作" ? nil : exerciseFilter
        let start = useStart ? DateISO.string(startDate) : nil
        let end = useEnd ? DateISO.string(endDate) : nil
        records = (try? model.database.getRecords(exercise: exercise, start: start, end: end)) ?? []
    }

    private func delete(_ id: Int) {
        do {
            try model.database.deleteRecord(id)
            model.bumpRefresh("已删除记录")
        } catch {
            alertTitle = "删除失败"
            alertMessage = error.localizedDescription
            showAlert = true
        }
    }

    private func exportFiltered(ext: String) {
        do {
            let url = try TempExport.makeURL(filename: "健身记录_\(DateISO.string(Date())).\(ext)")
            let height = try model.database.getHeight()
            let body = try model.database.listBodyWeights()
            try Exporter.export(records: records, to: url, bodyWeights: body, height: height)
            sharePayload = SharePayload(url: url)
        } catch {
            alertTitle = "导出失败"
            alertMessage = error.localizedDescription
            showAlert = true
        }
    }
}
