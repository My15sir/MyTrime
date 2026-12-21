// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 键盘总高与候选栏高度规则（纯数值逻辑，Linux 可测）。
public enum KeyboardSizing {

    /// 候选栏 / 工具栏固定高度（pt）。
    public static let candidateBarHeight: Double = 44

    /// 按屏幕方向与设备类型决定键盘扩展总高（pt）。
    ///
    /// - iPhone 竖屏（`screenWidth < screenHeight`）：260
    /// - iPhone 横屏：200
    /// - iPad 竖屏：320
    /// - iPad 横屏：360
    ///
    /// `containerWidth` 保留供后续分体/浮动键盘使用。
    public static func totalHeight(containerWidth: Double,
                                   screenWidth: Double,
                                   screenHeight: Double,
                                   isPad: Bool) -> Double {
        _ = containerWidth
        let isPortrait = screenWidth < screenHeight
        if isPad {
            return isPortrait ? 320 : 360
        }
        return isPortrait ? 260 : 200
    }
}
