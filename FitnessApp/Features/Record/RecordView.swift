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
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    dateBar
                    if loadError != nil {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("训练记录没有加载出来")
                            Button("重试", action: AppHaptics.action(reload))
                        }
                        .notebookCard(emphasized: true)
                    } else if let session {
                        sessionList(session)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .background(Color(.systemGroupedBackground))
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
                    AppHaptics.lightTap()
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

    private func sessionList(_ session: DaySession) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if !session.hasActivePlan {
                Text("还没有当前计划")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            } else if session.plannedCards.isEmpty {
                Text("计划休息日")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            } else if let name = session.planName, !name.isEmpty {
                Text("今日计划 · \(name)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            ForEach(session.plannedCards) { card in
                exerciseCard(card, planned: true)
            }
            if !extraCards.isEmpty {
                Text("计划外")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(extraCards) { card in
                    exerciseCard(card, planned: false)
                }
            }
            Button { showAdd = true } label: {
                Text("加动作")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 8)
                    .background {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(.tertiarySystemFill))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                    }
            }
            .buttonStyle(.appPlain)
        }
    }

    private var dateBar: some View {
        HStack(spacing: 0) {
            Button {
                selectedDate = Calendar.current.date(byAdding: .day, value: -1, to: selectedDate)!
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.appPlain)
            .accessibilityLabel("前一天")
            Button { showCalendar = true } label: {
                Text(dateISO)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.appPlain)
            Button {
                selectedDate = Calendar.current.date(byAdding: .day, value: 1, to: selectedDate)!
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.appPlain)
            .accessibilityLabel("后一天")
            Button("今天") { selectedDate = Date() }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.appPlain)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color(.tertiarySystemFill)))
    }

    private func exerciseCard(_ card: SessionCard, planned: Bool) -> some View {
        let open = expanded == card.exercise
        return VStack(alignment: .leading, spacing: 0) {
            NoteSwipeRow(title: "删除今天") {
                confirmDelete = card.exercise
            } content: {
                Button {
                    toggle(card)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(card.exercise)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            if !card.category.isEmpty {
                                Text(card.category)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background((AppConstants.categoryColors[card.category] ?? Color.gray).opacity(0.18))
                                    .clipShape(Capsule())
                            }
                            Spacer(minLength: 0)
                            Image(systemName: open ? "chevron.up" : "chevron.down")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.tertiary)
                        }
                        Text(cardMeta(card, planned: planned))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 14)
                    .padding(.bottom, open ? 10 : 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.appPlain)
            }
            if open {
                VStack(alignment: .leading, spacing: 10) {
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
                    setLines(card, planned: planned)
                    inputArea(card)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { exerciseCardChrome(open: open) }
    }

    private func exerciseCardChrome(open: Bool) -> some View {
        let fill = open
            ? Color(.secondarySystemGroupedBackground)
            : Color(.tertiarySystemGroupedBackground)
        let stroke = Color.primary.opacity(open ? 0.16 : 0.08)
        return RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(fill)
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(stroke, lineWidth: 1)
            }
    }

    @ViewBuilder
    private func setLines(_ card: SessionCard, planned: Bool) -> some View {
        let indexed = card.sets.enumerated().map { (index: $0.offset, set: $0.element) }
        let warmups = indexed.filter { $0.set.isWarmup }
        let working = indexed.filter { !$0.set.isWarmup }
        ForEach(warmups, id: \.index) { item in
            dottedSet(
                text: loggedSetLine(item.set, bodyweight: card.isBodyweight),
                tone: .warmup,
                onDelete: { deleteSet(card.exercise, at: item.index) }
            )
        }
        if planned, let plan = card.plan {
            ForEach(0..<plan.sets, id: \.self) { slot in
                if slot < working.count {
                    dottedSet(
                        text: loggedSetLine(working[slot].set, bodyweight: card.isBodyweight),
                        tone: .working,
                        onDelete: { deleteSet(card.exercise, at: working[slot].index) }
                    )
                } else {
                    dottedSet(text: "第 \(slot + 1) 组", tone: .empty, onDelete: nil)
                }
            }
            ForEach(Array(working.dropFirst(plan.sets)), id: \.index) { item in
                dottedSet(
                    text: "加组  " + loggedSetLine(item.set, bodyweight: card.isBodyweight),
                    tone: .working,
                    onDelete: { deleteSet(card.exercise, at: item.index) }
                )
            }
        } else {
            ForEach(working, id: \.index) { item in
                dottedSet(
                    text: loggedSetLine(item.set, bodyweight: card.isBodyweight),
                    tone: .working,
                    onDelete: { deleteSet(card.exercise, at: item.index) }
                )
            }
        }
    }

    private func dottedSet(text: String, tone: SetDotTone, onDelete: (() -> Void)?) -> some View {
        let row = HStack(spacing: 8) {
            Circle()
                .fill(tone.dot)
                .frame(width: 8, height: 8)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(tone.text)
            Spacer(minLength: 0)
        }
        return Group {
            if let onDelete {
                NoteSwipeRow(title: "删除", action: onDelete) { row }
            } else {
                row
            }
        }
    }

    private func inputArea(_ card: SessionCard) -> some View {
        let draft = draftBinding(card.exercise)
        return VStack(alignment: .leading, spacing: 10) {
            NoteLabeledRow(label: card.isBodyweight ? "附加重量" : "重量") {
                HStack(spacing: 6) {
                    Button("−") { stepWeight(card, by: -1) }
                        .buttonStyle(.appPlain)
                    TextField("kg", text: draft.weight)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(minWidth: 56)
                    Text("kg")
                        .foregroundStyle(.secondary)
                    Button("+") { stepWeight(card, by: 1) }
                        .buttonStyle(.appPlain)
                }
                .noteValueChip()
            }
            if card.isBodyweight {
                let weight = Double(draft.wrappedValue.weight) ?? 0
                Text("负荷 \(formatWeight(effectiveLoad(weight: weight, ratio: card.bwRatio, bodyWeight: session?.bodyWeight)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            NoteLabeledRow(label: "次数") {
                HStack(spacing: 6) {
                    TextField("次", text: draft.reps)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(minWidth: 40)
                        .noteValueChip()
                    ForEach([5, 6, 8, 10, 12], id: \.self) { value in
                        quickPickButton(
                            title: "\(value)",
                            selected: Int(draft.wrappedValue.reps) == value
                        ) {
                            draft.wrappedValue.reps = String(value)
                        }
                    }
                }
            }
            NoteLabeledRow(label: "记几组") {
                HStack(spacing: 6) {
                    TextField("1", text: draft.count)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(minWidth: 40)
                        .noteValueChip()
                    ForEach([4, 5], id: \.self) { value in
                        quickPickButton(
                            title: "\(value)",
                            selected: Int(draft.wrappedValue.count) == value
                        ) {
                            draft.wrappedValue.count = String(value)
                        }
                    }
                }
            }
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("RIR")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("离力竭还剩几下")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 8)
                HStack(spacing: 6) {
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
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(selected ? Color.accentColor.opacity(0.22) : Color(.tertiarySystemFill))
                        )
                        .buttonStyle(.appPlain)
                    }
                }
            }
            HStack(spacing: 8) {
                Button {
                    log(card, asWarmup: true)
                } label: {
                    Text("热身")
                        .noteCapsule(selected: draft.wrappedValue.warmup, expands: true)
                }
                .buttonStyle(.appPlain)
                .frame(maxWidth: .infinity)
                Button {
                    log(card, asWarmup: false)
                } label: {
                    Text("记一组")
                        .noteCapsule(prominent: true, expands: true)
                }
                .buttonStyle(.appPlain)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func quickPickButton(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.22) : Color(.tertiarySystemFill))
            )
            .buttonStyle(.appPlain)
    }

    private func cardMeta(_ card: SessionCard, planned: Bool) -> String {
        var parts: [String] = []
        if planned, let plannedSets = card.plan?.sets {
            parts.append("\(card.workingCount)/\(plannedSets) 组")
        } else {
            parts.append("\(card.workingCount) 组工作")
        }
        if let suggestion = card.advice?.suggestionLabel, !suggestion.isEmpty {
            parts.append("建议 \(suggestion)")
        }
        return parts.joined(separator: " · ")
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

    private func log(_ card: SessionCard, asWarmup: Bool) {
        let draft = drafts[card.exercise] ?? SetDraft()
        guard let reps = Int(draft.reps), reps > 0 else {
            present("提示", "请输入有效次数")
            return
        }
        let weight = Double(draft.weight.trimmingCharacters(in: .whitespaces)) ?? 0
        let count = asWarmup ? 1 : max(1, Int(draft.count) ?? 1)
        let sets = (0..<count).map { _ in
            SetEntry(reps: reps, weight: weight, isWarmup: asWarmup, rir: draft.rir)
        }
        do {
            let result = try model.training.append(on: dateISO, exercise: card.exercise, sets: sets)
            drafts[card.exercise]?.count = "1"
            drafts[card.exercise]?.warmup = false
            startRest()
            model.didChange(.training, message: asWarmup ? "已记下热身组" : "已记下 \(card.exercise)")
            if !asWarmup && !result.personalRecords.isEmpty {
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

private enum SetDotTone {
    case working
    case warmup
    case empty

    var dot: Color {
        switch self {
        case .working:
            return Color.accentColor
        case .warmup:
            return Color.primary.opacity(0.28)
        case .empty:
            return Color.primary.opacity(0.16)
        }
    }

    var text: Color {
        switch self {
        case .working:
            return Color.primary
        case .warmup:
            return Color.secondary
        case .empty:
            return Color(uiColor: .tertiaryLabel)
        }
    }
}
