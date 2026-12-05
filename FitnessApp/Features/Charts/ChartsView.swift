import Charts
import GymBoyCore
import SwiftUI
import UIKit

private enum ChartKind: String, CaseIterable, Identifiable {
    case trend = "单动作进步趋势"
    case weekly = "每周训练容量"
    case distribution = "训练部位分布"
    case adherence = "计划完成情况"
    case body = "体重 / BMI 变化"
    case muscle = "每周肌群组数"
    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .trend: return "趋势"
        case .weekly: return "容量"
        case .distribution: return "部位"
        case .adherence: return "计划"
        case .body: return "体重"
        case .muscle: return "肌群"
        }
    }

    var symbolName: String {
        switch self {
        case .trend: return "chart.line.uptrend.xyaxis"
        case .weekly: return "chart.bar.fill"
        case .distribution: return "chart.pie.fill"
        case .adherence: return "checklist"
        case .body: return "figure.stand"
        case .muscle: return "figure.strengthtraining.traditional"
        }
    }
}

private struct WeeklyBar: Identifiable, Equatable {
    let id: Int
    let week: Date
    let value: Double
    let category: String
}

struct ChartsView: View {
    @EnvironmentObject private var model: AppModel

    @State private var kind: ChartKind = .trend
    @State private var exercise = ""
    @State private var exercises: [String] = []
    @State private var metric: Metric = .maxWeight
    @State private var rangeLabel = "最近90天"
    @State private var displayedKind: ChartKind = .trend
    @State private var displayedMetric: Metric = .maxWeight
    @State private var bests: [PersonalBest] = []
    @State private var cachedRecords: [GymBoyCore.Record] = []
    @State private var cachedWeights: [(String, Double)] = []
    @State private var cachedHeight: Double?
    @State private var cachedAdherenceName: String?
    @State private var cachedAdherence: [WeekAdherence] = []
    @State private var trendDates: [Date] = []
    @State private var trendValues: [Double] = []
    @State private var trendFitted: [Double] = []
    @State private var weeklyBars: [WeeklyBar] = []
    @State private var distribution: [(String, Int)] = []
    @State private var adherence: [WeekAdherence] = []
    @State private var adherenceName = ""
    @State private var bodyPoints: [(Date, Double, Double?)] = []
    @State private var tip = ""
    @State private var guideDate: Date?
    @State private var selectedTrendIndex: Int?
    @State private var drawTask: Task<Void, Never>?
    @State private var muscles: [String: ExerciseMuscles] = [:]
    @State private var pinnedNames: [String] = []
    @State private var pinnedSnapshots: [PinnedLiftSnapshot] = []
    @State private var trainingFailed = false
    @State private var bodyFailed = false
    @State private var showPinEditor = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    if trainingFailed {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("图表没有加载出来")
                            Button("重试", action: reloadTraining)
                        }
                        .surfaceCard()
                        .padding(.horizontal)
                        .padding(.top, 8)
                    }
                    if !trainingFailed {
                        PinnedLiftsSection(
                            names: pinnedNames,
                            snapshots: pinnedSnapshots,
                            weekSets: currentWeekMuscleBars(),
                            onSelect: focusPinned,
                            onEdit: { showPinEditor = true }
                        )
                        .notebookCard(emphasized: true)
                        .padding(.horizontal)
                        .padding(.top, 8)
                    }
                    if !trainingFailed {
                    VStack(alignment: .leading, spacing: 12) {
                        ChartFilterBar(
                            kind: $kind,
                            exercise: $exercise,
                            exercises: exercises,
                            metric: $metric
                        )
                        .equatable()
                        RangeSegmentBar(
                            selection: $rangeLabel,
                            options: AppConstants.rangeOptions.map(\.0)
                        )
                        .equatable()
                    }
                    .surfaceCard()
                    .padding(.horizontal)
                    .padding(.top, 8)
                    .padding(.bottom, 4)

                    VStack(alignment: .leading, spacing: 16) {
                        ChartCanvas(
                            kind: displayedKind,
                            metric: displayedMetric,
                            tip: tip,
                            guideDate: $guideDate,
                            selectedTrendIndex: $selectedTrendIndex,
                            trendDates: trendDates,
                            trendValues: trendValues,
                            trendFitted: trendFitted,
                            weeklyBars: weeklyBars,
                            distribution: distribution,
                            adherence: adherence,
                            bodyPoints: bodyPoints
                        )
                        .equatable()
                        .surfaceCard()
                        .transaction { $0.disablesAnimations = true }
                        if kind == .body && bodyFailed {
                            Button("重试", action: reloadBody)
                                .padding(.horizontal, 4)
                        }
                        if kind == .trend {
                            BestsSection(bests: bests)
                                .equatable()
                                .surfaceCard()
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    }
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("图表分析")
            .sheet(isPresented: $showPinEditor) {
                PinnedLiftEditor(exercises: exercises, selected: pinnedNames, onSave: savePins)
            }
            .onAppear {
                reloadTraining()
                reloadBody()
            }
            .onChange(of: model.trainingRevision) { _, _ in reloadTraining() }
            .onChange(of: model.exerciseRevision) { _, _ in reloadTraining() }
            .onChange(of: model.planRevision) { _, _ in reloadAdherence() }
            .onChange(of: model.bodyRevision) { _, _ in reloadBody() }
            .onChange(of: kind) { _, _ in scheduleDraw() }
            .onChange(of: exercise) { _, _ in scheduleDraw() }
            .onChange(of: metric) { _, _ in scheduleDraw() }
            .onChange(of: rangeLabel) { _, _ in scheduleDraw(delayNanoseconds: 260_000_000) }
        }
    }

    private func currentWeekMuscleBars() -> [WeekMuscleBar] {
        let start = weekStart(Date())
        let startISO = DateISO.string(start)
        guard let end = Calendar.current.date(byAdding: .day, value: 7, to: start) else { return [] }
        let endISO = DateISO.string(end)
        let weekRecords = cachedRecords.filter { record in
            record.trainDate >= startISO && record.trainDate < endISO
        }
        return muscleSetTotals(records: weekRecords, muscles: muscles)
            .filter { $0.value > 0.049 }
            .sorted { lhs, rhs in
                if abs(lhs.value - rhs.value) > 0.049 { return lhs.value > rhs.value }
                return lhs.key < rhs.key
            }
            .map { WeekMuscleBar(name: $0.key, count: $0.value) }
    }

    private func focusPinned(_ name: String) {
        kind = .trend
        metric = .best1RM
        exercise = name
    }

    private func savePins(_ names: [String]) {
        do {
            try model.charts.setPinned(names)
            pinnedNames = names
            pinnedSnapshots = pinnedLiftSnapshots(records: cachedRecords, names: names)
            showPinEditor = false
        } catch {
            trainingFailed = false
        }
    }

    private func reloadTraining() {
        drawTask?.cancel()
        do {
            let data = try model.charts.loadTraining()
            cachedRecords = data.records
            exercises = data.exerciseNames
            muscles = data.muscles
            pinnedNames = data.pinnedNames
            pinnedSnapshots = data.pinned
            cachedAdherenceName = data.adherenceName
            cachedAdherence = data.adherence
            bests = personalBests(cachedRecords)
            trainingFailed = false
            if exercise.isEmpty || !exercises.contains(exercise) {
                exercise = exercises.first ?? ""
            }
            draw()
        } catch {
            trainingFailed = true
        }
    }

    private func reloadAdherence() {
        do {
            if let result = try model.charts.loadAdherence() {
                cachedAdherenceName = result.0
                cachedAdherence = result.1
            } else {
                cachedAdherenceName = nil
                cachedAdherence = []
            }
            if kind == .adherence { draw() }
        } catch {
            trainingFailed = true
        }
    }

    private func reloadBody() {
        do {
            let data = try model.charts.loadBody()
            cachedWeights = data.weights
            cachedHeight = data.height
            bodyFailed = false
            if kind == .body { draw() }
        } catch {
            bodyFailed = true
            if kind == .body { draw() }
        }
    }

    /// 时间范围的胶囊大约滑 220ms。图表如果在这段时间里重绘，主线程会把滑动打掉，所以等滑动结束后再提交数据。
    private func scheduleDraw(delayNanoseconds: UInt64 = 0) {
        drawTask?.cancel()
        drawTask = Task { @MainActor in
            if delayNanoseconds > 0 {
                do {
                    try await Task.sleep(nanoseconds: delayNanoseconds)
                } catch {
                    return
                }
            } else {
                await Task.yield()
            }
            guard !Task.isCancelled else { return }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                draw()
            }
        }
    }

    private func selectedRangeStart() -> Date? {
        guard let days = AppConstants.rangeOptions.first(where: { $0.0 == rangeLabel })?.1 else { return nil }
        return Calendar.current.date(byAdding: .day, value: -days, to: Date())
    }

    private func filteredRecords(exerciseOnly: Bool) -> [GymBoyCore.Record] {
        let name = exerciseOnly ? exercise.nilIfEmpty : nil
        let start = selectedRangeStart().map(DateISO.string)
        return cachedRecords.filter { record in
            if let name, record.exercise != name { return false }
            if let start, record.trainDate < start { return false }
            return true
        }
    }

    private func makeWeeklyBars(weeks: [Date], series: [String: [Double]]) -> [WeeklyBar] {
        var rows: [WeeklyBar] = []
        var id = 0
        for category in series.keys.sorted() {
            let values = series[category] ?? []
            for (index, value) in values.enumerated() where index < weeks.count {
                rows.append(WeeklyBar(id: id, week: weeks[index], value: value, category: category))
                id += 1
            }
        }
        return rows
    }

    private func draw() {
        displayedKind = kind
        displayedMetric = metric
        tip = ""
        guideDate = nil
        selectedTrendIndex = nil
        switch kind {
        case .trend:
            let records = filteredRecords(exerciseOnly: true)
            let series = exerciseSeries(records: records, metric: metric)
            trendDates = series.dates
            trendValues = series.values
            if let trend = linearTrend(dates: series.dates, values: series.values) {
                trendFitted = trend.fitted
                tip = "趋势约 \(trend.perWeek >= 0 ? "+" : "")\(formatWeight((trend.perWeek * 10).rounded() / 10)) \(metric.unit)/周"
            } else {
                trendFitted = []
            }
            if series.values.isEmpty {
                tip = "该时间范围内没有数据"
            }

        case .weekly:
            let records = filteredRecords(exerciseOnly: false)
            let result = weeklyVolume(records: records)
            weeklyBars = makeWeeklyBars(weeks: result.weeks, series: result.series)
            tip = result.weeks.isEmpty ? "该时间范围内没有数据" : "按部位堆叠的每周训练容量"

        case .distribution:
            distribution = setsByCategory(filteredRecords(exerciseOnly: false))
            tip = distribution.isEmpty ? "该时间范围内没有数据" : "按组数统计的训练部位分布"

        case .muscle:
            let records = filteredRecords(exerciseOnly: false)
            let result = weeklyMuscleSets(records: records, muscles: muscles)
            weeklyBars = makeWeeklyBars(weeks: result.weeks, series: result.series)
            tip = result.weeks.isEmpty ? "该时间范围内没有数据" : "按主肌群计 1 组、副肌群计 0.5 组"

        case .adherence:
            if let name = cachedAdherenceName {
                adherenceName = name
                if let start = selectedRangeStart() {
                    adherence = cachedAdherence.filter { $0.week >= weekStart(start) }
                } else {
                    adherence = cachedAdherence
                }
                tip = "当前计划「\(adherenceName)」完成情况"
            } else {
                adherence = []
                adherenceName = ""
                tip = "没有当前计划或训练记录"
            }

        case .body:
            if bodyFailed {
                bodyPoints = []
                tip = "身体数据没有加载出来"
                break
            }
            let days = AppConstants.rangeOptions.first { $0.0 == rangeLabel }?.1
            let filtered = cachedWeights.filter { day, _ in
                guard let days, let parsed = DateISO.parse(day) else { return true }
                let since = Calendar.current.date(byAdding: .day, value: -days, to: Date())!
                return parsed >= since
            }
            bodyPoints = filtered.compactMap { day, weight in
                guard let date = DateISO.parse(day) else { return nil }
                let bmiValue = cachedHeight.map { bmi(weightKg: weight, heightCm: $0) }
                return (date, weight, bmiValue)
            }
            tip = bodyChangeTip()
        }
    }

    private func bodyChangeTip() -> String {
        if bodyPoints.isEmpty { return "没有体重数据" }
        guard bodyPoints.count > 1, let first = bodyPoints.first, let last = bodyPoints.last else {
            return cachedHeight == nil ? "未设置身高，仅显示体重" : "至少两条体重记录后显示变化量"
        }
        let span = "\(DateISO.string(first.0)) → \(DateISO.string(last.0))"
        var text = "\(span)  体重 \(formatSignedChange(last.1 - first.1, unit: "kg"))"
        if let start = first.2, let end = last.2 {
            text += "，BMI \(formatSignedChange(end - start, unit: ""))"
        }
        return text
    }
}

