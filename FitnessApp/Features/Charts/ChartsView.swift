import Charts
import GymBoyCore
import SwiftUI

struct ChartsView: View {
    private enum ChartKind: String, CaseIterable, Identifiable {
        case trend = "单动作进步趋势"
        case weekly = "每周训练容量"
        case distribution = "训练部位分布"
        case adherence = "计划完成情况"
        case body = "体重 / BMI 变化"
        var id: String { rawValue }
    }

    @EnvironmentObject private var model: AppModel

    @State private var kind: ChartKind = .trend
    @State private var exercise = ""
    @State private var exercises: [String] = []
    @State private var metric: Metric = .maxWeight
    @State private var rangeLabel = "最近90天"
    @State private var bests: [PersonalBest] = []
    @State private var trendDates: [Date] = []
    @State private var trendValues: [Double] = []
    @State private var trendFitted: [Double] = []
    @State private var trendPerWeek: Double?
    @State private var weeklyWeeks: [Date] = []
    @State private var weeklySeries: [String: [Double]] = [:]
    @State private var distribution: [(String, Int)] = []
    @State private var adherence: [WeekAdherence] = []
    @State private var adherenceName = ""
    @State private var bodyPoints: [(Date, Double, Double?)] = []
    @State private var tip = ""
    @State private var guideDate: Date?
    @State private var selectedTrendIndex: Int?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    controls
                    chartArea
                    if !tip.isEmpty {
                        Text(tip)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    bestsList
                }
                .padding()
            }
            .navigationTitle("图表分析")
            .onAppear(perform: reload)
            .onChange(of: model.refreshToken) { _, _ in reload() }
            .onChange(of: kind) { _, _ in draw() }
            .onChange(of: exercise) { _, _ in draw() }
            .onChange(of: metric) { _, _ in draw() }
            .onChange(of: rangeLabel) { _, _ in draw() }
        }
    }

    private var controls: some View {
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
            Picker("时间范围", selection: $rangeLabel) {
                ForEach(AppConstants.rangeOptions.map(\.0), id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.segmented)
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
        return Chart {
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                LineMark(
                    x: .value("日期", point.0),
                    y: .value(metricLabel, point.1),
                    series: .value("系列", "实测")
                )
                .foregroundStyle(by: .value("系列", "实测"))
                .symbol(Circle())
                .symbolSize(36)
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
        let bars: [(id: Int, week: Date, value: Double, category: String)] = {
            var rows: [(id: Int, week: Date, value: Double, category: String)] = []
            var id = 0
            for category in weeklySeries.keys.sorted() {
                let values = weeklySeries[category] ?? []
                for (i, value) in values.enumerated() where i < weeklyWeeks.count {
                    rows.append((id, weeklyWeeks[i], value, category))
                    id += 1
                }
            }
            return rows
        }()
        return Chart(bars, id: \.id) { bar in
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

    private var bestsList: some View {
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

    private func reload() {
        exercises = (try? model.database.exercisesWithRecords()) ?? []
        if exercise.isEmpty || !exercises.contains(exercise) {
            exercise = exercises.first ?? ""
        }
        let all = (try? model.database.getRecords()) ?? []
        bests = personalBests(all)
        draw()
    }

    private func filteredRecords(exerciseOnly: Bool) -> [Record] {
        let days = AppConstants.rangeOptions.first { $0.0 == rangeLabel }?.1
        var start: String?
        if let days {
            let d = Calendar.current.date(byAdding: .day, value: -days, to: Date())!
            start = DateISO.string(d)
        }
        let name = exerciseOnly ? exercise.nilIfEmpty : nil
        return (try? model.database.getRecords(exercise: name, start: start, end: nil)) ?? []
    }

    private func draw() {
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
                trendPerWeek = trend.perWeek
                tip = "趋势约 \(trend.perWeek >= 0 ? "+" : "")\(formatWeight((trend.perWeek * 10).rounded() / 10)) \(metric.unit)/周"
            } else {
                trendFitted = []
                trendPerWeek = nil
            }
            if series.values.isEmpty {
                tip = "该时间范围内没有数据"
            }

        case .weekly:
            let records = filteredRecords(exerciseOnly: false)
            let result = weeklyVolume(records: records)
            weeklyWeeks = result.weeks
            weeklySeries = result.series
            tip = result.weeks.isEmpty ? "该时间范围内没有数据" : "按部位堆叠的每周训练容量"

        case .distribution:
            distribution = setsByCategory(filteredRecords(exerciseOnly: false))
            tip = distribution.isEmpty ? "该时间范围内没有数据" : "按组数统计的训练部位分布"

        case .adherence:
            if let result = try? activePlanAdherence(db: model.database) {
                adherenceName = result.0
                let days = AppConstants.rangeOptions.first { $0.0 == rangeLabel }?.1
                if let days {
                    let since = Calendar.current.date(byAdding: .day, value: -days, to: Date())!
                    adherence = result.1.filter { $0.week >= weekStart(since) }
                } else {
                    adherence = result.1
                }
                tip = "当前计划「\(adherenceName)」完成情况"
            } else {
                adherence = []
                tip = "没有当前计划或训练记录"
            }

        case .body:
            let height = try? model.database.getHeight()
            let weights = (try? model.database.listBodyWeights()) ?? []
            let days = AppConstants.rangeOptions.first { $0.0 == rangeLabel }?.1
            let filtered = weights.filter { day, _ in
                guard let days, let d = DateISO.parse(day) else { return true }
                let since = Calendar.current.date(byAdding: .day, value: -days, to: Date())!
                return d >= since
            }
            bodyPoints = filtered.compactMap { day, weight in
                guard let d = DateISO.parse(day) else { return nil }
                let b = height.map { bmi(weightKg: weight, heightCm: $0) }
                return (d, weight, b)
            }
            tip = bodyPoints.isEmpty ? "没有体重数据" : (height == nil ? "未设置身高，仅显示体重" : "蓝线体重，橙线 BMI")
        }
    }
}
