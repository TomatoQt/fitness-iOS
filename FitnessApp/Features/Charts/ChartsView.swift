import Charts
import GymBoyCore
import SwiftUI

private enum ChartKind: String, CaseIterable, Identifiable {
    case trend = "单动作进步趋势"
    case weekly = "每周训练容量"
    case distribution = "训练部位分布"
    case adherence = "计划完成情况"
    case body = "体重 / BMI 变化"
    var id: String { rawValue }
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
    @State private var cachedRecords: [Record] = []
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

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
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
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color(.systemBackground))

                ScrollView {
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
                        .transaction { $0.disablesAnimations = true }
                        BestsSection(bests: bests)
                            .equatable()
                    }
                    .padding()
                }
            }
            .background(Color(.systemBackground))
            .navigationTitle("图表分析")
            .onAppear(perform: reload)
            .onChange(of: model.refreshToken) { _, _ in reload() }
            .onChange(of: kind) { _, _ in scheduleDraw() }
            .onChange(of: exercise) { _, _ in scheduleDraw() }
            .onChange(of: metric) { _, _ in scheduleDraw() }
            .onChange(of: rangeLabel) { _, _ in scheduleDraw(delayNanoseconds: 260_000_000) }
        }
    }

    private func reload() {
        drawTask?.cancel()
        exercises = (try? model.database.exercisesWithRecords()) ?? []
        if exercise.isEmpty || !exercises.contains(exercise) {
            exercise = exercises.first ?? ""
        }
        cachedRecords = (try? model.database.getRecords()) ?? []
        bests = personalBests(cachedRecords)
        cachedHeight = try? model.database.getHeight()
        cachedWeights = (try? model.database.listBodyWeights()) ?? []
        if let result = try? activePlanAdherence(db: model.database) {
            cachedAdherenceName = result.0
            cachedAdherence = result.1
        } else {
            cachedAdherenceName = nil
            cachedAdherence = []
        }
        draw()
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

    private func filteredRecords(exerciseOnly: Bool) -> [Record] {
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
            tip = bodyPoints.isEmpty ? "没有体重数据" : (cachedHeight == nil ? "未设置身高，仅显示体重" : "蓝线体重，橙线 BMI")
        }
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
                } label: {
                    Text(option)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(thumbIndex == index ? Color.primary : Color.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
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
        VStack(alignment: .leading, spacing: 10) {
            Picker("图表", selection: $kind) {
                ForEach(ChartKind.allCases) { Text($0.rawValue).tag($0) }
            }
            if kind == .trend {
                Picker("动作", selection: $exercise) {
                    ForEach(exercises, id: \.self) { Text($0).tag($0) }
                }
                Picker("指标", selection: $metric) {
                    ForEach(Metric.allCases, id: \.self) { Text($0.rawValue).tag($0) }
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
                }
            }
        }
    }

    @ViewBuilder
    private var chartArea: some View {
        Group {
            switch kind {
            case .trend:
                trendChart
            case .weekly:
                weeklyChart
            case .distribution:
                distributionChart
            case .adherence:
                adherenceChart
            case .body:
                bodyChart
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5))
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
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .gesture(trendScrubGesture(proxy: proxy, geometry: geometry))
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

    private func trendScrubGesture(proxy: ChartProxy, geometry: GeometryProxy) -> some Gesture {
        LongPressGesture(minimumDuration: 0.35)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                guard case .second(true, let drag?) = value else { return }
                updateTrendGuide(at: drag.location, proxy: proxy, geometry: geometry)
            }
            .onEnded { _ in
                guideDate = nil
                selectedTrendIndex = nil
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
        Chart(weeklyBars) { bar in
            BarMark(
                x: .value("周", bar.week),
                y: .value("容量", bar.value)
            )
            .foregroundStyle(by: .value("部位", bar.category))
        }
        .frame(height: 260)
    }

    private var distributionChart: some View {
        Chart {
            ForEach(distribution, id: \.0) { item in
                SectorMark(
                    angle: .value("组数", item.1),
                    innerRadius: .ratio(0.45)
                )
                .foregroundStyle(by: .value("部位", item.0))
            }
        }
        .frame(height: 260)
    }

    private var adherenceChart: some View {
        Chart {
            ForEach(Array(adherence.enumerated()), id: \.offset) { _, week in
                BarMark(
                    x: .value("周", week.week),
                    y: .value("完成动作", week.doneItems)
                )
                .foregroundStyle(.green)
                BarMark(
                    x: .value("周", week.week),
                    y: .value("计划动作", max(0, week.plannedItems - week.doneItems))
                )
                .foregroundStyle(.gray.opacity(0.35))
            }
        }
        .frame(height: 260)
    }

    private var bodyChart: some View {
        Chart {
            ForEach(Array(bodyPoints.enumerated()), id: \.offset) { _, point in
                LineMark(
                    x: .value("日期", point.0),
                    y: .value("体重", point.1)
                )
                .foregroundStyle(.blue)
                if let bmiValue = point.2 {
                    LineMark(
                        x: .value("日期", point.0),
                        y: .value("BMI", bmiValue)
                    )
                    .foregroundStyle(.orange)
                }
            }
        }
        .frame(height: 260)
    }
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
        VStack(alignment: .leading, spacing: 8) {
            Text("个人最佳（全部时间）").font(.headline)
            ForEach(bests.prefix(20), id: \.exercise) { best in
                HStack {
                    VStack(alignment: .leading) {
                        Text(best.exercise).font(.subheadline.weight(.semibold))
                        Text("\(best.category) · \(best.sessions) 次 · 最近 \(best.lastDate)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text("最大 \(formatWeight(best.maxWeight))kg")
                        Text("1RM \(formatWeight((best.best1RM * 10).rounded() / 10))kg")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}