private struct RangeSegmentBar: View, Equatable {
    @Binding var selection: String
    let options: [String]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var thumbIndex: Int

    static func == (lhs: RangeSegmentBar, rhs: RangeSegmentBar) -> Bool {
        lhs.selection == rhs.selection && lhs.options == rhs.options
    }

    init(selection: Binding<String>, options: [String]) {
        _selection = selection
        self.options = options
        _thumbIndex = State(initialValue: options.firstIndex(of: selection.wrappedValue) ?? 0)
    }

    private var thumbFill: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? .systemGray3 : .white
        })
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.element) { index, option in
                Button {
                    select(index)
                }                 label: {
                    Text(AppConstants.rangeShortLabel(option))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(thumbIndex == index ? Color.primary : Color.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option)
                .accessibilityAddTraits(thumbIndex == index ? .isSelected : [])
            }
        }
        .frame(height: 32)
        .background(alignment: .leading) {
            GeometryReader { geo in
                let count = CGFloat(max(options.count, 1))
                let segment = geo.size.width / count
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(thumbFill)
                    .overlay {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    }
                    .frame(width: segment, height: geo.size.height)
                    .offset(x: CGFloat(thumbIndex) * segment)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: thumbIndex)
            }
            .allowsHitTesting(false)
        }
        .padding(2)
        .background {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(.tertiarySystemFill))
        }
        .sensoryFeedback(.selection, trigger: thumbIndex)
        .accessibilityElement(children: .contain)
        .onChange(of: selection) { _, newValue in
            let index = options.firstIndex(of: newValue) ?? 0
            guard index != thumbIndex else { return }
            thumbIndex = index
        }
    }

    private func select(_ index: Int) {
        guard options.indices.contains(index), thumbIndex != index else { return }
        thumbIndex = index
        selection = options[index]
    }
}

