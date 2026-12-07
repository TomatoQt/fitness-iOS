import GymBoyCore
import SwiftUI
import UIKit

enum AppConstants {
    static let rangeOptions: [(String, Int?)] = [
        ("最近7天", 7),
        ("最近30天", 30),
        ("最近90天", 90),
        ("最近半年", 182),
        ("最近一年", 365),
        ("全部", nil),
    ]

    static func rangeShortLabel(_ option: String) -> String {
        switch option {
        case "最近7天": return "7天"
        case "最近30天": return "30天"
        case "最近90天": return "90天"
        case "最近半年": return "半年"
        case "最近一年": return "一年"
        case "全部": return "全部"
        default: return option
        }
    }

    static let categoryColors: [String: Color] = [
        "胸": Color(red: 0.89, green: 0.34, blue: 0.18),
        "背": Color(red: 0.18, green: 0.44, blue: 0.87),
        "腿": Color(red: 0.16, green: 0.64, blue: 0.35),
        "肩": Color(red: 0.94, green: 0.64, blue: 0.01),
        "手臂": Color(red: 0.56, green: 0.27, blue: 0.68),
        "核心": Color(red: 0.09, green: 0.64, blue: 0.72),
        "有氧": Color(red: 0.91, green: 0.24, blue: 0.55),
        "其他": Color(red: 0.50, green: 0.55, blue: 0.55),
        "肱二": Color(red: 0.42, green: 0.22, blue: 0.72),
        "肱三": Color(red: 0.72, green: 0.32, blue: 0.58),
        "股四": Color(red: 0.12, green: 0.55, blue: 0.32),
        "腘绳": Color(red: 0.10, green: 0.42, blue: 0.38),
        "臀": Color(red: 0.78, green: 0.36, blue: 0.28),
    ]
    static let metricsHelp = """
训练容量 = Σ（重量 × 次数），衡量一次训练的总工作量。

估算1RM 使用 Epley 公式：重量 × (1 + 次数 / 30)，用于比较不同次数区间下的力量水平。

趋势线为最小二乘线性拟合，“+x kg/周”表示平均每周的变化量。

自重动作（在“管理动作”中体重系数 > 0）：有效负荷 = 体重 × 系数 + 附加重量。附加重量填 0 为纯自重，负重填正数，弹力带/助力器填负数。最大重量、训练容量和估算1RM 都按有效负荷计算，体重取训练当天或之前最近一次的记录。

BMI = 体重(kg) ÷ 身高(m)²，按中国成人标准分类，肌肉量大的人会偏高，仅供参考。

训练计划：以一周为单位安排每天的动作，没有动作的日子即休息日；可保存多套计划，其中“当前计划”会显示在记录训练页和日历中。

数据备份：每天第一次启动时自动备份数据库，保留最近 \(BackupService.autoKeep) 天。完整备份会把动作、训练记录、身体数据和训练计划存成一个文件，可在其他设备上恢复。

本次建议：只看上次的工作组。重量相同、次数都到目标上沿、且已填的 RIR 都不低于 2 时，下次加重并回到次数下沿。次数都到下沿但还没到上沿时，重量不变、次数加 1。已填的 RIR 是 0 或 1 时保持原重量。加重量按动作自己的设置，默认 \(formatWeight(defaultIncrementKg))kg。

热身组不计入容量、估算1RM、个人纪录和本次建议。

RIR 是做完这一组后，觉得还能再做几次。

破纪录：记下一组工作组后，若该动作的最大重量或估算1RM刷新个人最佳，会弹出提示（不含训练容量，热身不算）。
"""
}

extension String {
    var nilIfEmpty: String? {
        let t = trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}

extension View {
    func surfaceCard() -> some View {
        padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            }
    }

    /// 记录页和图表主项用的笔记卡片。展开用和 surfaceCard 相同的底色，收起更浅，细描边。
    func notebookCard(emphasized: Bool) -> some View {
        let fill = emphasized
            ? Color(.secondarySystemGroupedBackground)
            : Color(.tertiarySystemGroupedBackground)
        let stroke = Color.primary.opacity(emphasized ? 0.16 : 0.08)
        return padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(fill)
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(stroke, lineWidth: 1)
                    }
            }
    }

    func plainListCard() -> some View {
        listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

struct FilterChipFace: View {
    let caption: String
    let value: String

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(caption)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(value.isEmpty ? "未选择" : value)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(.tertiarySystemFill))
        }
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct FilterChoice<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var id: Value { value }
}

