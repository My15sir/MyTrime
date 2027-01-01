// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import UIKit

/// 单个按键。
///
/// 继承 `UIControl` 而不是 `UIView`：地球键需要
/// `addTarget(_:action:for: .allTouchEvents)` 把触摸事件交给
/// `UIInputViewController.handleInputModeList(from:with:)`。
///
/// 手势判定全部委托给 `MyTrimeCore.KeyGestureModel`，本视图只负责绘制、
/// 转发触摸坐标与管理长按/连发定时器。
@MainActor
public final class KeyView: UIControl {

    public let key: Key
    public var onTrigger: (@MainActor (KeyAction) -> Void)?
    /// 手指按下时、本键手势开始之前回调。
    var onTouchBegan: (@MainActor (KeyView) -> Void)?
    var longPressDelay = KeyGestureModel.longPressDelay
    var isHapticsEnabled = true
    var popupHostProvider: (@MainActor () -> UIView?)?

    private let titleLabel = UILabel()
    private let symbolLabel = UILabel()
    private let iconView = UIImageView()
    private let metrics: KeyboardView.Metrics
    private let feedback: UIImpactFeedbackGenerator
    private var theme: KeyboardTheme
    private var shiftState: ShiftState = .off
    private var isAsciiMode: Bool = false
    private var isComposing: Bool = false
    private var returnKeyTitle: String?
    private var characterFontSize: CGFloat

    private var gestureModel: KeyGestureModel
    private var longPressTimer: Timer?
    private var repeatTimer: Timer?
    private var popup: UIView?
    private var popupLabel: UILabel?
    /// 抬手时仍算“在键内”的外扩量：热区扩展会把键间空隙的触点交给最近的键，
    /// 起点可能本来就在 bounds 外，抬手判定必须同样放宽，否则这次点击会丢。
    private var releaseSlop = CGSize.zero
    private var isWithinReleaseArea = false

    /// 决定外观的全部输入（配色除外）；没变就跳过重绘。
    private struct RenderedContent: Equatable {
        let title: String
        let accessibilityLabel: String
        let iconName: String?
        let isToggleActive: Bool
        let isHighlighted: Bool
        let characterFontSize: CGFloat
    }
    private var rendered: RenderedContent?

    init(key: Key,
         theme: KeyboardTheme,
         metrics: KeyboardView.Metrics,
         feedback: UIImpactFeedbackGenerator) {
        self.key = key
        self.theme = theme
        self.metrics = metrics
        self.feedback = feedback
        self.characterFontSize = metrics.fontSize
        self.gestureModel = KeyGestureModel(key: key, isComposing: false)
        super.init(frame: .zero)

        layer.cornerRadius = metrics.cornerRadius
        layer.masksToBounds = true
        layer.shadowOpacity = 0

        isAccessibilityElement = true
        accessibilityIdentifier = key.id
        accessibilityTraits = .keyboardKey

        titleLabel.textAlignment = .center
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.4
        titleLabel.baselineAdjustment = .alignCenters
        titleLabel.isUserInteractionEnabled = false
        addSubview(titleLabel)

        symbolLabel.textAlignment = .center
        symbolLabel.adjustsFontSizeToFitWidth = true
        symbolLabel.minimumScaleFactor = 0.6
        symbolLabel.isUserInteractionEnabled = false
        symbolLabel.isHidden = key.symbolLabel == nil
        symbolLabel.text = key.symbolLabel
        addSubview(symbolLabel)

        iconView.contentMode = .center
        iconView.isUserInteractionEnabled = false
        iconView.isHidden = true
        addSubview(iconView)

        apply(theme: theme,
              shiftState: .off,
              isAsciiMode: false,
              isComposing: false,
              returnKeyTitle: nil,
              characterFontSize: metrics.fontSize)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("KeyView 只支持代码构建")
    }

    // MARK: - 外观

    func apply(theme: KeyboardTheme,
               shiftState: ShiftState,
               isAsciiMode: Bool,
               isComposing: Bool,
               returnKeyTitle: String? = nil,
               characterFontSize: CGFloat? = nil,
               themeChanged: Bool = false) {
        self.theme = theme
        self.shiftState = shiftState
        self.isAsciiMode = isAsciiMode
        self.isComposing = isComposing
        if let returnKeyTitle {
            self.returnKeyTitle = returnKeyTitle
        }
        if let characterFontSize {
            self.characterFontSize = characterFontSize
        }
        if themeChanged {
            rendered = nil
        }
        updateAppearance()
    }

    private var isToggleKeyActive: Bool {
        key.action == .shift && !isComposing && shiftState.isActive
    }