private struct ChartFilterBar: View, Equatable {
    @Binding var kind: ChartKind
    @Binding var exercise: String
    let exercises: [String]
    @Binding var metric: Metric

    static func == (lhs: ChartFilterBar, rhs: ChartFilterBar) -> Bool {
        lhs.kind == rhs.kind
            && lhs.exercise == rhs.exercise
            && lhs.exercises == rhs.exercises
            && lhs.metric == rhs.metric
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ChartKind.allCases) { item in
                        let selected = kind == item
                        Button {
                            kind = item
                        } label: {
                            Label(item.shortTitle, systemImage: item.symbolName)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .foregroundStyle(selected ? Color.white : Color.primary)
                                .background(selected ? Color.accentColor : Color(.tertiarySystemFill), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.rawValue)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .sensoryFeedback(.selection, trigger: kind)

            if kind == .trend {
                HStack(alignment: .top, spacing: 8) {
                    FilterMenuChip(
                        caption: "动作",
                        choices: exercises.isEmpty
                            ? [FilterChoice(value: "", title: "无动作")]
                            : exercises.map { FilterChoice(value: $0, title: $0) },
                        selection: $exercise,
                        emptyTitle: "无动作"
                    )
                    FilterMenuChip(
                        caption: "指标",
                        choices: Metric.allCases.map { FilterChoice(value: $0, title: $0.rawValue) },
                        selection: $metric
                    )
                }
            }
        }
    }
}

private struct ChartCanvas: View, Equatable {
    private static let symbolLimit = 40

    let kind: ChartKind
    let metric: Metric
    let tip: String
    @Binding var guideDate: Date?
    @Binding var selectedTrendIndex: Int?
    let trendDates: [Date]
    let trendValues: [Double]
    let trendFitted: [Double]
    let weeklyBars: [WeeklyBar]
    let distribution: [(String, Int)]
    let adherence: [WeekAdherence]
    let bodyPoints: [(Date, Double, Double?)]

