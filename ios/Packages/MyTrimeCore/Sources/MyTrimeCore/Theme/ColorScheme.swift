// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 一套键盘配色（值类型，ARGB）。
///
/// 数据来源：`app/src/main/assets/shared/mytrime.trime.yaml` 的
/// `preset_color_schemes`，由 `ios/Scripts/gen-color-schemes.py` 生成
/// `ios/MyTrimeKeyboard/Resources/color_schemes.json`（提交进仓库）。
///
/// 字段名保持与 Trime 一致（snake_case），只是换成 Swift 命名；生成器不做
/// 任何补全，缺失字段在 ``ColorSchemeStore`` 解析时按
/// `fallback_colors` → `default` 方案同名值 的顺序补齐。
public struct KeyboardColorScheme: Codable, Hashable, Sendable {

    /// 方案 id（yaml 里 `preset_color_schemes` 的键），如 `default` / `steam`。
    public let id: String
    /// 显示名（yaml 的 `name`）。
    public let name: String
    /// 深色配对（yaml 的 `dark_scheme`），没有时为 nil。
    public let darkSchemeId: String?
    /// 浅色配对（yaml 的 `light_scheme`），没有时为 nil。
    public let lightSchemeId: String?

    // MARK: 候选栏
    /// `back_color`：候选栏背景。
    public let backColor: UInt32
    /// `candidate_text_color`：候选文字。
    public let candidateTextColor: UInt32
    /// `comment_text_color`：候选注释。
    public let commentTextColor: UInt32
    /// `hilited_candidate_text_color`：高亮候选文字。
    public let hilitedCandidateTextColor: UInt32
    /// `hilited_candidate_back_color`：高亮候选背景。
    public let hilitedCandidateBackColor: UInt32
    /// `text_color`：预编辑文字。
    public let textColor: UInt32

    // MARK: 键盘
    /// `keyboard_back_color`：键盘整体背景。
    public let keyboardBackColor: UInt32
    /// `key_back_color`：普通键背景。
    public let keyBackColor: UInt32
    /// `key_text_color`：普通键文字。
    public let keyTextColor: UInt32
    /// `hilited_key_back_color`：按下/高亮键背景。
    public let hilitedKeyBackColor: UInt32
    /// `off_key_back_color`：关闭态功能键背景（Shift 未激活等）。
    public let offKeyBackColor: UInt32
    /// `off_key_text_color`：关闭态功能键文字。
    public let offKeyTextColor: UInt32
    /// `on_key_back_color`：开启态功能键背景（Shift 激活等）。
    public let onKeyBackColor: UInt32
    /// `on_key_text_color`：开启态功能键文字。
    public let onKeyTextColor: UInt32
    /// `key_symbol_color`：键上的符号/图标颜色（删除、回车等）。
    public let keySymbolColor: UInt32
    /// 布局引用的自定义按键色（只含本方案自身定义的键，不向 default 补齐）。
    public let customColors: [String: UInt32]

    public init(id: String,
                name: String,
                darkSchemeId: String? = nil,
                lightSchemeId: String? = nil,
                backColor: UInt32,
                candidateTextColor: UInt32,
                commentTextColor: UInt32,
                hilitedCandidateTextColor: UInt32,
                hilitedCandidateBackColor: UInt32,
                textColor: UInt32,
                keyboardBackColor: UInt32,
                keyBackColor: UInt32,
                keyTextColor: UInt32,
                hilitedKeyBackColor: UInt32,
                offKeyBackColor: UInt32,
                offKeyTextColor: UInt32,
                onKeyBackColor: UInt32,
                onKeyTextColor: UInt32,
                keySymbolColor: UInt32,
                customColors: [String: UInt32] = [:]) {
        self.id = id
        self.name = name
        self.darkSchemeId = darkSchemeId
        self.lightSchemeId = lightSchemeId
        self.backColor = backColor
        self.candidateTextColor = candidateTextColor
        self.commentTextColor = commentTextColor
        self.hilitedCandidateTextColor = hilitedCandidateTextColor
        self.hilitedCandidateBackColor = hilitedCandidateBackColor
        self.textColor = textColor
        self.keyboardBackColor = keyboardBackColor
        self.keyBackColor = keyBackColor
        self.keyTextColor = keyTextColor
        self.hilitedKeyBackColor = hilitedKeyBackColor
        self.offKeyBackColor = offKeyBackColor
        self.offKeyTextColor = offKeyTextColor
        self.onKeyBackColor = onKeyBackColor
        self.onKeyTextColor = onKeyTextColor
        self.keySymbolColor = keySymbolColor
        self.customColors = customColors
    }

