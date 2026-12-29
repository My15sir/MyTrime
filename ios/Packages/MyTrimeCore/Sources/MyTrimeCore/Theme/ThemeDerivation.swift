// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 深色键盘派生色板（ARGB）。
public struct DarkPalette: Equatable, Sendable {
    public let keyboardBack: UInt32
    public let keyBack: UInt32
    public let offKeyBack: UInt32
    public let hilitedKeyBack: UInt32

    public init(keyboardBack: UInt32,
                keyBack: UInt32,
                offKeyBack: UInt32,
                hilitedKeyBack: UInt32) {
        self.keyboardBack = keyboardBack
        self.keyBack = keyBack
        self.offKeyBack = offKeyBack
        self.hilitedKeyBack = hilitedKeyBack
    }
}

/// 主题派生纯数值计算（不依赖 UIKit，可在 Linux 单测）。
public enum ThemeDerivation {

    /// 深色外观下无深色键盘配色时使用的固定系统风色板。
    ///
    /// 与 `backColor` 无关（`backColor` 只给候选栏），避免对低亮度底色做比例缩放
    /// 后按键与键盘底色糊成一片。
    public static func darkPalette(backColor: UInt32) -> DarkPalette {
        _ = backColor
        return DarkPalette(
            keyboardBack: 0xFF1C1C1E,
            keyBack: 0xFF4A4A4C,
            offKeyBack: 0xFF333336,
            hilitedKeyBack: 0xFF6A6A6E
        )
    }

    /// 强调色名集合（退格红、回车蓝等）：深色/其他方案未自定义时仍沿用 `default` 方案的值。
    public static let accentColorRefs: Set<String> = [
        "bksb", "bksh", "bkst", "bkss",
        "hcb", "hch", "hct", "hcht", "hcs",
        "benter", "tenter",
        "bbs", "tbs",
    ]

    /// 解析按键自定义色名引用。
    ///
    /// 优先级：本方案 `customColors[ref]` → `ref` 为强调色时取 `defaultScheme.customColors[ref]` → `standard`。
    public static func keyColor(ref: String?,
                                scheme: KeyboardColorScheme,
                                defaultScheme: KeyboardColorScheme,
                                standard: UInt32) -> UInt32 {
        guard let ref else { return standard }
        if let value = scheme.customColors[ref] {
            return value
        }
        if accentColorRefs.contains(ref), let accent = defaultScheme.customColors[ref] {
            return accent
        }
        return standard
    }

    /// 感知亮度（0…1）。
    public static func luminance(_ argb: UInt32) -> Double {
        let red = Double((argb >> 16) & 0xFF) / 255.0
        let green = Double((argb >> 8) & 0xFF) / 255.0
        let blue = Double(argb & 0xFF) / 255.0
        return 0.299 * red + 0.587 * green + 0.114 * blue
    }

    /// 保证前景文字与背景的感知亮度差至少达到 `minDelta`。
    ///
    /// - 若现有亮度差已达标，原样返回 `text`。
    /// - 背景亮（`> 0.5`）时压暗到 `bg - minDelta`；背景暗时提亮到 `bg + minDelta`。
    /// - 尽量按 RGB 等比缩放保持色相，并夹在 0…255；提亮时若遇纯黑或某通道触顶，
    ///   向白色线性补足剩余亮度差，确保对比度不变量成立。
    public static func ensureContrast(text: UInt32,
                                      on background: UInt32,
                                      minDelta: Double) -> UInt32 {
        let bgL = luminance(background)
        let textL = luminance(text)
        if abs(textL - bgL) >= minDelta {
            return text
        }

        let alpha = (text >> 24) & 0xFF
        let darken = bgL > 0.5
        let targetL = darken ? max(0.0, bgL - minDelta) : min(1.0, bgL + minDelta)

        let r0 = Double((text >> 16) & 0xFF) / 255.0
        let g0 = Double((text >> 8) & 0xFF) / 255.0
        let b0 = Double(text & 0xFF) / 255.0

        var r: Double
        var g: Double
        var b: Double

        if textL <= 0.0001 {
            r = targetL
            g = targetL
            b = targetL
        } else {
            let scale = targetL / textL
            r = min(1.0, max(0.0, r0 * scale))
            g = min(1.0, max(0.0, g0 * scale))
            b = min(1.0, max(0.0, b0 * scale))

            if !darken {
                let currentL = 0.299 * r + 0.587 * g + 0.114 * b
                if currentL < targetL, currentL < 0.9999 {
                    let t = min(1.0, (targetL - currentL) / (1.0 - currentL))
                    r += (1.0 - r) * t
                    g += (1.0 - g) * t
                    b += (1.0 - b) * t
                }
            }
        }

        func quantize(_ value: Double) -> UInt32 {
            let scaled = max(0.0, min(255.0, value * 255.0))
            let integer = darken ? floor(scaled) : ceil(scaled)
            return UInt32(max(0.0, min(255.0, integer)))
        }

        return (alpha << 24) | (quantize(r) << 16) | (quantize(g) << 8) | quantize(b)
    }
}