    static func == (lhs: ChartCanvas, rhs: ChartCanvas) -> Bool {
        lhs.guideDate == rhs.guideDate
            && lhs.selectedTrendIndex == rhs.selectedTrendIndex
            && lhs.kind == rhs.kind
            && lhs.metric == rhs.metric
            && lhs.tip == rhs.tip
            && lhs.trendDates == rhs.trendDates
            && lhs.trendValues == rhs.trendValues
            && lhs.trendFitted == rhs.trendFitted
            && lhs.weeklyBars == rhs.weeklyBars
            && distributionEqual(lhs.distribution, rhs.distribution)
            && bodyPointsEqual(lhs.bodyPoints, rhs.bodyPoints)
            && adherenceEqual(lhs.adherence, rhs.adherence)
    }

    private static func distributionEqual(_ lhs: [(String, Int)], _ rhs: [(String, Int)]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        return zip(lhs, rhs).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
    }

    private static func bodyPointsEqual(
        _ lhs: [(Date, Double, Double?)],
        _ rhs: [(Date, Double, Double?)]
    ) -> Bool {
        guard lhs.count == rhs.count else { return false }
        return zip(lhs, rhs).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 && $0.2 == $1.2 }
    }

    private static func adherenceEqual(_ lhs: [WeekAdherence], _ rhs: [WeekAdherence]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        return zip(lhs, rhs).allSatisfy { left, right in
            left.week == right.week
                && left.doneItems == right.doneItems
                && left.plannedItems == right.plannedItems
        }
    }

    private var isEmpty: Bool {
        switch kind {
        case .trend:
            return trendValues.isEmpty
        case .weekly:
            return weeklyBars.isEmpty
        case .distribution:
            return distribution.isEmpty
        case .adherence:
            return adherence.isEmpty
        case .body:
            return bodyPoints.isEmpty
        case .muscle:
            return weeklyBars.isEmpty
        }
    }

    var body: some View {
        if isEmpty && !tip.isEmpty {
            ContentUnavailableView(tip, systemImage: "chart.xyaxis.line")
                .frame(maxWidth: .infinity)
                .frame(height: 260)
        } else if isEmpty {
            Color.clear.frame(height: 260)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                chartArea
                if !tip.isEmpty {
                    Text(tip)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    @ViewBuilder
    private var chartArea: some View {
        switch kind {
        case .trend:
            trendChart
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) }
        case .weekly:
            weeklyChart
        case .distribution:
            distributionChart
        case .adherence:
            adherenceChart
        case .body:
            bodyChart
        case .muscle:
            weeklyChart
        }
    }

    private var trendChart: some View {
        let metricLabel = metric.rawValue
        let points = Array(zip(trendDates, trendValues))
        let fitted: [(Date, Double)] = trendFitted.count == trendDates.count
            ? Array(zip(trendDates, trendFitted))
            : []
        let showAllSymbols = points.count <= Self.symbolLimit
        return Chart {
            ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                LineMark(
                    x: .value("日期", point.0),
                    y: .value(metricLabel, point.1),
                    series: .value("系列", "实测")
                )
                .foregroundStyle(by: .value("系列", "实测"))
                if showAllSymbols || index == selectedTrendIndex {
                    PointMark(
                        x: .value("日期", point.0),
                        y: .value(metricLabel, point.1)
                    )
                    .foregroundStyle(by: .value("系列", "实测"))
                    .symbol(Circle())
                    .symbolSize(36)
                }
            }
            ForEach(Array(fitted.enumerated()), id: \.offset) { _, point in
                LineMark(
                    x: .value("日期", point.0),
                    y: .value(metricLabel, point.1),
                    series: .value("系列", "趋势")
                )
                .foregroundStyle(by: .value("系列", "趋势"))
                .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
            }
        }
        .chartForegroundStyleScale([
            "实测": Color.accentColor,
            "趋势": Color.orange,
        ])
        .frame(height: 260)
        .chartOverlay { proxy in
            GeometryReader { geometry in
                ZStack {
                    TrendScrubCatcher(
                        onScrub: { location in
                            updateTrendGuide(at: location, proxy: proxy, geometry: geometry)
                        },
                        onEnd: {
                            guideDate = nil
                            selectedTrendIndex = nil
                        }
                    )
                    trendGuideOverlay(proxy: proxy, geometry: geometry, metricLabel: metricLabel)
                }
            }
        }
    }

    @ViewBuilder
    private func trendGuideOverlay(proxy: ChartProxy, geometry: GeometryProxy, metricLabel: String) -> some View {
        if let anchor = proxy.plotFrame {
            let frame = geometry[anchor]
            ZStack {
                if let guideDate, let x = proxy.position(forX: guideDate) {
                    Path { path in
                        let lineX = frame.origin.x + x
                        path.move(to: CGPoint(x: lineX, y: frame.origin.y))
                        path.addLine(to: CGPoint(x: lineX, y: frame.origin.y + frame.height))
                    }
                    .stroke(Color.secondary, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
                if let selectedTrendIndex,
                   trendDates.indices.contains(selectedTrendIndex),
                   trendValues.indices.contains(selectedTrendIndex),
                   let plotX = proxy.position(forX: trendDates[selectedTrendIndex]),
                   let plotY = proxy.position(forY: trendValues[selectedTrendIndex]) {
                    let date = trendDates[selectedTrendIndex]
                    let value = trendValues[selectedTrendIndex]
                    trendCallout(date: date, value: value, metricLabel: metricLabel)
                        .position(
                            x: min(max(frame.origin.x + plotX, frame.minX + 58), frame.maxX - 58),
                            y: min(max(frame.origin.y + plotY - 32, frame.minY + 22), frame.maxY - 22)
                        )
                }
            }
            .allowsHitTesting(false)
        }
    }

    private func trendCallout(date: Date, value: Double, metricLabel: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(DateISO.string(date))
                .font(.caption2.monospacedDigit())
            Text("\(metricLabel) \(formatTrendValue(value))")
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(Color.primary)
        .padding(6)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color.secondary.opacity(0.45), lineWidth: 0.5)
        }
    }

    private func updateTrendGuide(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) {
        guard let anchor = proxy.plotFrame else { return }
        let frame = geometry[anchor]
        let x = location.x - frame.origin.x
        guard x >= 0, x <= frame.size.width,
              let date: Date = proxy.value(atX: x, as: Date.self) else {
            guideDate = nil
            selectedTrendIndex = nil
            return
        }
        let bounds = trendDates.reduce(into: (min: date, max: date)) { range, point in
            range.min = min(range.min, point)
            range.max = max(range.max, point)
        }
        guideDate = min(max(date, bounds.min), bounds.max)
        guard trendDates.count == trendValues.count, !trendDates.isEmpty else {
            selectedTrendIndex = nil
            return
        }
        var bestIndex = 0
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for index in trendDates.indices {
            guard let pointX = proxy.position(forX: trendDates[index]) else { continue }
            let distance = abs(pointX - x)
            if distance < bestDistance {
                bestDistance = distance
                bestIndex = index
            }
        }
        let threshold = trendSnapThreshold(around: bestIndex, proxy: proxy)
        selectedTrendIndex = bestDistance <= threshold ? bestIndex : nil
    }

    private func trendSnapThreshold(around index: Int, proxy: ChartProxy) -> CGFloat {
        guard trendDates.indices.contains(index),
              let x = proxy.position(forX: trendDates[index]) else { return 16 }
        var gaps: [CGFloat] = []
        if index > 0, let previous = proxy.position(forX: trendDates[index - 1]) {
            gaps.append(abs(x - previous))
        }
        if index + 1 < trendDates.count, let next = proxy.position(forX: trendDates[index + 1]) {
            gaps.append(abs(next - x))
        }
        return max(16, (gaps.min() ?? 32) / 2)
    }

    private func formatTrendValue(_ value: Double) -> String {
        switch metric {
        case .totalReps, .setCount:
            return "\(Int(value.rounded()))\(metric.unit)"
        default:
            return "\(formatWeight((value * 10).rounded() / 10))\(metric.unit)"
        }
    }

    private var weeklyChart: some View {
        let categories = weeklyCategories
        let weekCount = Set(weeklyBars.map(\.week)).count
        let totals = Dictionary(grouping: weeklyBars, by: \.week).mapValues { bars in
            bars.reduce(0) { $0 + $1.value }
        }
        return VStack(alignment: .leading, spacing: 0) {
        Chart {
            ForEach(weeklyBars) { bar in
                let total = totals[bar.week] ?? 0
                BarMark(
                    x: .value("周", bar.week),
                    y: .value(kind == .muscle ? "组" : "容量", bar.value)
                )
                .foregroundStyle(by: .value("部位", bar.category))
                .annotation(position: .overlay) {
                    if bar.value > 0, total > 0, bar.value / total >= 0.18 {
                        Text(formatWeight(bar.value))
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.35), radius: 1, y: 0)
                    }
                }
                .annotation(position: .top) {
                    if bar.category == categories.last, total > 0 {
                        Text(formatWeight(total))
                            .font(.caption2.weight(.semibold))
                    }
                }
            }
        }
        .chartForegroundStyleScale(
            domain: categories,
            range: categories.map { AppConstants.categoryColors[$0] ?? Color(.systemGray) }
        )
        .chartLegend(.hidden)
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) }
        .chartYAxis { AxisMarks(position: .leading) { value in
            AxisGridLine()
            AxisValueLabel {
                if let number = value.as(Double.self) {
                    Text(formatWeight(number))
                }
            }
        }}
        .chartPlotStyle { $0.padding(.top, 14) }
        .modifier(WeekChartScroll(enabled: weekCount > 8))
        .frame(height: 280)
        .padding(.bottom, 36)

        ChartLegendBar(items: categories.map { category in
            (category, AppConstants.categoryColors[category] ?? Color(.systemGray))
        })
        .padding(.top, 4)
        }
    }

    private var weeklyCategories: [String] {
        var seen: [String] = []
        for bar in weeklyBars where !seen.contains(bar.category) {
            seen.append(bar.category)
        }
        return seen
    }

    private var distributionChart: some View {
        let total = distribution.reduce(0) { $0 + $1.1 }
        return VStack(alignment: .leading, spacing: 12) {
            Chart {
                ForEach(distribution, id: \.0) { item in
                    let share = total > 0 ? Double(item.1) / Double(total) : 0
                    SectorMark(
                        angle: .value("组数", item.1),
                        innerRadius: .ratio(0.45)
                    )
                    .foregroundStyle(by: .value("部位", item.0))
                    .annotation(position: .overlay) {
                        if share >= 0.08 {
                            Text("\(Int((share * 100).rounded()))%")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.35), radius: 1, y: 0)
                        }
                    }
                }
            }
            .chartForegroundStyleScale(
                domain: distribution.map(\.0),
                range: distribution.map { AppConstants.categoryColors[$0.0] ?? Color(.systemGray) }
            )
            .chartLegend(.hidden)
            .frame(height: 220)

            ForEach(distribution, id: \.0) { item in
                let share = total > 0 ? Double(item.1) / Double(total) : 0
                HStack(spacing: 8) {
                    Circle()
                        .fill(AppConstants.categoryColors[item.0] ?? Color(.systemGray))
                        .frame(width: 8, height: 8)
                    Text(item.0)
                    Spacer(minLength: 8)
                    Text("\(item.1) 组")
                    Text("\(Int((share * 100).rounded()))%")
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
                .font(.caption)
            }
        }
    }

    private var adherenceChart: some View {
        let weekCount = adherence.count
        return VStack(alignment: .leading, spacing: 0) {
        Chart {
            ForEach(Array(adherence.enumerated()), id: \.offset) { _, week in
                BarMark(
                    x: .value("周", week.week),
                    y: .value("状态", week.doneItems)
                )
                .foregroundStyle(by: .value("状态", "已完成"))
                BarMark(
                    x: .value("周", week.week),
                    y: .value("状态", max(0, week.plannedItems - week.doneItems))
                )
                .foregroundStyle(by: .value("状态", "未完成"))
                .annotation(position: .top) {
                    VStack(spacing: 0) {
                        Text(week.plannedItems > 0 ? "\(week.doneItems)/\(week.plannedItems)" : "\(week.doneItems)")
                        if week.plannedItems > 0 {
                            Text("\(Int((Double(week.doneItems) / Double(week.plannedItems) * 100).rounded()))%")
                        }
                    }
                    .font(.caption2.weight(.semibold))
                    .multilineTextAlignment(.center)
                }
            }
        }
        .chartForegroundStyleScale([
            "已完成": Color.green,
            "未完成": Color.gray.opacity(0.35),
        ])
        .chartLegend(.hidden)
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) }
        .chartYAxis { AxisMarks(position: .leading) }
        .chartPlotStyle { $0.padding(.top, 26) }
        .modifier(WeekChartScroll(enabled: weekCount > 8))
        .frame(height: 280)
        .padding(.bottom, 36)

        ChartLegendBar(items: [
            ("已完成", .green),
            ("未完成", Color.gray.opacity(0.35)),
        ])
        .padding(.top, 4)
        }
    }

    private var bodyChart: some View {
        let weights = bodyPoints.map { (date: $0.0, value: $0.1) }
        let bmis = bodyPoints.compactMap { point -> (date: Date, value: Double)? in
            guard let bmi = point.2 else { return nil }
            return (point.0, bmi)
        }
        return ZStack {
            bodySeriesChart(
                points: weights,
                color: .blue,
                unit: "kg",
                domain: paddedDomain(weights.map(\.value), minimumSpan: 1.6),
                labelsOnLeading: true,
                showsXAxis: true
            )
            if !bmis.isEmpty {
                bodySeriesChart(
                    points: bmis,
                    color: .orange,
                    unit: "",
                    domain: paddedDomain(bmis.map(\.value), minimumSpan: 0.8),
                    labelsOnLeading: false,
                    showsXAxis: false
                )
                .allowsHitTesting(false)
            }
        }
        .frame(height: 340)
    }

    /// 体重和 BMI 数值差一个数量级，必须各用各的纵轴，否则 70kg 会贴在为 BMI 准备的 60 刻度上方。
    private func bodySeriesChart(
        points: [(date: Date, value: Double)],
        color: Color,
        unit: String,
        domain: ClosedRange<Double>,
        labelsOnLeading: Bool,
        showsXAxis: Bool
    ) -> some View {
        let lastIndex = points.count - 1
        let firstValue = points.first?.value
        return Chart {
            ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                LineMark(
                    x: .value("日期", point.date),
                    y: .value("数值", point.value)
                )
                .foregroundStyle(color)
                if index == lastIndex {
                    PointMark(
                        x: .value("日期", point.date),
                        y: .value("数值", point.value)
                    )
                    .foregroundStyle(color)
                    .symbolSize(28)
                    .annotation(position: labelsOnLeading ? .top : .bottom, spacing: 2) {
                        valueChangeLabel(
                            value: point.value,
                            delta: firstValue.map { point.value - $0 },
                            unit: unit,
                            color: color
                        )
                    }
                }
            }
        }
        .chartYScale(domain: domain)
        .chartYAxis {
            bodyYAxis(position: .leading, alignTrailing: true, active: labelsOnLeading, color: color, grid: labelsOnLeading)
            bodyYAxis(position: .trailing, alignTrailing: false, active: !labelsOnLeading, color: color, grid: false)
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisGridLine().foregroundStyle(showsXAxis ? Color.secondary.opacity(0.25) : Color.clear)
                AxisTick().foregroundStyle(showsXAxis ? Color.secondary : Color.clear)
                AxisValueLabel().foregroundStyle(showsXAxis ? Color.secondary : Color.clear)
            }
        }
        .chartLegend(.hidden)
        .chartPlotStyle { plot in
            plot.padding(.top, 8).padding(.bottom, 4).background(Color.clear)
        }
    }

    @AxisContentBuilder
    private func bodyYAxis(
        position: AxisMarkPosition,
        alignTrailing: Bool,
        active: Bool,
        color: Color,
        grid: Bool
    ) -> some AxisContent {
        AxisMarks(position: position, values: .automatic(desiredCount: 4)) { value in
            AxisGridLine().foregroundStyle(grid ? Color.secondary.opacity(0.25) : Color.clear)
            AxisValueLabel {
                if let number = value.as(Double.self) {
                    Text(formatWeight(number))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(active ? color : Color.clear)
                        .frame(width: 36, alignment: alignTrailing ? .trailing : .leading)
                }
            }
        }
    }

    private func paddedDomain(_ values: [Double], minimumSpan: Double) -> ClosedRange<Double> {
        guard let low = values.min(), let high = values.max() else { return 0...1 }
        let span = max(high - low, minimumSpan)
        let mid = (low + high) / 2
        let half = span / 2 * 1.12
        return (mid - half)...(mid + half)
    }

    private func valueChangeLabel(value: Double, delta: Double?, unit: String, color: Color) -> some View {
        let shown = (value * 10).rounded() / 10
        let valueText = "\(formatWeight(shown))\(unit)"
        let text: String
        if let delta, abs(delta) > 0.000_1, bodyPoints.count > 1 {
            text = "\(valueText)  \(formatSignedChange(delta, unit: unit))"
        } else {
            text = valueText
        }
        return Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Color(.systemBackground).opacity(0.92), in: Capsule())
    }

}

