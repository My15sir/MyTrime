// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 单个按键的纯逻辑手势状态机（不依赖 UIKit，可在 Linux 单测）。
///
/// 规则对齐安卓 `GestureFrame.kt`：
/// - 滑动方向取位移较大的轴，在抬手时触发；滑回阈值内恢复点击；该方向无动作则回落到点击。
/// - 长按到时立即触发，之后抬手与滑动不再补发动作。
/// - 可连发键（退格）点击在抬手时触发，按住 `longPressDelay` 后以 `repeatInterval` 连发，
///   已连发后抬手不再多发一次。
/// - 可滑动光标键（空格）横滑达阈值进入光标模式，每 `cursorStep` 发出一次 `moveCursor(±1)`，
///   抬手不输出空格。
/// - `isComposing` 且有 `composingAction` 时，点击与默认预览改用 `composingAction`。
public struct KeyGestureModel: Sendable {

    public static let swipeThreshold: Double = 20
    public static let cursorStep: Double = 8
    public static let longPressDelay: TimeInterval = 0.3
    public static let repeatInterval: TimeInterval = 0.03

    public let key: Key
    public let isComposing: Bool

    private var isTracking: Bool = false
    private var startX: Double = 0
    private var startY: Double = 0
    private var activeSwipe: KeyGesture?
    private var longPressTriggered: Bool = false
    public private(set) var isRepeating: Bool = false
    public private(set) var isSlidingCursor: Bool = false
    private var cursorAnchorX: Double = 0

    public init(key: Key, isComposing: Bool = false) {
        self.key = key
        self.isComposing = isComposing
    }

    private var primaryAction: KeyAction {
        if isComposing, let composingAction = key.composingAction {
            return composingAction
        }
        return key.action
    }

    /// 供气泡展示的当前目标动作。
    public var previewAction: KeyAction {
        if longPressTriggered, let longPress = key.gestures[.longPress] {
            return longPress
        }
        if let activeSwipe, let swipeAction = key.gestures[activeSwipe] {
            return swipeAction
        }
        return primaryAction
    }

    public mutating func begin(x: Double, y: Double) {
        isTracking = true
        startX = x
        startY = y
        activeSwipe = nil
        longPressTriggered = false
        isRepeating = false
        isSlidingCursor = false
        cursorAnchorX = x
    }

    public mutating func move(x: Double, y: Double) -> [KeyAction] {
        guard isTracking, !longPressTriggered, !isRepeating else {
            return []
        }

        if isSlidingCursor {
            return emitCursorSteps(currentX: x)
        }

        let dx = x - startX
        let dy = y - startY
        let absX = abs(dx)
        let absY = abs(dy)

        if key.slidesCursor, absX >= Self.swipeThreshold, absX >= absY {
            isSlidingCursor = true
            activeSwipe = nil
            return emitCursorSteps(currentX: x)
        }

        if max(absX, absY) >= Self.swipeThreshold {
            if absX >= absY {
                activeSwipe = dx >= 0 ? .swipeRight : .swipeLeft
            } else {
                activeSwipe = dy >= 0 ? .swipeDown : .swipeUp
            }
        } else {
            activeSwipe = nil
        }

        return []
    }

    public mutating func longPressElapsed() -> [KeyAction] {
        guard isTracking, !longPressTriggered, !isRepeating, !isSlidingCursor, activeSwipe == nil else {
            return []
        }

        // 组字中该键已换成另一含义（Shift → 取消），不触发原来的长按。
        if isComposing, key.composingAction != nil {
            return []
        }

        if let longPress = key.gestures[.longPress] {
            longPressTriggered = true
            return [longPress]
        }

        if key.isRepeatable {
            isRepeating = true
            return [primaryAction]
        }

        return []
    }

    public mutating func repeatTick() -> [KeyAction] {
        guard isTracking, key.isRepeatable, !longPressTriggered, !isSlidingCursor, activeSwipe == nil else {
            return []
        }
        isRepeating = true
        return [primaryAction]
    }

    public mutating func end(inside: Bool) -> [KeyAction] {
        guard isTracking else { return [] }
        defer { cancel() }

        if longPressTriggered || isRepeating || isSlidingCursor {
            return []
        }

        if let activeSwipe, let swipeAction = key.gestures[activeSwipe] {
            return [swipeAction]
        }

        guard inside else { return [] }
        return [primaryAction]
    }

    /// 双拇指连打：本键还没抬手、下一键已按下时提前提交，保证上屏顺序等于按下顺序。
    ///
    /// 只提交产生文字的动作；切布局、面板、Shift 等仍在抬手时触发。
    /// 提交后手势即结束，随后的 `end` 不会重复触发。
    public mutating func commitForRollover(inside: Bool) -> [KeyAction] {
        guard isTracking, !longPressTriggered, !isRepeating, !isSlidingCursor else { return [] }
        let action: KeyAction
        if let activeSwipe, let swipeAction = key.gestures[activeSwipe] {
            action = swipeAction
        } else if inside {
            action = primaryAction
        } else {
            return []
        }
        guard action.producesText else { return [] }
        cancel()
        return [action]
    }

    public mutating func cancel() {
        isTracking = false
        activeSwipe = nil
        longPressTriggered = false
        isRepeating = false
        isSlidingCursor = false
    }

    private mutating func emitCursorSteps(currentX: Double) -> [KeyAction] {
        let delta = currentX - cursorAnchorX
        let steps = Int(delta / Self.cursorStep)
        guard steps != 0 else { return [] }
        cursorAnchorX += Double(steps) * Self.cursorStep
        let unit = steps > 0 ? 1 : -1
        return Array(repeating: .moveCursor(unit), count: abs(steps))
    }
}