struct FilterMenuChip<Value: Hashable>: View {
    let caption: String
    let choices: [FilterChoice<Value>]
    @Binding var selection: Value
    var emptyTitle = "未选择"
    var preferUpward = false

    @State private var isOpen = false

    private var currentTitle: String {
        choices.first { $0.value == selection }?.title ?? emptyTitle
    }

    private var drawerHeight: CGFloat {
        CGFloat(max(choices.count, 1)) * 44
    }

    var body: some View {
        Button {
            guard !choices.isEmpty else { return }
            isOpen.toggle()
        } label: {
            FilterChipFace(caption: caption, value: currentTitle)
        }
        .buttonStyle(.appPlain)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            DrawerAnchor(
                isPresented: $isOpen,
                preferredHeight: min(drawerHeight, 320),
                preferUpward: preferUpward
            ) {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(choices.enumerated()), id: \.element.id) { index, choice in
                            Button {
                                selection = choice.value
                                isOpen = false
                            } label: {
                                HStack(spacing: 8) {
                                    Text(choice.title)
                                        .font(.subheadline.weight(choice.value == selection ? .semibold : .regular))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                    if choice.value == selection {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.appPlain)
                            if index < choices.count - 1 {
                                Divider().padding(.leading, 12)
                            }
                        }
                    }
                }
                .frame(height: min(drawerHeight, 320))
            }
        }
        .accessibilityLabel("\(caption)，\(currentTitle)")
    }
}

struct DateFilterChip: View {
    let caption: String
    @Binding var date: Date
    @Binding var isActive: Bool

    @State private var isOpen = false

    private var title: String {
        isActive ? DateISO.string(date) : "不限"
    }