private func formatSignedChange(_ value: Double, unit: String) -> String {
    let rounded = (value * 10).rounded() / 10
    let text = formatWeight(rounded)
    if rounded > 0 { return "+\(text)\(unit)" }
    return "\(text)\(unit)"
}

private struct ChartLegendBar: View {
    let items: [(String, Color)]

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 72), spacing: 8, alignment: .leading)],
            alignment: .leading,
            spacing: 6
        ) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(item.1)
                        .frame(width: 12, height: 8)
                    Text(item.0)
                        .lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }
}

private struct WeekChartScroll: ViewModifier {
    var enabled: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if enabled {
            content
                .chartScrollableAxes(.horizontal)
                .chartXVisibleDomain(length: 3600 * 24 * 7 * 8)
                .background {
                    ChartHorizontalPanGate()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .allowsHitTesting(false)
                }
        } else {
            content
        }
    }
}

/// 长按成功后，只有水平位移压过垂直位移才读数。竖直拖动立刻失败，外层页面 ScrollView 不用等这层手势。
private struct TrendScrubCatcher: UIViewRepresentable {
    var onScrub: (CGPoint) -> Void
    var onEnd: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onScrub: onScrub, onEnd: onEnd)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        context.coordinator.install(on: view)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onScrub = onScrub
        context.coordinator.onEnd = onEnd
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onScrub: (CGPoint) -> Void
        var onEnd: () -> Void
        private var longPress: UILongPressGestureRecognizer?
        private var pan: TrendScrubPan?
        private var pressOrigin: CGPoint = .zero
        private var pressRecognized = false
        private var scrubbing = false
        private var handedToScroll = false

        init(onScrub: @escaping (CGPoint) -> Void, onEnd: @escaping () -> Void) {
            self.onScrub = onScrub
            self.onEnd = onEnd
        }

        func install(on view: UIView) {
            guard longPress == nil, pan == nil else { return }
            let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            longPress.minimumPressDuration = 0.35
            longPress.cancelsTouchesInView = false
            longPress.delaysTouchesBegan = false
            longPress.delaysTouchesEnded = false
            longPress.delegate = self

            let pan = TrendScrubPan(target: self, action: #selector(handlePan(_:)))
            pan.cancelsTouchesInView = false
            pan.delaysTouchesBegan = false
            pan.delaysTouchesEnded = false
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            pan.onTouchBegan = { [weak self] in
                self?.pressRecognized = false
                self?.scrubbing = false
                self?.handedToScroll = false
            }
            pan.onVerticalReject = { [weak self] in
                guard let self, !self.scrubbing else { return }
                self.handedToScroll = true
            }

            view.addGestureRecognizer(longPress)
            view.addGestureRecognizer(pan)
            self.longPress = longPress
            self.pan = pan
        }

        @objc func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            switch gesture.state {
            case .began:
                pressOrigin = gesture.location(in: gesture.view)
                pressRecognized = true
                scrubbing = false
            case .changed:
                guard !handedToScroll, let view = gesture.view else { return }
                let location = gesture.location(in: view)
                if !scrubbing {
                    let dx = location.x - pressOrigin.x
                    let dy = location.y - pressOrigin.y
                    guard abs(dx) > abs(dy) else { return }
                    scrubbing = true
                }
                onScrub(location)
            case .ended, .cancelled, .failed:
                finishPress()
            default:
                break
            }
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard gesture.state == .ended || gesture.state == .cancelled || gesture.state == .failed else { return }
            // 竖直拖动失败时长按通常还没识别，不要写 guideDate，免得把页面滚动打断。
            guard pressRecognized || scrubbing else { return }
            finishPress()
        }

        private func finishPress() {
            let shouldClear = pressRecognized || scrubbing
            pressRecognized = false
            scrubbing = false
            guard shouldClear else { return }
            onEnd()
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan, gestureRecognizer === pan else { return true }
            if verticalDragDominates(pan) {
                if !scrubbing { handedToScroll = true }
                return false
            }
            let armed = longPress?.state == .began || longPress?.state == .changed
            return armed && !handedToScroll
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            if gestureRecognizer === longPress || otherGestureRecognizer === longPress {
                return true
            }
            return false
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // 长按和竖直拖动都不拦住页面滚动。只有长按后的横向读数才需要先过这层。
            guard let pan, gestureRecognizer === pan else { return false }
            if verticalDragDominates(pan) { return false }
            let armed = longPress?.state == .began || longPress?.state == .changed
            return armed
        }
    }
}

