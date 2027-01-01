// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import UIKit

/// 键盘主体：把 ``KeyboardLayout`` 画成按键，并把手势结果翻译回 ``KeyAction``。
///
/// 布局用手动 frame（不用 Auto Layout）：行宽基准固定 100（按 `rows.items` 百分比排布），
/// 横向/纵向间隙在键格内各让一半，无外层 `verticalInset`；旋转或宽度变化时
/// `layoutSubviews` 会重排。
@MainActor
public final class KeyboardView: UIView {

    /// 几何参数（pt，对应 P10 Global Constraints）。
    public struct Metrics {
        public var keySpacing: CGFloat = 4
        public var rowSpacing: CGFloat = 6
        public var cornerRadius: CGFloat = 12
        public var fontSize: CGFloat = 21
        public var multiCharFontSize: CGFloat = 15
        public var symbolFontSize: CGFloat = 10

        public init() {}
    }

    public var metrics = Metrics() {
        didSet { rebuildRows() }
    }
    public var theme: KeyboardTheme {
        didSet { applyAppearance(themeChanged: true) }
    }

    /// 长按触发时间（秒）。
    public var longPressDelay = KeyGestureModel.longPressDelay {
        didSet { applyFeel() }
    }
    /// 按键震动开关。
    public var isHapticsEnabled = true {
        didSet { applyFeel() }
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
    public private(set) var isAsciiMode: Bool = false
    public private(set) var isComposing: Bool = false
    public var shiftActive: Bool { shiftState.isActive }

    private var rows: [[KeyView]] = []
    private var returnKeyTitle: String?
    /// 最近一次按下的键，下一键按下时用来保证上屏顺序。
    private weak var lastTouchedKey: KeyView?
    private var currentRowSpacing: CGFloat = 6
    private var currentFontSize: CGFloat = 21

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

    /// 布局、Shift、中英或组字状态变化时调用；仅标签/状态变化时不重建按键。
    public func update(layout: KeyboardLayout,
                       shiftState: ShiftState,
                       isAsciiMode: Bool,
                       isComposing: Bool) {
        let layoutChanged = layout != self.layout
        self.layout = layout
        self.shiftState = shiftState
        self.isAsciiMode = isAsciiMode
        self.isComposing = isComposing
        if layoutChanged {
            rebuildRows()
        } else {
            applyAppearance()
        }
    }

    /// 回车键文字跟随宿主的 `returnKeyType`。
    public func setReturnKeyTitle(_ title: String?) {
        guard title != returnKeyTitle else { return }
        returnKeyTitle = title
        applyAppearance()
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
        if isHapticsEnabled {
            feedback.prepare()
        }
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
        let halfSpacing = currentRowSpacing / 2 + 0.5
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
        for row in rows {
            for view in row {
                view.cancelActiveGesture()
                view.removeFromSuperview()
            }
        }
        rows = layout.rows.map { row in
            row.keys.map { key -> KeyView in
                let view = KeyView(key: key,
                                   theme: theme,
                                   metrics: metrics,
                                   feedback: feedback)
                view.popupHostProvider = { [weak self] in
                    self?.popupHost ?? self
                }
                view.onTouchBegan = { [weak self] touched in
                    guard let self else { return }
                    if let previous = self.lastTouchedKey, previous !== touched {
                        previous.commitForRollover()
                    }
                    self.lastTouchedKey = touched
                }
                view.onTrigger = { [weak self] action in
                    self?.onKey?(action)
                }
                addSubview(view)
                return view
            }
        }
        applyFeel()
        applyAppearance()
        setNeedsLayout()
    }

    private func applyFeel() {
        for view in keyViews {
            view.longPressDelay = longPressDelay
            view.isHapticsEnabled = isHapticsEnabled
        }
    }

    private func applyAppearance(themeChanged: Bool = false) {
        backgroundColor = theme.keyboardBackground
        for view in keyViews {
            view.apply(theme: theme,
                       shiftState: shiftState,
                       isAsciiMode: isAsciiMode,
                       isComposing: isComposing,
                       returnKeyTitle: returnKeyTitle,
                       characterFontSize: currentFontSize,
                       themeChanged: themeChanged)
        }
    }

    // MARK: - 布局

    public override func layoutSubviews() {
        super.layoutSubviews()
        guard !rows.isEmpty, bounds.width > 0, bounds.height > 0 else { return }

        // 行高固定按至少 4 行均分，铺满键盘区（竖屏 216 / 4 = 54pt，按键可见高 48pt）。
        let rowCount = CGFloat(max(4, rows.count))
        let cellHeight = bounds.height / rowCount

        let effectiveRowSpacing: CGFloat
        let effectiveFontSize: CGFloat
        if cellHeight < 45 {
            effectiveRowSpacing = min(metrics.rowSpacing, 4)
            effectiveFontSize = min(metrics.fontSize, 18)
        } else {
            effectiveRowSpacing = metrics.rowSpacing
            effectiveFontSize = metrics.fontSize
        }
        currentRowSpacing = effectiveRowSpacing
        if currentFontSize != effectiveFontSize {
            currentFontSize = effectiveFontSize
            applyAppearance()
        }

        let isPad = traitCollection.userInterfaceIdiom == .pad
        let contentWidth = isPad ? min(bounds.width, 900) : bounds.width
        let contentOriginX = (bounds.width - contentWidth) / 2
        let halfKeySpacing = metrics.keySpacing / 2
        let halfRowSpacing = effectiveRowSpacing / 2
        let keyHeight = max(1, cellHeight - effectiveRowSpacing)

        for (rowIndex, rowViews) in rows.enumerated() {
            guard layout.rows.indices.contains(rowIndex) else { continue }
            let rowModel = layout.rows[rowIndex]
            let keyY = CGFloat(rowIndex) * cellHeight + halfRowSpacing
            let items = rowModel.items

            var cursorRatio = 0.0
            var viewIndex = 0
            for (itemIndex, item) in items.enumerated() {
                switch item {
                case let .spacer(spacerWidth):
                    cursorRatio += spacerWidth
                case let .key(key):
                    guard rowViews.indices.contains(viewIndex) else { continue }
                    let view = rowViews[viewIndex]
                    viewIndex += 1
                    var endRatio = cursorRatio + key.widthRatio
                    // 末键距右边缘不足 1% 时延伸到边缘（同 Keyboard.kt，数字页每行合计 99.6）。
                    if itemIndex == items.count - 1, endRatio > 99.0, endRatio < 100.0 {
                        endRatio = 100.0
                    }
                    let cellMinX = contentOriginX + CGFloat(cursorRatio / 100.0) * contentWidth
                    let cellMaxX = contentOriginX + CGFloat(endRatio / 100.0) * contentWidth
                    let keyX = cellMinX + halfKeySpacing
                    let keyWidth = max(1, (cellMaxX - cellMinX) - metrics.keySpacing)
                    view.frame = CGRect(x: keyX, y: keyY, width: keyWidth, height: keyHeight)
                    cursorRatio = endRatio
                }
            }
        }
    }
}
