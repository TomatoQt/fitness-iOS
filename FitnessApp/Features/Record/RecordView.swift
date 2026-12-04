import Combine
import GymBoyCore
import SwiftUI
import UIKit

struct RecordView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("gymboy.restSeconds") private var restSeconds = defaultRestSeconds

    @State private var selectedDate = Date()
    @State private var showCalendar = false
    @State private var session: DaySession?
    @State private var loadError: String?
    @State private var expanded: String?
    @State private var preferredExpand: String?
    @State private var staged: [SessionCard] = []
    @State private var drafts: [String: SetDraft] = [:]
    @State private var showAdd = false
    @State private var restVisible = false
    @State private var restRemaining = 0
    @State private var restEnded = false
    @State private var plateRequest: PlateRequest?
    @State private var confirmDelete: String?
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false
    @State private var prHits: [PRHit] = []
    @State private var showPR = false

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private var dateISO: String { DateISO.string(selectedDate) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    dateBar
                }
                if loadError != nil {
                    Section {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("训练记录没有加载出来")
                            Button("重试", action: reload)
                        }
                    }
                } else if let session {
                    if !session.hasActivePlan {
                        Section {
                            Text("还没有当前计划")
                                .foregroundStyle(.secondary)
                        }
                    } else if session.plannedCards.isEmpty {
                        Section {
                            Text("计划休息日")
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(session.plannedCards) { card in
                        cardSection(card, planned: true)
                    }
                    if !extraCards.isEmpty {
                        Section {
                            Text("计划外")
                                .font(.headline)
                        }
                        ForEach(extraCards) { card in
                            cardSection(card, planned: false)
                        }
                    }
                    Section {
                        Button("加动作") { showAdd = true }
                    }
                }
            }
            .navigationTitle("记录")
            .scrollDismissesKeyboard(.immediately)
            .safeAreaInset(edge: .bottom) {
                if restVisible {
                    RestTimerBar(remaining: restRemaining, onAdjust: adjustRest, onSkip: {
                        restVisible = false
                    })
                }
            }
            .sheet(isPresented: $showCalendar) {
                CalendarSheet(
                    selectedDate: $selectedDate,
                    marks: model.calendarMarks(
                        from: Calendar.current.date(byAdding: .month, value: -2, to: selectedDate)!,
                        to: Calendar.current.date(byAdding: .month, value: 2, to: selectedDate)!
                    )
                )
                .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showAdd) {
                AddExerciseSheet(profiles: session?.profiles ?? []) { name in
                    addExercise(name)
                }
            }
            .sheet(item: $plateRequest) { request in
                PlateCalculatorSheet(initial: request.weight) { updated in
                    drafts[request.exercise]?.weight = formatWeight(updated)
                }
            }
            .alert(alertTitle, isPresented: $showAlert) {
                Button("好", role: .cancel) {}
            } message: {
                Text(alertMessage)
            }
            .alert("破纪录", isPresented: $showPR) {
                Button("好", role: .cancel) {}
            } message: {
                Text(prHits.map {
                    "\($0.label)：\(formatWeight($0.value))\($0.unit)（此前 \(formatWeight($0.previous))\($0.unit)）"
                }.joined(separator: "\n"))
            }
            .confirmationDialog(
                confirmDelete.map { "删除〔\($0)〕今天的全部分组？" } ?? "",
                isPresented: Binding(
                    get: { confirmDelete != nil },
                    set: { if !$0 { confirmDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("删除", role: .destructive) {
                    if let name = confirmDelete { deleteToday(name) }
                }
                Button("取消", role: .cancel) {}
            }
            .onAppear(perform: reload)
            .onChange(of: selectedDate) { _, _ in
                if preferredExpand == nil { expanded = nil }
                staged = []
                reload()
            }
            .onChange(of: model.trainingRevision) { _, _ in reload() }
            .onChange(of: model.exerciseRevision) { _, _ in reload() }
            .onChange(of: model.planRevision) { _, _ in reload() }
            .onChange(of: model.bodyRevision) { _, _ in reload() }
            .onChange(of: model.pendingRecordFocus) { _, focus in
                guard let focus else { return }
                preferredExpand = focus.exercise
                model.pendingRecordFocus = nil
                if DateISO.string(selectedDate) == focus.date {
                    expanded = focus.exercise
                    if let card = allCards.first(where: { $0.exercise == focus.exercise }) {
                        seed(card)
                    }
                } else if let date = DateISO.parse(focus.date) {
                    selectedDate = date
                }
            }
            .onReceive(timer) { _ in tickRest() }
        }
    }

    private var extraCards: [SessionCard] {
        let logged = Set((session?.extraCards ?? []).map(\.exercise))
        return (session?.extraCards ?? []) + staged.filter { !logged.contains($0.exercise) }
    }

    private var allCards: [SessionCard] {
        (session?.plannedCards ?? []) + extraCards
    }

    private var dateBar: some View {
        HStack(spacing: 0) {
            Button {
                selectedDate = Calendar.current.date(byAdding: .day, value: -1, to: selectedDate)!
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("前一天")
            Button { showCalendar = true } label: {
                Text(dateISO)
                    .font(.headline.monospacedDigit())
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            Button {
                selectedDate = Calendar.current.date(byAdding: .day, value: 1, to: selectedDate)!
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("后一天")
            Button("今天") { selectedDate = Date() }
                .font(.subheadline.weight(.semibold))
        }
    }

    private func cardSection(_ card: SessionCard, planned: Bool) -> some View {
        let open = expanded == card.exercise
        return Section {
            Button {
                toggle(card)
            } label: {
                Text(collapsedText(card, planned: planned))
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .swipeActions {
                Button("删除今天", role: .destructive) { confirmDelete = card.exercise }
            }
            if open {
                if let plan = card.plan {
                    Text(sessionTargetLine(plan))
                        .font(.subheadline)
                }
                Text(lastPerformanceLine(date: card.lastDate, summary: card.lastSummary))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let advice = card.advice {
                    Text(advice.detailLine)
                        .font(.subheadline.weight(.medium))
                }
                let indexed = card.sets.enumerated().map { (index: $0.offset, set: $0.element) }
                let warmups = indexed.filter { $0.set.isWarmup }
                let working = indexed.filter { !$0.set.isWarmup }
                ForEach(warmups, id: \.index) { item in
                    setRow(item.set, card: card, index: item.index, extra: false)
                        .foregroundStyle(.secondary)
                }
                if planned, let plan = card.plan {
                    ForEach(0..<plan.sets, id: \.self) { slot in
                        if slot < working.count {
                            setRow(working[slot].set, card: card, index: working[slot].index, extra: false)
                        } else {
                            Text("第 \(slot + 1) 组")
                                .foregroundStyle(.tertiary)
                        }
                    }
                    ForEach(Array(working.dropFirst(plan.sets)), id: \.index) { item in
                        setRow(item.set, card: card, index: item.index, extra: true)
                    }
                } else {
                    ForEach(working, id: \.index) { item in
                        setRow(item.set, card: card, index: item.index, extra: false)
                    }
                }
                inputArea(card)
            }
        }
    }

    private func setRow(_ set: SetEntry, card: SessionCard, index: Int, extra: Bool) -> some View {
        HStack {
            if extra {
                Text("加组")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Text(loggedSetLine(set, bodyweight: card.isBodyweight))
        }
        .swipeActions {
            Button("删除", role: .destructive) { deleteSet(card.exercise, at: index) }
        }
    }

    private func inputArea(_ card: SessionCard) -> some View {
        let draft = draftBinding(card.exercise)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(card.isBodyweight ? "附加重量" : "重量")
                Button("-") { stepWeight(card, by: -1) }
                    .buttonStyle(.bordered)
                TextField("kg", text: draft.weight)
                    .keyboardType(.numbersAndPunctuation)
                    .textFieldStyle(.roundedBorder)
                Button("+") { stepWeight(card, by: 1) }
                    .buttonStyle(.bordered)
                if card.isBodyweight {
                    let weight = Double(draft.wrappedValue.weight) ?? 0
                    Text("负荷 \(formatWeight(effectiveLoad(weight: weight, ratio: card.bwRatio, bodyWeight: session?.bodyWeight)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            HStack {
                Text("次数")
                TextField("次", text: draft.reps)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 72)
            }
            HStack {
                Text("记几组")
                TextField("1", text: draft.count)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 72)
            }
            HStack {
                Text("RIR")
                ForEach([nil] + (0...5).map(Optional.init), id: \.self) { value in
                    let selected = draft.wrappedValue.rir == value
                    Button(value.map(String.init) ?? "空") {
                        if draft.wrappedValue.rir == value {
                            draft.wrappedValue.rir = nil
                        } else {
                            draft.wrappedValue.rir = value
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(selected ? Color.accentColor.opacity(0.2) : Color(.tertiarySystemFill))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .buttonStyle(.plain)
                }
            }
            Toggle("热身", isOn: draft.warmup)
            HStack {
                Button("记一组") { log(card) }
                    .buttonStyle(.borderedProminent)
                if !card.isBodyweight {
                    Button("配片") {
                        let weight = Double(draft.wrappedValue.weight) ?? 0
                        plateRequest = PlateRequest(exercise: card.exercise, weight: weight)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func collapsedText(_ card: SessionCard, planned: Bool) -> String {
        collapsedCardLine(
            name: card.exercise,
            workingSets: card.workingCount,
            plannedSets: planned ? card.plan?.sets : nil,
            suggestion: card.advice?.suggestionLabel
        )
    }

    private func toggle(_ card: SessionCard) {
        if expanded == card.exercise {
            expanded = nil
        } else {
            expanded = card.exercise
            seed(card)
        }
    }

    private func seed(_ card: SessionCard) {
        guard drafts[card.exercise] == nil else { return }
        if let advice = card.advice {
            drafts[card.exercise] = SetDraft(weight: formatWeight(advice.weight), reps: String(advice.reps))
        } else if let weight = card.lastWeight, let reps = card.lastReps {
            drafts[card.exercise] = SetDraft(weight: formatWeight(weight), reps: String(reps))
        } else if let plan = card.plan {
            drafts[card.exercise] = SetDraft(
                weight: plan.weight.map(formatWeight) ?? "",
                reps: String(plan.repsMin)
            )
        } else {
            drafts[card.exercise] = SetDraft(weight: "", reps: "8")
        }
    }

    private func draftBinding(_ name: String) -> Binding<SetDraft> {
        Binding(
            get: { drafts[name] ?? SetDraft() },
            set: { drafts[name] = $0 }
        )
    }

    private func stepWeight(_ card: SessionCard, by direction: Int) {
        let current = Double(drafts[card.exercise]?.weight ?? "") ?? 0
        let next = current + card.incrementKg * Double(direction)
        drafts[card.exercise]?.weight = formatWeight(next)
    }

    private func log(_ card: SessionCard) {
        let draft = drafts[card.exercise] ?? SetDraft()
        guard let reps = Int(draft.reps), reps > 0 else {
            present("提示", "请输入有效次数")
            return
        }
        let weight = Double(draft.weight.trimmingCharacters(in: .whitespaces)) ?? 0
        let count = max(1, Int(draft.count) ?? 1)
        let sets = (0..<count).map { _ in
            SetEntry(reps: reps, weight: weight, isWarmup: draft.warmup, rir: draft.rir)
        }
        do {
            let result = try model.training.append(on: dateISO, exercise: card.exercise, sets: sets)
            drafts[card.exercise]?.count = "1"
            drafts[card.exercise]?.warmup = false
            startRest()
            model.didChange(.training, message: "已记下 \(card.exercise)")
            if draft.warmup == false && !result.personalRecords.isEmpty {
                prHits = result.personalRecords
                showPR = true
            }
            reload()
        } catch {
            present("无法记下", error.localizedDescription)
        }
    }

    private func deleteSet(_ exercise: String, at index: Int) {
        do {
            try model.training.removeSet(on: dateISO, exercise: exercise, at: index)
            model.didChange(.training, message: "已删除一组")
            reload()
        } catch {
            present("删除失败", error.localizedDescription)
        }
    }

    private func deleteToday(_ exercise: String) {
        do {
            try model.training.deleteDay(on: dateISO, exercise: exercise)
            staged.removeAll { $0.exercise == exercise }
            model.didChange(.training, message: "已删除今天的分组")
            reload()
        } catch {
            present("删除失败", error.localizedDescription)
        }
        confirmDelete = nil
    }

    private func addExercise(_ name: String) {
        if allCards.contains(where: { $0.exercise == name }) {
            expanded = name
            if let card = allCards.first(where: { $0.exercise == name }) { seed(card) }
            return
        }
        do {
            let card = try model.training.preview(exercise: name, on: dateISO)
            staged.append(card)
            expanded = name
            seed(card)
        } catch {
            present("无法添加", error.localizedDescription)
        }
    }

    private func startRest() {
        restRemaining = clampedRestSeconds(restSeconds)
        restVisible = true
        restEnded = false
    }

    private func adjustRest(_ delta: Int) {
        let next = clampedRestSeconds(restRemaining + delta)
        restRemaining = next
        restSeconds = next
        if next > 0 { restEnded = false }
    }

    private func tickRest() {
        guard restVisible, restRemaining > 0 else { return }
        restRemaining -= 1
        if restRemaining == 0 && !restEnded {
            restEnded = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    private func reload() {
        do {
            let loaded = try model.training.loadDay(dateISO)
            session = loaded
            loadError = nil
            let names = Set(loaded.plannedCards.map(\.exercise) + loaded.extraCards.map(\.exercise))
            staged.removeAll { names.contains($0.exercise) }
            let visible = names.union(staged.map(\.exercise))
            if let preferredExpand, visible.contains(preferredExpand) || loaded.profiles.contains(where: { $0.name == preferredExpand }) {
                expanded = preferredExpand
                self.preferredExpand = nil
            } else if let expanded, visible.contains(expanded) {
                self.expanded = expanded
            } else {
                expanded = loaded.plannedCards.first { card in
                    guard let plan = card.plan else { return false }
                    return card.workingCount < plan.sets
                }?.exercise
            }
            if let expanded, let card = (loaded.plannedCards + loaded.extraCards + staged).first(where: { $0.exercise == expanded }) {
                seed(card)
            }
        } catch {
            loadError = error.localizedDescription
            session = nil
        }
    }

    private func present(_ title: String, _ message: String) {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }
}

private struct PlateRequest: Identifiable {
    var exercise: String
    var weight: Double
    var id: String { exercise }
}