private final class TrendScrubPan: UIPanGestureRecognizer {
    var onTouchBegan: (() -> Void)?
    var onVerticalReject: (() -> Void)?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouchBegan?()
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard state == .possible, let view else { return }
        let translation = translation(in: view)
        guard hypot(translation.x, translation.y) >= 6 else { return }
        guard verticalDragDominates(self) else { return }
        onVerticalReject?()
        state = .failed
    }
}

/// 只改图表内部那层横向 UIScrollView 的 pan，不碰外层页面 ScrollView。
private struct ChartHorizontalPanGate: UIViewRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> GateView {
        let view = GateView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: GateView, context: Context) {
        uiView.coordinator = context.coordinator
        context.coordinator.install(from: uiView)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: GateView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    final class GateView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            coordinator?.install(from: self)
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            coordinator?.install(from: self)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private weak var scrollView: UIScrollView?
        private weak var originalDelegate: UIGestureRecognizerDelegate?
        private var retryScheduled = false
        private var retries = 0

        func install(from view: UIView) {
            if let scrollView,
               scrollView.superview != nil,
               scrollView.panGestureRecognizer.delegate === self {
                return
            }
            if let scroll = findChartScroll(from: view) {
                bind(scroll)
                retries = 0
                return
            }
            guard view.window != nil, !retryScheduled, retries < 6 else { return }
            retries += 1
            retryScheduled = true
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view else { return }
                self.retryScheduled = false
                self.install(from: view)
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if let pan = gestureRecognizer as? UIPanGestureRecognizer, verticalDragDominates(pan) {
                return false
            }
            return originalDelegate?.gestureRecognizerShouldBegin?(gestureRecognizer) ?? true
        }

        override func responds(to aSelector: Selector!) -> Bool {
            if super.responds(to: aSelector) { return true }
            return originalDelegate?.responds(to: aSelector) ?? false
        }

        override func forwardingTarget(for aSelector: Selector!) -> Any? {
            if let originalDelegate, originalDelegate.responds(to: aSelector) {
                return originalDelegate
            }
            return super.forwardingTarget(for: aSelector)
        }

        private func bind(_ scroll: UIScrollView) {
            let pan = scroll.panGestureRecognizer
            if pan.delegate !== self {
                if let existing = pan.delegate, existing !== self {
                    originalDelegate = existing
                }
                pan.delegate = self
            }
            scrollView = scroll
        }

        deinit {
            guard let scrollView, scrollView.panGestureRecognizer.delegate === self else { return }
            scrollView.panGestureRecognizer.delegate = originalDelegate
        }

        private func findChartScroll(from view: UIView) -> UIScrollView? {
            var node: UIView? = view.superview
            while let current = node {
                if let scroll = current as? UIScrollView {
                    // 走到祖先滚动视图时，只有图表自己的横滑层可以改。页面 ScrollView 在这里停住。
                    return isHorizontalChartScroll(scroll) ? scroll : nil
                }
                if let found = overlappingHorizontalScroll(in: current, anchor: view) {
                    return found
                }
                node = current.superview
            }
            return nil
        }

        private func overlappingHorizontalScroll(in root: UIView, anchor: UIView) -> UIScrollView? {
            let anchorFrame = anchor.convert(anchor.bounds, to: nil)
            guard anchorFrame.width > 1, anchorFrame.height > 1 else { return nil }
            var queue = root.subviews
            while !queue.isEmpty {
                let node = queue.removeFirst()
                if node === anchor { continue }
                if let scroll = node as? UIScrollView, isHorizontalChartScroll(scroll) {
                    let frame = scroll.convert(scroll.bounds, to: nil)
                    if frame.intersects(anchorFrame) {
                        return scroll
                    }
                }
                queue.append(contentsOf: node.subviews)
            }
            return nil
        }
    }
}

