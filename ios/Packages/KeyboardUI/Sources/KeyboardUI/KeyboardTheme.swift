// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import UIKit

/// ARGB ↔ UIColor。
public enum KeyboardColor {

    /// 把 `0xAARRGGBB` 转成 UIColor。
    public static func color(argb: UInt32) -> UIColor {
        let alpha = CGFloat((argb >> 24) & 0xFF) / 255
        let red = CGFloat((argb >> 16) & 0xFF) / 255
        let green = CGFloat((argb >> 8) & 0xFF) / 255
        let blue = CGFloat(argb & 0xFF) / 255
        return UIColor(red: red, green: green, blue: blue, alpha: alpha)
    }

    /// 感知亮度（0…1），用于判断一个背景色是深还是浅。
    public static func luminance(of argb: UInt32) -> CGFloat {
        let red = CGFloat((argb >> 16) & 0xFF) / 255
        let green = CGFloat((argb >> 8) & 0xFF) / 255
        let blue = CGFloat(argb & 0xFF) / 255
        return 0.299 * red + 0.587 * green + 0.114 * blue
    }

    /// 按比例缩放 RGB（alpha 保持不变），用于从方案主色派生深色键盘色。
    static func scaled(_ argb: UInt32, by factor: CGFloat) -> UInt32 {
        func channel(_ shift: UInt32) -> UInt32 {
            let value = CGFloat((argb >> shift) & 0xFF) * factor
            return UInt32(max(0, min(255, value.rounded())))
        }
        let alpha = (argb >> 24) & 0xFF
        return (alpha << 24) | (channel(16) << 16) | (channel(8) << 8) | channel(0)
    }
}

/// 键盘配色：把 ``KeyboardColorScheme``（纯值类型）转成 UIKit 颜色。
///
/// 深浅色由调用方决定（`KeyboardViewController` 监听
/// `traitCollection.userInterfaceStyle`），这样这个类型本身可以在任意线程构造。
public struct KeyboardTheme {

    /// 原始方案（补齐后的值）。
    public let scheme: KeyboardColorScheme
    /// 是否深色外观。
    public let isDark: Bool

    public init(scheme: KeyboardColorScheme, isDark: Bool) {
        self.scheme = scheme
        self.isDark = isDark
    }

    /// 从配色库取方案：深色用 ``ColorSchemeStore/darkScheme(for:)``。
    public init?(store: ColorSchemeStore, schemeId: String, isDark: Bool) {
        guard let scheme = store.scheme(for: schemeId, isDark: isDark) else { return nil }
        self.init(scheme: scheme, isDark: isDark)
    }

    /// 深色外观下，方案没有自带深色键盘色时，用方案主色派生一组深色键盘色。
    ///
    /// 数据现状：46 套方案里只有 8 套定义了 `key_back_color`，而 `steam`
    /// （`default` 的深色配对）只定义候选窗颜色，键盘色会按补齐规则回落到
    /// `default` 的浅灰。深色模式直接用它会出现刺眼的浅色键盘，因此在**渲染层**
    /// 用 `back_color` 派生（不改数据、不影响 JSON 校验）。
    private var derivesDarkKeyboardPalette: Bool {
        isDark && KeyboardColor.luminance(of: scheme.keyboardBackColor) > 0.6
    }

    // MARK: - 候选栏

    public var candidateBarBackground: UIColor {
        KeyboardColor.color(argb: scheme.backColor)
    }

    public var candidateText: UIColor {
        KeyboardColor.color(argb: scheme.candidateTextColor)
    }

    public var commentText: UIColor {
        KeyboardColor.color(argb: scheme.commentTextColor)
    }

    public var hilitedCandidateText: UIColor {
        KeyboardColor.color(argb: scheme.hilitedCandidateTextColor)
    }

    /// 高亮候选背景。数据里 `hilited_candidate_back_color` 常常是 0（透明），
    /// 此时用高亮文字色的低透明度版本画一个胶囊，避免“高亮看不出来”。
    public var hilitedCandidateBackground: UIColor {
        let alpha = (scheme.hilitedCandidateBackColor >> 24) & 0xFF
        if alpha == 0 {
            return KeyboardColor.color(argb: scheme.hilitedCandidateTextColor).withAlphaComponent(0.16)
        }
        return KeyboardColor.color(argb: scheme.hilitedCandidateBackColor)
    }

    /// 预编辑文字。
    public var preeditText: UIColor {
        KeyboardColor.color(argb: scheme.textColor)
    }

    // MARK: - 键盘

    public var keyboardBackground: UIColor {
        if derivesDarkKeyboardPalette {
            return KeyboardColor.color(argb: KeyboardColor.scaled(scheme.backColor, by: 0.55))
        }
        return KeyboardColor.color(argb: scheme.keyboardBackColor)
    }

    public var keyBackground: UIColor {
        if derivesDarkKeyboardPalette {
            return KeyboardColor.color(argb: KeyboardColor.scaled(scheme.backColor, by: 0.82))
        }
        return KeyboardColor.color(argb: scheme.keyBackColor)
    }

    public var keyText: UIColor {
        derivesDarkKeyboardPalette ? candidateText : KeyboardColor.color(argb: scheme.keyTextColor)
    }

    public var hilitedKeyBackground: UIColor {
        if derivesDarkKeyboardPalette {
            return KeyboardColor.color(argb: KeyboardColor.scaled(scheme.backColor, by: 1.35))
        }
        return KeyboardColor.color(argb: scheme.hilitedKeyBackColor)
    }

    /// 关闭态功能键（Shift 未激活、123 等）。
    public var offKeyBackground: UIColor {
        if derivesDarkKeyboardPalette {
            return KeyboardColor.color(argb: KeyboardColor.scaled(scheme.backColor, by: 0.68))
        }
        return KeyboardColor.color(argb: scheme.offKeyBackColor)
    }

    public var offKeyText: UIColor {
        derivesDarkKeyboardPalette ? candidateText : KeyboardColor.color(argb: scheme.offKeyTextColor)
    }

    /// 开启态功能键（Shift 激活 / CapsLock）。
    public var onKeyBackground: UIColor {
        if derivesDarkKeyboardPalette {
            return hilitedCandidateBackground.withAlphaComponent(1)
        }
        return KeyboardColor.color(argb: scheme.onKeyBackColor)
    }

    public var onKeyText: UIColor {
        derivesDarkKeyboardPalette ? candidateText : KeyboardColor.color(argb: scheme.onKeyTextColor)
    }

    /// 键上的符号（删除、回车、地球等）。
    public var keySymbol: UIColor {
        derivesDarkKeyboardPalette ? commentText : KeyboardColor.color(argb: scheme.keySymbolColor)
    }
}

/// 回车键文字：跟随宿主的 `returnKeyType`。
public enum KeyboardReturnKeyTitle {

    public static func title(for returnKeyType: UIReturnKeyType) -> String {
        switch returnKeyType {
        case .done: return "完成"
        case .go: return "前往"
        case .google: return "谷歌"
        case .join: return "加入"
        case .next: return "下一项"
        case .previous: return "上一项"
        case .route: return "路线"
        case .search: return "搜索"
        case .send: return "发送"
        case .yahoo: return "雅虎"
        case .emergencyCall: return "紧急呼叫"
        case .continue: return "继续"
        case .default: return "换行"
        @unknown default: return "换行"
        }
    }
}
