// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import UIKit

/// 键盘主体：把 ``KeyboardLayout`` 画成按键，并把点击翻译回 ``KeyAction``。
///
/// 布局用手动 frame（不用 Auto Layout）：行高、键宽都按 ``KeyboardLayout`` 的
/// `widthRatio` 计算，旋转或宽度变化时 `layoutSubviews` 会重排，扩展的
/// `inputView` 高度固定为 260pt 也不会有约束冲突。
@MainActor
public final class KeyboardView: UIView {

    /// 间距参数（pt）。
    public struct Metrics {
        public var horizontalInset: CGFloat = 3
        public var verticalInset: CGFloat = 6
        public var keySpacing: CGFloat = 6
        public var rowSpacing: CGFloat = 10
        public var cornerRadius: CGFloat = 5
        public var fontSize: CGFloat = 23
        public var functionFontSize: CGFloat = 16

        public init() {}
    }

    /// 连删：按住删除键 0.5s 后每 0.08s 删一次。
    public static let backspaceRepeatDelay: TimeInterval = 0.5
    public static let backspaceRepeatInterval: TimeInterval = 0.08

    public var metrics = Metrics() {
        didSet { rebuildRows() }
    }
    public var theme: KeyboardTheme {
        didSet { applyTheme() }
    }

    /// 按键回调（`.nextKeyboard` 由宿主用 `handleInputModeList` 处理）。
    ///
    /// 显式标 `@MainActor`：所有按键回调都在主线程发生，写成非隔离函数类型会在
    /// 赋值处触发“把 @MainActor 闭包转成非隔离函数”的隔离检查。
    public var onKey: (@MainActor (KeyAction) -> Void)?

    public private(set) var layout: KeyboardLayout
    public private(set) var shiftActive: Bool = false

    private var rows: [[KeyView]] = []
    private var returnKeyTitle: String?

    // MARK: - 初始化

    public init(layout: KeyboardLayout, theme: KeyboardTheme) {
        self.layout = layout
        self.theme = theme
        super.init(frame: .zero)
        backgroundColor = theme.keyboardBackground
        clipsToBounds = false
        rebuildRows()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("KeyboardView 只支持代码构建")
    }

    // MARK: - 更新

    /// 布局或 Shift 状态变化时调用。
    public func update(layout: KeyboardLayout, shiftActive: Bool) {
        let layoutChanged = layout != self.layout
        self.layout = layout
        self.shiftActive = shiftActive
        if layoutChanged {
            rebuildRows()
        } else {
            applyTitles()
        }
    }

    /// 回车键文字跟随宿主的 `returnKeyType`。
    public func setReturnKeyTitle(_ title: String?) {
        returnKeyTitle = title
        applyTitles()
    }

    /// 供宿主给地球键挂 `handleInputModeList(from:with:)` 的 target-action。
    public func keyView(id: String) -> KeyView? {
        for row in rows {
            if let view = row.first(where: { $0.key.id == id }) {
                return view
            }
        }
        return nil
    }

    /// 当前所有按键（UI 测试与调试用）。
    public var keyViews: [KeyView] {
        rows.flatMap { $0 }
    }

    // MARK: - 构建

    private func rebuildRows() {
        rows.forEach { $0.forEach { $0.removeFromSuperview() } }
        rows = layout.rows.map { row in
            row.keys.map { key -> KeyView in
                let view = KeyView(key: key, theme: theme, metrics: metrics)
                view.onTrigger = { [weak self] action in
                    self?.onKey?(action)
                }
                addSubview(view)
                return view
            }
        }
        applyTitles()
        setNeedsLayout()
    }

    private func applyTheme() {
        backgroundColor = theme.keyboardBackground
        for view in keyViews {
            view.apply(theme: theme, shiftActive: shiftActive)
        }
    }

    private func applyTitles() {
        for view in keyViews {
            view.apply(theme: theme,
                       shiftActive: shiftActive,
                       returnKeyTitle: returnKeyTitle)
        }
    }

    // MARK: - 布局