    var body: some View {
        Button {
            isOpen.toggle()
        } label: {
            FilterChipFace(caption: caption, value: title)
        }
        .buttonStyle(.appPlain)
        .background {
            DrawerAnchor(isPresented: $isOpen, preferredHeight: 456, hugContent: true, bottomInset: 12) {
                VStack(spacing: 8) {
                    DatePicker(caption, selection: $date, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                        .fixedSize(horizontal: false, vertical: true)
                        .onChange(of: date) { old, new in
                            guard !Calendar.current.isDate(old, inSameDayAs: new) else { return }
                            isActive = true
                        }
                    HStack(spacing: 8) {
                        Button("不限") {
                            isActive = false
                            isOpen = false
                        }
                        .buttonStyle(AppFilledButtonStyle(prominent: false))
                        Button("完成") {
                            isActive = true
                            isOpen = false
                        }
                        .buttonStyle(AppFilledButtonStyle(prominent: true))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 4)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityLabel("\(caption)，\(title)")
    }
}

private struct DrawerAnchor<Content: View>: UIViewRepresentable {
    @Binding var isPresented: Bool
    var preferredHeight: CGFloat
    var preferUpward = false
    var hugContent = false
    var bottomInset: CGFloat = 0
    @ViewBuilder var content: () -> Content

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> AnchorProbeView {
        let view = AnchorProbeView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.onLayout = { [weak coordinator = context.coordinator] in
            coordinator?.relayout()
        }
        context.coordinator.probe = view
        return view
    }

    func updateUIView(_ uiView: AnchorProbeView, context: Context) {
        context.coordinator.isPresented = $isPresented
        context.coordinator.preferredHeight = preferredHeight
        context.coordinator.preferUpward = preferUpward
        context.coordinator.hugContent = hugContent
        context.coordinator.bottomInset = bottomInset
        context.coordinator.content = AnyView(content())
        context.coordinator.sync()
    }

    static func dismantleUIView(_ uiView: AnchorProbeView, coordinator: Coordinator) {
        coordinator.removeImmediately()
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isPresented: Binding<Bool> = .constant(false)
        var preferredHeight: CGFloat = 0
        var preferUpward = false
        var hugContent = false
        var bottomInset: CGFloat = 0
        var content: AnyView = AnyView(EmptyView())
        weak var probe: AnchorProbeView?
        private var container: UIView?
        private var shell: DrawerShellView?
        private var hosting: UIHostingController<AnyView>?
        private var opensDown = true
        private var isAnimating = false
        private var isSyncing = false
        private var needsDismiss = false
        private let token = UUID()
        private var observer: NSObjectProtocol?

        override init() {
            super.init()
            observer = NotificationCenter.default.addObserver(
                forName: .filterDrawerOpened,
                object: nil,
                queue: .main
            ) { [weak self] note in
                guard let self, (note.object as? UUID) != self.token else { return }
                guard self.isPresented.wrappedValue else { return }
                self.isPresented.wrappedValue = false
            }
        }

        deinit {
            if let observer {
                NotificationCenter.default.removeObserver(observer)
            }
        }

        func sync(updateContent: Bool = true) {
            guard !isSyncing else { return }
            isSyncing = true
            defer { isSyncing = false }
            guard isPresented.wrappedValue else {
                dismissAnimated()
                return
            }
            guard let probe, let window = probe.window else { return }
            let anchor = probe.convert(probe.bounds, to: window)
            guard anchor.width > 1, anchor.height > 1 else { return }
            let created = ensureContainer(in: window)
            if updateContent || created {
                hosting?.rootView = content
            }
            position(anchor: anchor, in: window, animated: created)
            if created {
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .filterDrawerOpened, object: self.token)
                }
            }
        }

        func relayout() {
            guard !isAnimating, container != nil else { return }
            sync(updateContent: false)
        }

        @objc private func backgroundTapped() {
            isPresented.wrappedValue = false
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let clip = shell?.clip else { return true }
            let point = touch.location(in: clip)
            return !clip.bounds.contains(point)
        }

        private func ensureContainer(in window: UIWindow) -> Bool {
            if container != nil { return false }
            let container = UIView(frame: window.bounds)
            container.backgroundColor = .clear
            container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            let tap = UITapGestureRecognizer(target: self, action: #selector(backgroundTapped))
            tap.delegate = self
            container.addGestureRecognizer(tap)

            let shell = DrawerShellView()
            let host = UIHostingController(rootView: content)
            host.safeAreaRegions = []
            host.view.backgroundColor = .clear
            shell.clip.addSubview(host.view)
            shell.hostedView = host.view

            container.addSubview(shell)
            window.addSubview(container)
            self.container = container
            self.shell = shell
            self.hosting = host
            return true
        }

        private func position(anchor: CGRect, in window: UIWindow, animated: Bool) {
            guard let shell else { return }
            let insets = window.safeAreaInsets
            let below = window.bounds.height - insets.bottom - 8 - anchor.maxY
            let above = anchor.minY - insets.top - 8
            if preferUpward && above >= 88 {
                opensDown = false
            } else {
                opensDown = below >= min(preferredHeight, 160) || below >= above
            }
            let room = max(0, opensDown ? below : above)
            let wanted = hugContent ? measuredContentHeight(width: anchor.width) : preferredHeight
            let inset = hugContent ? bottomInset : 0
            let shellHeight = min(max(wanted + inset, 44), max(room, 44))
            let innerHeight = max(44, shellHeight - inset)
            let y = opensDown ? anchor.maxY : anchor.minY - shellHeight
            let target = CGRect(x: anchor.minX, y: y, width: anchor.width, height: shellHeight)
            let collapsed = CGRect(
                x: target.minX,
                y: opensDown ? target.minY : target.maxY,
                width: target.width,
                height: 0
            )
            shell.opensDown = opensDown
            shell.bottomInset = inset
            shell.contentHeight = innerHeight
            if animated {
                isAnimating = true
                UIView.performWithoutAnimation {
                    shell.frame = collapsed
                    shell.alpha = 0
                    shell.layoutIfNeeded()
                }
                // 先提交高度为 0 的起始帧，下一轮再展开，否则会和最终尺寸落在同一帧里，看起来像突然出现。
                DispatchQueue.main.async {
                    guard self.shell != nil else { return }
                    if self.needsDismiss || !self.isPresented.wrappedValue {
                        self.isAnimating = false
                        self.needsDismiss = false
                        self.dismissAnimated()
                        return
                    }
                    UIView.animate(
                        withDuration: 0.32,
                        delay: 0,
                        options: [.curveEaseOut, .allowUserInteraction]
                    ) {
                        shell.frame = target
                        shell.alpha = 1
                        shell.layoutIfNeeded()
                    } completion: { _ in
                        self.isAnimating = false
                        if self.needsDismiss || !self.isPresented.wrappedValue {
                            self.needsDismiss = false
                            self.dismissAnimated()
                        }
                    }
                }
            } else if !isAnimating {
                shell.alpha = 1
                shell.frame = target
                shell.layoutIfNeeded()
            }
        }

        private func measuredContentHeight(width: CGFloat) -> CGFloat {
            guard let host = hosting, width > 1 else { return preferredHeight }
            host.sizingOptions = .intrinsicContentSize
            let proposals = [
                host.sizeThatFits(in: CGSize(width: width, height: UIView.layoutFittingCompressedSize.height)).height,
                host.view.systemLayoutSizeFitting(
                    CGSize(width: width, height: 0),
                    withHorizontalFittingPriority: .required,
                    verticalFittingPriority: .fittingSizeLevel
                ).height,
            ]
            // 过大的建议高度会把日期面板撑高，按钮就会离开浮窗底部。
            if let height = proposals.filter({ (120...540).contains($0) }).min() {
                return ceil(height)
            }
            return preferredHeight
        }

        private func dismissAnimated() {
            guard let shell, container != nil else { return }
            if isAnimating {
                needsDismiss = true
                return
            }
            let collapsed = CGRect(
                x: shell.frame.minX,
                y: opensDown ? shell.frame.minY : shell.frame.maxY,
                width: shell.frame.width,
                height: 0
            )
            isAnimating = true
            UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseIn, .allowUserInteraction]) {
                shell.frame = collapsed
                shell.alpha = 0
                shell.layoutIfNeeded()
            } completion: { _ in
                self.isAnimating = false
                self.removeImmediately()
            }
        }

        func removeImmediately() {
            container?.removeFromSuperview()
            container = nil
            shell = nil
            hosting = nil
            isAnimating = false
        }
    }
}

private final class DrawerShellView: UIView {
    let clip = UIView()
    weak var hostedView: UIView?
    var opensDown = true
    var contentHeight: CGFloat = 0
    var bottomInset: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 16
        layer.shadowOffset = CGSize(width: 0, height: 8)
        clip.clipsToBounds = true
        clip.layer.cornerRadius = 12
        clip.backgroundColor = .secondarySystemGroupedBackground
        clip.layer.borderWidth = 0.5
        clip.layer.borderColor = UIColor.separator.cgColor
        addSubview(clip)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        clip.frame = bounds
        guard let hostedView else { return }
        if bottomInset > 0 {
            let inner = min(contentHeight, bounds.height)
            hostedView.frame = CGRect(x: 0, y: 0, width: bounds.width, height: inner)
            return
        }
        let height = max(contentHeight, bounds.height)
        let y = opensDown ? 0 : bounds.height - height
        hostedView.frame = CGRect(x: 0, y: y, width: bounds.width, height: height)
    }
}