private func verticalDragDominates(_ pan: UIPanGestureRecognizer) -> Bool {
    let velocity = pan.velocity(in: pan.view)
    if hypot(velocity.x, velocity.y) > 10 {
        return abs(velocity.y) > abs(velocity.x)
    }
    let translation = pan.translation(in: pan.view)
    return abs(translation.y) > abs(translation.x) && hypot(translation.x, translation.y) > 1
}

private func isHorizontalChartScroll(_ scroll: UIScrollView) -> Bool {
    let width = scroll.bounds.width
    let height = scroll.bounds.height
    guard width > 40, height > 40 else { return false }
    let extraWidth = scroll.contentSize.width - width
    let extraHeight = scroll.contentSize.height - height
    return extraWidth > 8 && extraHeight < 48
}

private struct BestsSection: View, Equatable {
    let bests: [PersonalBest]

    static func == (lhs: BestsSection, rhs: BestsSection) -> Bool {
        guard lhs.bests.count == rhs.bests.count else { return false }
        return zip(lhs.bests, rhs.bests).allSatisfy { left, right in
            left.exercise == right.exercise
                && left.category == right.category
                && left.sessions == right.sessions
                && left.lastDate == right.lastDate
                && left.maxWeight == right.maxWeight
                && left.best1RM == right.best1RM
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("个人最佳")
                .font(.headline)
            Text("全部时间")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.bottom, 6)
            if bests.isEmpty {
                Text("还没有训练记录")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(Array(bests.prefix(20).enumerated()), id: \.element.exercise) { index, best in
                    VStack(spacing: 0) {
                        if index > 0 {
                            Divider()
                        }
                        HStack(spacing: 10) {
                            Circle()
                                .fill(AppConstants.categoryColors[best.category] ?? Color(.systemGray))
                                .frame(width: 8, height: 8)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(best.exercise).font(.subheadline.weight(.semibold))
                                Text("\(best.category) · \(best.sessions) 次 · 最近 \(best.lastDate)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("最大 \(formatWeight(best.maxWeight))kg")
                                    .font(.subheadline)
                                Text("1RM \(formatWeight((best.best1RM * 10).rounded() / 10))kg")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 10)
                    }
                }
            }
        }
    }
}