    public override func layoutSubviews() {
        super.layoutSubviews()
        guard !rows.isEmpty, bounds.width > 0, bounds.height > 0 else { return }

        let horizontal = metrics.horizontalInset
        let vertical = metrics.verticalInset
        let availableWidth = bounds.width - horizontal * 2
        let rowCount = CGFloat(rows.count)
        let totalRowSpacing = metrics.rowSpacing * (rowCount - 1)
        let rowHeight = max(20, (bounds.height - vertical * 2 - totalRowSpacing) / rowCount)

        for (rowIndex, row) in rows.enumerated() {
            let y = vertical + CGFloat(rowIndex) * (rowHeight + metrics.rowSpacing)
            let totalRatio = row.reduce(0) { $0 + $1.key.widthRatio }
            guard totalRatio > 0 else { continue }
            let spacing = metrics.keySpacing * CGFloat(row.count - 1)
            let usableWidth = max(0, availableWidth - spacing)
            var x = horizontal
            for view in row {
                let width = usableWidth * CGFloat(view.key.widthRatio / totalRatio)
                view.frame = CGRect(x: x, y: y, width: width, height: rowHeight)
                x += width + metrics.keySpacing
            }
        }
    }
}

/// 单个按键。
///
/// 继承 `UIControl` 而不是 `UIView`：地球键需要
/// `addTarget(_:action:for: .allTouchEvents)` 把触摸事件交给
/// `UIInputViewController.handleInputModeList(from:with:)`。
@MainActor
public final class KeyView: UIControl {

    public let key: Key
    public var onTrigger: (@MainActor (KeyAction) -> Void)?

    private let titleLabel = UILabel()
    private let metrics: KeyboardView.Metrics
    private var theme: KeyboardTheme
    private var shiftActive = false
    private var returnKeyTitle: String?

    private var repeatTimer: Timer?
    private var popup: UIView?
    private let feedback = UIImpactFeedbackGenerator(style: .light)

    init(key: Key, theme: KeyboardTheme, metrics: KeyboardView.Metrics) {
        self.key = key
        self.theme = theme
        self.metrics = metrics
        super.init(frame: .zero)

        isExclusiveTouch = true
        isAccessibilityElement = true
        accessibilityIdentifier = key.id
        accessibilityTraits = .keyboardKey

        titleLabel.textAlignment = .center
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.4
        titleLabel.baselineAdjustment = .alignCenters
        titleLabel.isUserInteractionEnabled = false
        addSubview(titleLabel)

        apply(theme: theme, shiftActive: false, returnKeyTitle: nil)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("KeyView 只支持代码构建")
    }

    // MARK: - 外观

    func apply(theme: KeyboardTheme, shiftActive: Bool, returnKeyTitle: String? = nil) {
        self.theme = theme
        self.shiftActive = shiftActive
        if let returnKeyTitle {
            self.returnKeyTitle = returnKeyTitle
        }
        layer.cornerRadius = metrics.cornerRadius
        layer.masksToBounds = true
        titleLabel.frame = bounds.insetBy(dx: 4, dy: 2)
        updateAppearance()
    }

    private var isToggleKeyActive: Bool {
        key.action == .shift && shiftActive
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        titleLabel.frame = bounds.insetBy(dx: 4, dy: 2)
    }

    private func updateAppearance() {
        switch key.action {
        case .character:
            backgroundColor = isHighlighted ? theme.hilitedKeyBackground : theme.keyBackground
            titleLabel.textColor = theme.keyText
            titleLabel.font = .systemFont(ofSize: metrics.fontSize, weight: .regular)
        case .space:
            backgroundColor = isHighlighted ? theme.hilitedKeyBackground : theme.keyBackground
            titleLabel.textColor = theme.keyText
            titleLabel.font = .systemFont(ofSize: metrics.functionFontSize, weight: .regular)
        default:
            let background = isToggleKeyActive ? theme.onKeyBackground : theme.offKeyBackground
            backgroundColor = isHighlighted ? theme.hilitedKeyBackground : background
            titleLabel.textColor = isToggleKeyActive ? theme.onKeyText : theme.keyText
            titleLabel.font = .systemFont(ofSize: metrics.functionFontSize, weight: .regular)
        }
        if case .backspace = key.action { titleLabel.textColor = theme.keySymbol }
        if case .return = key.action { titleLabel.textColor = theme.keySymbol }
        if case .nextKeyboard = key.action { titleLabel.textColor = theme.keySymbol }

        titleLabel.text = resolvedTitle
        accessibilityLabel = resolvedTitle
        accessibilityIdentifier = key.id
        accessibilityValue = isToggleKeyActive ? "开启" : nil
        titleLabel.frame = bounds.insetBy(dx: 4, dy: 2)
    }