private final class AnchorProbeView: UIView {
    var onLayout: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        onLayout?()
    }
}

private extension Notification.Name {
    static let filterDrawerOpened = Notification.Name("filterDrawerOpened")
}

/// Light impact for everyday taps. Prefer wiring this through shared `ButtonStyle`s,
/// or call `lightTap()` directly inside the button action when styles are customized.
enum AppHaptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)

    static func lightTap() {
        light.prepare()
        light.impactOccurred(intensity: 0.55)
    }

    static func action(_ work: @escaping () -> Void) -> () -> Void {
        {
            lightTap()
            work()
        }
    }
}

/// Drop-in replacement for `.plain` that keeps the same look and adds a light tap.
struct AppPlainButtonStyle: ButtonStyle {
    var haptic: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
            .onChange(of: configuration.isPressed) { _, pressed in
                guard haptic, pressed else { return }
                AppHaptics.lightTap()
            }
    }
}

extension ButtonStyle where Self == AppPlainButtonStyle {
    static var appPlain: AppPlainButtonStyle { AppPlainButtonStyle() }

    static func appPlain(haptic: Bool) -> AppPlainButtonStyle {
        AppPlainButtonStyle(haptic: haptic)
    }
}

struct AppFilledButtonStyle: ButtonStyle {
    var prominent: Bool
    var expands: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        AppFilledButtonBody(configuration: configuration, prominent: prominent, expands: expands)
    }
}

private struct AppFilledButtonBody: View {
    let configuration: ButtonStyleConfiguration
    var prominent: Bool
    var expands: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.body.weight(.semibold))
            .padding(.horizontal, expands ? 0 : 16)
            .frame(minHeight: 44)
            .frame(maxWidth: expands ? .infinity : nil)
            .background(prominent ? Color.accentColor : Color(.tertiarySystemFill))
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
            .onChange(of: configuration.isPressed) { _, pressed in
                guard isEnabled, pressed else { return }
                AppHaptics.lightTap()
            }
    }
}

struct AppTextButtonStyle: ButtonStyle {
    var destructive: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        AppTextButtonBody(configuration: configuration, destructive: destructive)
    }
}

private struct AppTextButtonBody: View {
    let configuration: ButtonStyleConfiguration
    var destructive: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: 36)
            .foregroundStyle(destructive ? Color.red : Color.primary)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(.tertiarySystemFill))
            }
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .onChange(of: configuration.isPressed) { _, pressed in
                guard isEnabled, pressed else { return }
                AppHaptics.lightTap()
            }
    }
}
