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
        CGFloat(ThemeDerivation.luminance(argb))
    }
}

/// 键盘配色：把 ``KeyboardColorScheme``（纯值类型）转成 UIKit 颜色。
///
/// 深浅色由调用方决定（`KeyboardViewController` 监听
/// `traitCollection.userInterfaceStyle`），这样这个类型本身可以在任意线程构造。
public struct KeyboardTheme {

    /// 原始方案（补齐后的值）。
    public let scheme: KeyboardColorScheme
    /// 兜底方案（用于深色/其他方案未自定义强调色时取 `default` 的值）。
    public let defaultScheme: KeyboardColorScheme
    /// 是否深色外观。
    public let isDark: Bool

    public init(scheme: KeyboardColorScheme,
                defaultScheme: KeyboardColorScheme? = nil,
                isDark: Bool) {
        self.scheme = scheme
        self.defaultScheme = defaultScheme ?? scheme
        self.isDark = isDark
    }

    /// 从配色库取方案：深色用 ``ColorSchemeStore/darkScheme(for:)``。
    public init?(store: ColorSchemeStore, schemeId: String, isDark: Bool) {
        guard let scheme = store.scheme(for: schemeId, isDark: isDark) else { return nil }
        let fallbackDefault = store.scheme(id: ColorSchemeStore.defaultSchemeId) ?? scheme
        self.init(scheme: scheme, defaultScheme: fallbackDefault, isDark: isDark)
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

    private var darkPalette: DarkPalette {
        ThemeDerivation.darkPalette(backColor: scheme.backColor)
    }

    // MARK: - 候选栏

    public var candidateBarBackground: UIColor {
        KeyboardColor.color(argb: scheme.backColor)
    }

    public var candidateText: UIColor {
        KeyboardColor.color(argb: scheme.candidateTextColor)
    }

    public var commentText: UIColor {
        let adjusted = ThemeDerivation.ensureContrast(text: scheme.commentTextColor,
                                                      on: scheme.backColor,
                                                      minDelta: 0.35)
        return KeyboardColor.color(argb: adjusted)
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
            return KeyboardColor.color(argb: darkPalette.keyboardBack)
        }
        return KeyboardColor.color(argb: scheme.keyboardBackColor)
    }

    public var keyBackground: UIColor {
        if derivesDarkKeyboardPalette {
            return KeyboardColor.color(argb: darkPalette.keyBack)
        }
        return KeyboardColor.color(argb: scheme.keyBackColor)
    }

    public var keyText: UIColor {
        derivesDarkKeyboardPalette ? candidateText : KeyboardColor.color(argb: scheme.keyTextColor)
    }

    public var hilitedKeyBackground: UIColor {
        if derivesDarkKeyboardPalette {
            return KeyboardColor.color(argb: darkPalette.hilitedKeyBack)
        }
        return KeyboardColor.color(argb: scheme.hilitedKeyBackColor)
    }

    /// 关闭态功能键（Shift 未激活、123 等）。
    public var offKeyBackground: UIColor {
        if derivesDarkKeyboardPalette {
            return KeyboardColor.color(argb: darkPalette.offKeyBack)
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

    // MARK: - 单键自定义色解析

    private var commentTextARGB: UInt32 {
        ThemeDerivation.ensureContrast(text: scheme.commentTextColor,
                                       on: scheme.backColor,
                                       minDelta: 0.35)
    }

    private func isStandardKey(_ key: Key) -> Bool {
        switch key.action {
        case .character, .text, .pair, .space:
            return true
        default:
            return false
        }
    }

    /// 按键背景色（遵循 `ThemeDerivation.keyColor` 优先级，Shift 激活用 `on_key_back`）。
    public func backgroundColor(for key: Key,
                                isHighlighted: Bool,
                                isToggleActive: Bool) -> UIColor {
        if isToggleActive {
            return onKeyBackground
        }
        if isHighlighted {
            let standard = derivesDarkKeyboardPalette ? darkPalette.hilitedKeyBack : scheme.hilitedKeyBackColor
            let argb = ThemeDerivation.keyColor(ref: key.colors.hilitedBack,
                                                scheme: scheme,
                                                defaultScheme: defaultScheme,
                                                standard: standard)
            return KeyboardColor.color(argb: argb)
        }
        let standard: UInt32
        if isStandardKey(key) {
            standard = derivesDarkKeyboardPalette ? darkPalette.keyBack : scheme.keyBackColor
        } else {
            standard = derivesDarkKeyboardPalette ? darkPalette.offKeyBack : scheme.offKeyBackColor
        }
        let argb = ThemeDerivation.keyColor(ref: key.colors.back,
                                            scheme: scheme,
                                            defaultScheme: defaultScheme,
                                            standard: standard)
        return KeyboardColor.color(argb: argb)
    }

    /// 按键主文字/主图标颜色（Shift 激活用 `on_key_text`）。
    public func textColor(for key: Key,
                          isHighlighted: Bool,
                          isToggleActive: Bool) -> UIColor {
        if isToggleActive {
            return onKeyText
        }
        let standard: UInt32
        if isStandardKey(key) {
            standard = derivesDarkKeyboardPalette ? scheme.candidateTextColor : scheme.keyTextColor
        } else {
            standard = derivesDarkKeyboardPalette ? scheme.candidateTextColor : scheme.offKeyTextColor
        }
        let ref = (isHighlighted ? key.colors.hilitedText : nil) ?? key.colors.text
        let argb = ThemeDerivation.keyColor(ref: ref,
                                            scheme: scheme,
                                            defaultScheme: defaultScheme,
                                            standard: standard)
        return KeyboardColor.color(argb: argb)
    }

    /// 按键顶部副标签颜色。
    public func symbolColor(for key: Key, isToggleActive: Bool) -> UIColor {
        if isToggleActive {
            return onKeyText
        }
        let standard = derivesDarkKeyboardPalette ? commentTextARGB : scheme.keySymbolColor
        let argb = ThemeDerivation.keyColor(ref: key.colors.symbol,
                                            scheme: scheme,
                                            defaultScheme: defaultScheme,
                                            standard: standard)
        // 数字页蓝色回车等彩色键没有单独的副标签色，按实际键底色补足对比度。
        let backStandard: UInt32
        if isStandardKey(key) {
            backStandard = derivesDarkKeyboardPalette ? darkPalette.keyBack : scheme.keyBackColor
        } else {
            backStandard = derivesDarkKeyboardPalette ? darkPalette.offKeyBack : scheme.offKeyBackColor
        }
        let back = ThemeDerivation.keyColor(ref: key.colors.back,
                                            scheme: scheme,
                                            defaultScheme: defaultScheme,
                                            standard: backStandard)
        return KeyboardColor.color(argb: ThemeDerivation.ensureContrast(text: argb,
                                                                       on: back,
                                                                       minDelta: 0.35))
    }
}

/// 回车键文字：跟随宿主的 `returnKeyType`。
public enum KeyboardReturnKeyTitle {

    public static func title(for returnKeyType: UIReturnKeyType) -> String {
        switch returnKeyType {
        case .done: return "完成"
        case .go: return "前往"
        case .google: return "搜索"
        case .join: return "加入"
        case .next: return "下一项"
        case .route: return "路线"
        case .search: return "搜索"
        case .send: return "发送"
        case .yahoo: return "搜索"
        case .emergencyCall: return "紧急呼叫"
        case .continue: return "继续"
        case .default: return "换行"
        @unknown default: return "换行"
        }
    }
}