    private var symbolImageName: String? {
        switch key.action {
        case .backspace:
            return "delete.left"
        case .shift:
            if isComposing, key.composingLabel != nil {
                return nil
            }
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

    private var resolvedSymbolFontSize: CGFloat {
        if let custom = key.symbolSize {
            return CGFloat(custom)
        }
        return metrics.symbolFontSize
    }

    private var resolvedMainFontSize: CGFloat {
        if let custom = key.textSize {
            return min(CGFloat(custom), characterFontSize)
        }
        if resolvedTitle.count > 1 {
            return metrics.multiCharFontSize
        }
        return characterFontSize
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        titleLabel.frame = bounds.insetBy(dx: 2, dy: 2)
        if !symbolLabel.isHidden {
            let symbolHeight = ceil(resolvedSymbolFontSize) + 2
            symbolLabel.frame = CGRect(x: 2,
                                       y: 2,
                                       width: max(0, bounds.width - 4),
                                       height: symbolHeight)
        }
        if !iconView.isHidden {
            iconView.frame = bounds.insetBy(dx: 4, dy: 4)
        }
    }

    private func updateAppearance() {
        let content = RenderedContent(title: resolvedTitle,
                                      accessibilityLabel: resolvedAccessibilityLabel,
                                      iconName: symbolImageName,
                                      isToggleActive: isToggleKeyActive,
                                      isHighlighted: isHighlighted,
                                      characterFontSize: characterFontSize)
        guard content != rendered else { return }
        rendered = content

        let bgColor = theme.backgroundColor(for: key,
                                            isHighlighted: isHighlighted,
                                            isToggleActive: isToggleKeyActive)
        let fgColor = theme.textColor(for: key,
                                      isHighlighted: isHighlighted,
                                      isToggleActive: isToggleKeyActive)
        layer.backgroundColor = bgColor.cgColor

        let symColor = theme.symbolColor(for: key, isToggleActive: isToggleKeyActive)
        symbolLabel.textColor = symColor
        symbolLabel.font = .systemFont(ofSize: resolvedSymbolFontSize, weight: .regular)
        symbolLabel.text = key.symbolLabel
        symbolLabel.isHidden = key.symbolLabel == nil

        if let symbolName = symbolImageName {
            let iconPointSize = max(16, min(20, characterFontSize - 1))
            let config = UIImage.SymbolConfiguration(pointSize: iconPointSize, weight: .regular)
            iconView.image = UIImage(systemName: symbolName, withConfiguration: config)
            iconView.tintColor = fgColor
            iconView.isHidden = false
            titleLabel.isHidden = true
        } else {
            iconView.isHidden = true
            titleLabel.isHidden = false
            titleLabel.text = resolvedTitle
            titleLabel.textColor = fgColor
            titleLabel.font = .systemFont(ofSize: resolvedMainFontSize, weight: .regular)
        }

        accessibilityLabel = resolvedAccessibilityLabel
        accessibilityIdentifier = key.id
        accessibilityValue = isToggleKeyActive ? "开启" : nil
        setNeedsLayout()
    }

    private var resolvedTitle: String {
        if isComposing, let composingLabel = key.composingLabel {
            return composingLabel
        }
        switch key.action {
        case .return:
            return returnKeyTitle ?? key.label
        case .shift:
            return shiftState == .locked ? "⇪" : "⇧"
        default:
            if isAsciiMode, let asciiLabel = key.asciiLabel {
                return asciiLabel
            }
            return key.displayLabel(uppercase: shiftState.isActive)
        }
    }

    private var resolvedAccessibilityLabel: String {
        if isComposing, let composingLabel = key.composingLabel {
            return composingLabel
        }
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

    // MARK: - 触摸与定时器

    func cancelActiveGesture() {
        stopTimers()
        gestureModel.cancel()
        hidePopup()
        if isHighlighted {
            isHighlighted = false
            updateAppearance()
        }
    }

    public override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        _ = super.beginTracking(touch, with: event)
        onTouchBegan?(self)
        stopTimers()

        let start = touch.location(in: self)
        let outsideX = max(0, bounds.minX - start.x, start.x - bounds.maxX)
        let outsideY = max(0, bounds.minY - start.y, start.y - bounds.maxY)
        releaseSlop = CGSize(width: max(metrics.keySpacing, outsideX + 6),
                             height: max(metrics.rowSpacing, outsideY + 6))

        gestureModel = KeyGestureModel(key: key, isComposing: isComposing)
        gestureModel.begin(x: Double(start.x), y: Double(start.y))
        isWithinReleaseArea = true

        isHighlighted = true
        updateAppearance()
        // 扩展没有“完全访问”时系统会静默忽略触感反馈，不需要额外判断。
        if isHapticsEnabled {
            feedback.prepare()
            feedback.impactOccurred()
        }

        if key.isCharacterKey {
            showPopup()
        }
        if key.gestures[.longPress] != nil || key.isRepeatable {
            startLongPressTimer()
        }
        return true
    }

    public override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let shouldContinue = super.continueTracking(touch, with: event)
        let current = touch.location(in: self)
        isWithinReleaseArea = releaseArea.contains(current)
        let actions = gestureModel.move(x: Double(current.x), y: Double(current.y))
        if gestureModel.isSlidingCursor {
            stopTimers()
            hidePopup()
        }
        dispatch(actions)
        updatePopupTitle()
        return shouldContinue
    }

    public override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        super.endTracking(touch, with: event)
        stopTimers()
        let currentPoint = touch?.location(in: self)
        let inside = currentPoint.map { releaseArea.contains($0) } ?? false
        let actions = gestureModel.end(inside: inside)
        hidePopup()
        isHighlighted = false
        updateAppearance()
        dispatch(actions)
    }

