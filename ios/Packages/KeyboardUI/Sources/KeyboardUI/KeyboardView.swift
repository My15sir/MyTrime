// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import UIKit

/// 键盘主体：把 ``KeyboardLayout`` 画成按键，并把点击/上滑翻译回 ``KeyAction``。
///
/// 布局用手动 frame（不用 Auto Layout）：行高、键宽都按 ``KeyboardLayout`` 的
/// `widthRatio` 与行留白计算，旋转或宽度变化时 `layoutSubviews` 会重排。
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
    /// 上滑触发副字符的最小垂直位移（pt）。
    public static let swipeUpThreshold: CGFloat = 20

    public var metrics = Metrics() {
        didSet { rebuildRows() }
    }
    public var theme: KeyboardTheme {
        didSet { applyTheme() }
    }

    /// 气泡覆盖层宿主（由 `KeyboardPanel` 设为自身，避免第一排气泡压住按键和手指）。
    public weak var popupHost: UIView?

    /// 共享触感反馈生成器（由 KeyboardView 持有并传给每个 KeyView）。
    public let feedback = UIImpactFeedbackGenerator(style: .light)

    /// 按键回调（`.nextKeyboard` 由宿主用 `handleInputModeList` 处理）。
    ///
    /// 显式标 `@MainActor`：所有按键回调都在主线程发生，写成非隔离函数类型会在
    /// 赋值处触发“把 @MainActor 闭包转成非隔离函数”的隔离检查。
    public var onKey: (@MainActor (KeyAction) -> Void)?

    public private(set) var layout: KeyboardLayout
    public private(set) var shiftState: ShiftState = .off
    public var shiftActive: Bool { shiftState.isActive }

    private var rows: [[KeyView]] = []
    private var returnKeyTitle: String?
    private var currentRowSpacing: CGFloat = 10
    private var currentFontSize: CGFloat = 23

    // MARK: - 初始化

    public init(layout: KeyboardLayout, theme: KeyboardTheme) {
        self.layout = layout
        self.theme = theme
        self.currentRowSpacing = metrics.rowSpacing
        self.currentFontSize = metrics.fontSize
        super.init(frame: .zero)
        backgroundColor = theme.keyboardBackground
        clipsToBounds = false
        isMultipleTouchEnabled = true
        rebuildRows()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("KeyboardView 只支持代码构建")
    }

    // MARK: - 更新

    /// 布局或 Shift 状态变化时调用。
    public func update(layout: KeyboardLayout, shiftState: ShiftState) {
        let layoutChanged = layout != self.layout
        self.layout = layout
        self.shiftState = shiftState
        if layoutChanged {
            rebuildRows()
        } else {
            applyTitles()
        }
    }

    /// 兼容二态签名：内部转发到 ``update(layout:shiftState:)``。
    public func update(layout: KeyboardLayout, shiftActive: Bool) {
        update(layout: layout, shiftState: shiftActive ? .once : .off)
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

    // MARK: - 触摸与热区

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        feedback.prepare()
        super.touchesBegan(touches, with: event)
    }

    /// 热区扩展：落点在按键空隙时，返回同一行内水平距离最近的 `KeyView`。
    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, isUserInteractionEnabled, alpha > 0.01, self.point(inside: point, with: event) else {
            return nil
        }
        let hit = super.hitTest(point, with: event)
        if hit !== self {
            return hit
        }
        let halfSpacing = currentRowSpacing / 2
        for row in rows {
            guard let sample = row.first else { continue }
            let minY = sample.frame.minY - halfSpacing
            let maxY = sample.frame.maxY + halfSpacing
            guard point.y >= minY && point.y <= maxY else { continue }
            var bestView: KeyView?
            var bestDistance = CGFloat.greatestFiniteMagnitude
            for keyView in row {
                let distance: CGFloat
                if point.x < keyView.frame.minX {
                    distance = keyView.frame.minX - point.x
                } else if point.x > keyView.frame.maxX {
                    distance = point.x - keyView.frame.maxX
                } else {
                    distance = 0
                }
                if distance < bestDistance {
                    bestDistance = distance
                    bestView = keyView
                }
            }
            if let bestView {
                return bestView
            }
        }
        return hit
    }

    // MARK: - 构建

    private func rebuildRows() {
        rows.forEach { $0.forEach { $0.removeFromSuperview() } }
        rows = layout.rows.map { row in
            row.keys.map { key -> KeyView in
                let view = KeyView(key: key,
                                   theme: theme,
                                   metrics: metrics,
                                   feedback: feedback)
                view.popupHostProvider = { [weak self] in
                    self?.popupHost ?? self
                }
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
            view.apply(theme: theme,
                       shiftState: shiftState,
                       returnKeyTitle: returnKeyTitle,
                       characterFontSize: currentFontSize)
        }
    }

    private func applyTitles() {
        for view in keyViews {
            view.apply(theme: theme,
                       shiftState: shiftState,
                       returnKeyTitle: returnKeyTitle,
                       characterFontSize: currentFontSize)
        }
    }

    // MARK: - 布局

    public override func layoutSubviews() {
        super.layoutSubviews()
        guard !rows.isEmpty, bounds.width > 0, bounds.height > 0 else { return }

        let horizontal = metrics.horizontalInset
        let vertical = metrics.verticalInset
        let availableWidth = bounds.width - horizontal * 2
        // 行高固定按至少 4 行计算，数字/符号页与字母页行高一致。
        let rowCount = CGFloat(max(4, rows.count))
        let baseTotalRowSpacing = metrics.rowSpacing * (rowCount - 1)
        let baseRowHeight = max(20, (bounds.height - vertical * 2 - baseTotalRowSpacing) / rowCount)

        let effectiveRowSpacing: CGFloat
        let effectiveFontSize: CGFloat
        let rowHeight: CGFloat
        if baseRowHeight < 36 {
            effectiveRowSpacing = min(metrics.rowSpacing, 6)
            effectiveFontSize = min(metrics.fontSize, 20)
            let compactTotalSpacing = effectiveRowSpacing * (rowCount - 1)
            rowHeight = max(20, (bounds.height - vertical * 2 - compactTotalSpacing) / rowCount)
        } else {
            effectiveRowSpacing = metrics.rowSpacing
            effectiveFontSize = metrics.fontSize
            rowHeight = baseRowHeight
        }
        currentRowSpacing = effectiveRowSpacing
        if currentFontSize != effectiveFontSize {
            currentFontSize = effectiveFontSize
            applyTitles()
        }

        let isPad = traitCollection.userInterfaceIdiom == .pad
        let keySpacing = metrics.keySpacing

        for (rowIndex, rowViews) in rows.enumerated() {
            guard layout.rows.indices.contains(rowIndex) else { continue }
            let rowModel = layout.rows[rowIndex]
            let y = vertical + CGFloat(rowIndex) * (rowHeight + effectiveRowSpacing)
            let totalRatio = rowModel.totalWidthRatio + rowModel.leadingInset + rowModel.trailingInset
            guard totalRatio > 0 else { continue }

            var pitch = (availableWidth + keySpacing) / CGFloat(totalRatio)
            if isPad {
                // iPad 上每个单位字母键最宽 90pt，多余宽度平分到两侧居中。
                pitch = min(pitch, 90 + keySpacing)
            }
            let actualRowWidth = max(0, CGFloat(totalRatio) * pitch - keySpacing)
            let extraHorizontal = max(0, availableWidth - actualRowWidth)
            var x = horizontal + extraHorizontal / 2 + CGFloat(rowModel.leadingInset) * pitch

            for view in rowViews {
                let width = max(1, CGFloat(view.key.widthRatio) * pitch - keySpacing)
                view.frame = CGRect(x: x, y: y, width: width, height: rowHeight)
                x += CGFloat(view.key.widthRatio) * pitch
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
    var popupHostProvider: (@MainActor () -> UIView?)?

    private let titleLabel = UILabel()
    private let swipeLabel = UILabel()
    private let iconView = UIImageView()
    private let metrics: KeyboardView.Metrics
    private let feedback: UIImpactFeedbackGenerator
    private var theme: KeyboardTheme
    private var shiftState: ShiftState = .off
    private var returnKeyTitle: String?
    private var characterFontSize: CGFloat

    private var repeatTimer: Timer?
    private var popup: UIView?
    private var popupLabel: UILabel?
    private var touchStartPoint: CGPoint?
    private var isSwipingUp = false
    /// 抬手时仍算“在键内”的外扩量：热区扩展会把键间空隙的触点交给最近的键，
    /// 起点可能本来就在 bounds 外，抬手判定必须同样放宽，否则这次点击会丢。
    private var releaseSlop = CGSize.zero

    init(key: Key,
         theme: KeyboardTheme,
         metrics: KeyboardView.Metrics,
         feedback: UIImpactFeedbackGenerator) {
        self.key = key
        self.theme = theme
        self.metrics = metrics
        self.feedback = feedback
        self.characterFontSize = metrics.fontSize
        super.init(frame: .zero)

        isAccessibilityElement = true
        accessibilityIdentifier = key.id
        accessibilityTraits = .keyboardKey

        titleLabel.textAlignment = .center
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.4
        titleLabel.baselineAdjustment = .alignCenters
        titleLabel.isUserInteractionEnabled = false
        addSubview(titleLabel)

        swipeLabel.textAlignment = .right
        swipeLabel.font = .systemFont(ofSize: 9, weight: .regular)
        swipeLabel.isUserInteractionEnabled = false
        swipeLabel.isHidden = key.swipeUpLabel == nil
        swipeLabel.text = key.swipeUpLabel
        addSubview(swipeLabel)

        iconView.contentMode = .center
        iconView.isUserInteractionEnabled = false
        iconView.isHidden = true
        addSubview(iconView)

        apply(theme: theme, shiftState: .off, returnKeyTitle: nil, characterFontSize: metrics.fontSize)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("KeyView 只支持代码构建")
    }

    // MARK: - 外观

    func apply(theme: KeyboardTheme,
               shiftState: ShiftState,
               returnKeyTitle: String? = nil,
               characterFontSize: CGFloat? = nil) {
        self.theme = theme
        self.shiftState = shiftState
        if let returnKeyTitle {
            self.returnKeyTitle = returnKeyTitle
        }
        if let characterFontSize {
            self.characterFontSize = characterFontSize
        }
        layer.cornerRadius = metrics.cornerRadius
        layer.masksToBounds = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = theme.isDark ? 0.5 : 0.3
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.shadowRadius = 0
        updateAppearance()
    }

    private var isToggleKeyActive: Bool {
        key.action == .shift && shiftState.isActive
    }

    private var symbolImageName: String? {
        switch key.action {
        case .backspace:
            return "delete.left"
        case .shift:
            switch shiftState {
            case .off: return "shift"
            case .once: return "shift.fill"
            case .locked: return "capslock.fill"
            }
        case .nextKeyboard:
            return "globe"
        default:
            return nil
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        titleLabel.frame = bounds.insetBy(dx: 4, dy: 2)
        if !swipeLabel.isHidden {
            swipeLabel.frame = CGRect(x: 2, y: 1, width: max(0, bounds.width - 5), height: 11)
        }
        if !iconView.isHidden {
            iconView.frame = bounds.insetBy(dx: 4, dy: 4)
        }
        // 显式 shadowPath：否则每个键的阴影都要离屏渲染，三十多个键逐帧开销明显。
        layer.shadowPath = UIBezierPath(roundedRect: bounds,
                                        cornerRadius: metrics.cornerRadius).cgPath
    }

    private func updateAppearance() {
        let bgColor: UIColor
        switch key.action {
        case .character:
            bgColor = isHighlighted ? theme.hilitedKeyBackground : theme.keyBackground
            titleLabel.textColor = theme.keyText
            titleLabel.font = .systemFont(ofSize: characterFontSize, weight: .regular)
        case .space:
            bgColor = isHighlighted ? theme.hilitedKeyBackground : theme.keyBackground
            titleLabel.textColor = theme.keyText
            titleLabel.font = .systemFont(ofSize: metrics.functionFontSize, weight: .regular)
        default:
            let background = isToggleKeyActive ? theme.onKeyBackground : theme.offKeyBackground
            bgColor = isHighlighted ? theme.hilitedKeyBackground : background
            titleLabel.textColor = isToggleKeyActive ? theme.onKeyText : theme.offKeyText
            titleLabel.font = .systemFont(ofSize: metrics.functionFontSize, weight: .regular)
        }
        layer.backgroundColor = bgColor.cgColor

        swipeLabel.textColor = theme.keySymbol
        swipeLabel.isHidden = key.swipeUpLabel == nil

        if let symbolName = symbolImageName {
            let config = UIImage.SymbolConfiguration(pointSize: metrics.functionFontSize + 2, weight: .regular)
            iconView.image = UIImage(systemName: symbolName, withConfiguration: config)
            iconView.tintColor = isToggleKeyActive ? theme.onKeyText : theme.offKeyText
            iconView.isHidden = false
            titleLabel.isHidden = true
        } else {
            iconView.isHidden = true
            titleLabel.isHidden = false
            titleLabel.text = resolvedTitle
        }

        accessibilityLabel = resolvedAccessibilityLabel
        accessibilityIdentifier = key.id
        accessibilityValue = isToggleKeyActive ? "开启" : nil
        setNeedsLayout()
    }

    private var resolvedTitle: String {
        switch key.action {
        case .return:
            return returnKeyTitle ?? key.label
        case .shift:
            return shiftState == .locked ? "⇪" : "⇧"
        default:
            return key.displayLabel(uppercase: shiftState.isActive)
        }
    }

    private var resolvedAccessibilityLabel: String {
        switch key.action {
        case .backspace:
            return "删除"
        case .nextKeyboard:
            return "切换输入法"
        case .shift:
            return shiftState == .locked ? "大写锁定" : "切换大小写"
        case .return:
            return returnKeyTitle ?? key.label
        default:
            return resolvedTitle
        }
    }

    // MARK: - 触摸

    public override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        _ = super.beginTracking(touch, with: event)
        let start = touch.location(in: self)
        touchStartPoint = start
        let outsideX = max(0, bounds.minX - start.x, start.x - bounds.maxX)
        let outsideY = max(0, bounds.minY - start.y, start.y - bounds.maxY)
        releaseSlop = CGSize(width: max(metrics.keySpacing, outsideX + 6),
                             height: max(metrics.rowSpacing, outsideY + 6))
        isSwipingUp = false
        isHighlighted = true
        updateAppearance()
        // 扩展没有“完全访问”时系统会静默忽略触感反馈，不需要额外判断。
        feedback.prepare()
        feedback.impactOccurred()
        if key.isCharacterKey {
            showPopup()
        }
        if key.action == .backspace {
            trigger(key.action)
            startRepeat()
        }
        return true
    }

    public override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let shouldContinue = super.continueTracking(touch, with: event)
        if key.swipeUp != nil, let start = touchStartPoint {
            let current = touch.location(in: self)
            let swiping = (start.y - current.y) >= KeyboardView.swipeUpThreshold
            if swiping != isSwipingUp {
                isSwipingUp = swiping
                updatePopupTitle()
            }
        }
        return shouldContinue
    }

    public override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        super.endTracking(touch, with: event)
        let currentPoint = touch?.location(in: self)
        let swipedUp: Bool
        if key.swipeUp != nil, let start = touchStartPoint, let end = currentPoint {
            swipedUp = (start.y - end.y) >= KeyboardView.swipeUpThreshold
        } else {
            swipedUp = false
        }
        let releaseArea = bounds.insetBy(dx: -releaseSlop.width, dy: -releaseSlop.height)
        let inside = currentPoint.map { releaseArea.contains($0) } ?? false
        touchStartPoint = nil
        isSwipingUp = false
        stopRepeat()
        hidePopup()
        isHighlighted = false
        updateAppearance()
        if swipedUp, let swipeAction = key.swipeUp {
            trigger(swipeAction)
        } else if inside, key.action != .backspace {
            trigger(key.action)
        }
    }

    public override func cancelTracking(with event: UIEvent?) {
        super.cancelTracking(with: event)
        touchStartPoint = nil
        isSwipingUp = false
        stopRepeat()
        hidePopup()
        isHighlighted = false
        updateAppearance()
    }

    private func trigger(_ action: KeyAction) {
        onTrigger?(action)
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
        trigger(key.action)
    }

    // MARK: - 气泡

    private func showPopup() {
        guard let host = popupHostProvider?() ?? superview, popup == nil else { return }
        let size = CGSize(width: 46, height: 50)
        let frameInHost = convert(bounds, to: host)
        let maxX = max(2, host.bounds.width - size.width - 2)
        let x = min(max(frameInHost.midX - size.width / 2, 2), maxX)
        let y = max(0, frameInHost.minY - size.height - 2)

        let bubble = UIView(frame: CGRect(origin: CGPoint(x: x, y: y), size: size))
        bubble.backgroundColor = .clear
        bubble.layer.masksToBounds = false
        bubble.layer.shadowColor = UIColor.black.cgColor
        bubble.layer.shadowOpacity = 0.25
        bubble.layer.shadowRadius = 2
        bubble.layer.shadowOffset = CGSize(width: 0, height: 1)
        bubble.isUserInteractionEnabled = false

        let content = UIView(frame: bubble.bounds)
        content.backgroundColor = theme.keyBackground
        content.layer.cornerRadius = 8
        content.layer.masksToBounds = true
        bubble.addSubview(content)

        let label = UILabel(frame: content.bounds.insetBy(dx: 4, dy: 4))
        label.text = isSwipingUp ? (key.swipeUpLabel ?? resolvedTitle) : resolvedTitle
        label.textAlignment = .center
        label.textColor = theme.keyText
        label.font = .systemFont(ofSize: 30, weight: .regular)
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        content.addSubview(label)

        host.addSubview(bubble)
        popup = bubble
        popupLabel = label
    }

    private func updatePopupTitle() {
        popupLabel?.text = isSwipingUp ? (key.swipeUpLabel ?? resolvedTitle) : resolvedTitle
    }

    private func hidePopup() {
        popup?.removeFromSuperview()
        popup = nil
        popupLabel = nil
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