    /// 仅当 `color_schemes.json` 缺失时使用的兜底方案。
    ///
    /// 正常情况下配色来自 `ios/MyTrimeKeyboard/Resources/color_schemes.json`
    /// （由 `ios/Scripts/gen-color-schemes.py` 从共享数据生成）；这份兜底只为了
    /// “资源没打进 bundle”时键盘仍然是可用的深色中性样式，而不是直接崩掉。
    public static let systemFallback = KeyboardColorScheme(
        id: "system_fallback",
        name: "System Fallback",
        backColor: 0xFFF5F5F7,
        candidateTextColor: 0xFF000000,
        commentTextColor: 0xFF8A8A8E,
        hilitedCandidateTextColor: 0xFFFFFFFF,
        hilitedCandidateBackColor: 0xFF0A84FF,
        textColor: 0xFF000000,
        keyboardBackColor: 0xFFD1D3D9,
        keyBackColor: 0xFFFFFFFF,
        keyTextColor: 0xFF000000,
        hilitedKeyBackColor: 0xFFCBD3DC,
        offKeyBackColor: 0xFFABB0BC,
        offKeyTextColor: 0xFF1C1C1E,
        onKeyBackColor: 0xFF0A84FF,
        onKeyTextColor: 0xFFFFFFFF,
        keySymbolColor: 0xFF1C1C1E
    )
}

/// 配色字段表：yaml 键名 ↔ Swift 字段 ↔ 兜底默认值。
///
/// 顺序固定（生成器与解析器共用同一份定义），便于审查与测试。
enum ColorSchemeField: String, CaseIterable {
    case backColor = "back_color"
    case candidateTextColor = "candidate_text_color"
    case commentTextColor = "comment_text_color"
    case hilitedCandidateTextColor = "hilited_candidate_text_color"
    case hilitedCandidateBackColor = "hilited_candidate_back_color"
    case textColor = "text_color"
    case keyboardBackColor = "keyboard_back_color"
    case keyBackColor = "key_back_color"
    case keyTextColor = "key_text_color"
    case hilitedKeyBackColor = "hilited_key_back_color"
    case offKeyBackColor = "off_key_back_color"
    case offKeyTextColor = "off_key_text_color"
    case onKeyBackColor = "on_key_back_color"
    case onKeyTextColor = "on_key_text_color"
    case keySymbolColor = "key_symbol_color"

    /// 数据里彻底缺字段时的兜底值（ARGB，贴近 iOS 系统键盘）。
    var hardDefault: UInt32 {
        switch self {
        case .backColor: return 0xFFFF_FFFF
        case .candidateTextColor: return 0xFF00_0000
        case .commentTextColor: return 0xFF8A8A8E
        case .hilitedCandidateTextColor: return 0xFF00_7AFF
        case .hilitedCandidateBackColor: return 0x0000_0000
        case .textColor: return 0xFF00_0000
        case .keyboardBackColor: return 0xFFD1_D3D9
        case .keyBackColor: return 0xFFFF_FFFF
        case .keyTextColor: return 0xFF00_0000
        case .hilitedKeyBackColor: return 0xFFC7_C7CC
        case .offKeyBackColor: return 0xFFD1_D3D9
        case .offKeyTextColor: return 0xFF00_0000
        case .onKeyBackColor: return 0xFF00_7AFF
        case .onKeyTextColor: return 0xFFFF_FFFF
        case .keySymbolColor: return 0xFF8A_8A8E
        }
    }
}