    public override func cancelTracking(with event: UIEvent?) {
        super.cancelTracking(with: event)
        cancelActiveGesture()
    }

    private var releaseArea: CGRect {
        bounds.insetBy(dx: -releaseSlop.width, dy: -releaseSlop.height)
    }

    /// 下一键已按下而本键还没抬手：立即提交本键，抬手时不再触发。
    func commitForRollover() {
        let actions = gestureModel.commitForRollover(inside: isWithinReleaseArea)
        guard !actions.isEmpty else { return }
        cancelActiveGesture()
        dispatch(actions)
    }

    private func dispatch(_ actions: [KeyAction]) {
        for action in actions {
            onTrigger?(action)
        }
    }

    private func startLongPressTimer() {
        stopTimers()
        longPressTimer = Timer.scheduledTimer(timeInterval: longPressDelay,
                                              target: self,
                                              selector: #selector(handleLongPressElapsed),
                                              userInfo: nil,
                                              repeats: false)
    }

    private func startRepeatTimer() {
        repeatTimer?.invalidate()
        repeatTimer = Timer.scheduledTimer(timeInterval: KeyGestureModel.repeatInterval,
                                           target: self,
                                           selector: #selector(handleRepeatTick),
                                           userInfo: nil,
                                           repeats: true)
    }

    private func stopTimers() {
        longPressTimer?.invalidate()
        longPressTimer = nil
        repeatTimer?.invalidate()
        repeatTimer = nil
    }

    @objc private func handleLongPressElapsed() {
        longPressTimer?.invalidate()
        longPressTimer = nil
        let actions = gestureModel.longPressElapsed()
        dispatch(actions)
        updatePopupTitle()
        if gestureModel.isRepeating {
            startRepeatTimer()
        }
    }

    @objc private func handleRepeatTick() {
        let actions = gestureModel.repeatTick()
        if actions.isEmpty {
            stopTimers()
        } else {
            dispatch(actions)
        }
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
        // 给定轮廓，避免每次弹出都离屏计算阴影。
        bubble.layer.shadowPath = UIBezierPath(roundedRect: bubble.bounds, cornerRadius: 8).cgPath
        bubble.isUserInteractionEnabled = false

        let content = UIView(frame: bubble.bounds)
        content.backgroundColor = theme.backgroundColor(for: key,
                                                        isHighlighted: false,
                                                        isToggleActive: false)
        content.layer.cornerRadius = 8
        content.layer.masksToBounds = true
        bubble.addSubview(content)

        let label = UILabel(frame: content.bounds.insetBy(dx: 4, dy: 4))
        label.text = previewTitle(for: gestureModel.previewAction)
        label.textAlignment = .center
        label.textColor = theme.textColor(for: key,
                                          isHighlighted: false,
                                          isToggleActive: false)
        label.font = .systemFont(ofSize: 28, weight: .regular)
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.45
        content.addSubview(label)

        host.addSubview(bubble)
        popup = bubble
        popupLabel = label
    }

    private func updatePopupTitle() {
        popupLabel?.text = previewTitle(for: gestureModel.previewAction)
    }

    private func previewTitle(for action: KeyAction) -> String {
        let primary = isComposing ? (key.composingAction ?? key.action) : key.action
        if action == primary {
            return resolvedTitle
        }
        switch action {
        case let .character(text):
            return text
        case let .text(text):
            return text
        case let .pair(text):
            return text
        case let .insertDate(format):
            return format.contains("HH") ? "时间" : "日期"
        case .showPanel(.symbols):
            return "符号"
        case .showPanel(.clipboard):
            return "剪贴"
        case .dismiss:
            return "收起"
        case .nextSchema:
            return "方案"
        case .toggleAscii:
            return "中/En"
        case .clear:
            return "清空"
        case .escape:
            return "取消"
        case .edit(.cut):
            return "剪切"
        case .edit(.copy):
            return "复制"
        case .edit(.paste):
            return "粘贴"
        case let .moveCursor(offset):
            return offset < 0 ? "←" : "→"
        default:
            return key.symbolLabel ?? resolvedTitle
        }
    }

    private func hidePopup() {
        popup?.removeFromSuperview()
        popup = nil
        popupLabel = nil
    }

    // 定时器会强引用 target，视图被移出层级时必须停掉，否则长按/连发会一直跑。
    public override func willMove(toSuperview newSuperview: UIView?) {
        super.willMove(toSuperview: newSuperview)
        if newSuperview == nil {
            cancelActiveGesture()
        }
    }
}