    private var resolvedTitle: String {
        switch key.action {
        case .return:
            return returnKeyTitle ?? key.label
        case .shift:
            return shiftActive ? "⇪" : "⇧"
        default:
            return key.displayLabel(uppercase: shiftActive)
        }
    }

    // MARK: - 触摸

    public override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        super.beginTracking(touch, with: event)
        isHighlighted = true
        updateAppearance()
        // 扩展没有“完全访问”时系统会静默忽略触感反馈，不需要额外判断。
        feedback.prepare()
        feedback.impactOccurred()
        if key.isCharacterKey {
            showPopup()
        }
        if key.action == .backspace {
            trigger()
            startRepeat()
        }
        return true
    }

    public override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        super.endTracking(touch, with: event)
        let inside = touch.map { bounds.contains($0.location(in: self)) } ?? false
        stopRepeat()
        hidePopup()
        isHighlighted = false
        updateAppearance()
        if inside, key.action != .backspace {
            trigger()
        }
    }

    public override func cancelTracking(with event: UIEvent?) {
        super.cancelTracking(with: event)
        stopRepeat()
        hidePopup()
        isHighlighted = false
        updateAppearance()
    }

    private func trigger() {
        onTrigger?(key.action)
    }

    // MARK: - 连删

    private func startRepeat() {
        stopRepeat()
        repeatTimer = Timer.scheduledTimer(timeInterval: KeyboardView.backspaceRepeatDelay,
                                           target: self,
                                           selector: #selector(handleRepeatDelayElapsed),
                                           userInfo: nil,
                                           repeats: false)
    }

    private func stopRepeat() {
        repeatTimer?.invalidate()
        repeatTimer = nil
    }

    @objc private func handleRepeatDelayElapsed() {
        repeatTimer?.invalidate()
        repeatTimer = Timer.scheduledTimer(timeInterval: KeyboardView.backspaceRepeatInterval,
                                           target: self,
                                           selector: #selector(handleRepeatTick),
                                           userInfo: nil,
                                           repeats: true)
    }

    @objc private func handleRepeatTick() {
        trigger()
    }

    // MARK: - 气泡

    private func showPopup() {
        guard let host = superview, popup == nil else { return }
        let size = CGSize(width: 46, height: 58)
        let frameInHost = convert(bounds, to: host)
        let maxX = max(2, host.bounds.width - size.width - 2)
        let x = min(max(frameInHost.midX - size.width / 2, 2), maxX)
        let y = max(2, frameInHost.minY - size.height + 6)

        let bubble = UIView(frame: CGRect(origin: CGPoint(x: x, y: y), size: size))
        bubble.backgroundColor = theme.keyBackground
        bubble.layer.cornerRadius = 8
        bubble.layer.masksToBounds = true
        bubble.isUserInteractionEnabled = false

        let label = UILabel(frame: bubble.bounds.insetBy(dx: 4, dy: 4))
        label.text = resolvedTitle
        label.textAlignment = .center
        label.textColor = theme.keyText
        label.font = .systemFont(ofSize: 30, weight: .regular)
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        bubble.addSubview(label)

        host.addSubview(bubble)
        popup = bubble
    }

    private func hidePopup() {
        popup?.removeFromSuperview()
        popup = nil
    }

    // 定时器会强引用 target，视图被移出层级时必须停掉，否则连删会一直跑。
    public override func willMove(toSuperview newSuperview: UIView?) {
        super.willMove(toSuperview: newSuperview)
        if newSuperview == nil {
            stopRepeat()
            hidePopup()
        }
    }
}
