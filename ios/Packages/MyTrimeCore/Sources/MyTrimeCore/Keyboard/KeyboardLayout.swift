// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 键盘布局种类（对应安卓主题的 `default` 与 `number`）。
public enum LayoutKind: String, CaseIterable, Hashable, Sendable {
    /// 26 键主键盘（中文 / 英文共用，中英由 `ascii_mode` 控制）。
    case chinese
    /// 4×6 数字 + 常用符号布局。
    case number
}

/// 按键自定义色名引用（指向配色方案中的色名，如 `AAA`、`bksb`、`hcb`）。
public struct KeyColorRefs: Hashable, Sendable {
    public let back: String?
    public let text: String?
    public let symbol: String?
    public let hilitedBack: String?
    public let hilitedText: String?

    public static let none = KeyColorRefs()

    public init(back: String? = nil,
                text: String? = nil,
                symbol: String? = nil,
                hilitedBack: String? = nil,
                hilitedText: String? = nil) {
        self.back = back
        self.text = text
        self.symbol = symbol
        self.hilitedBack = hilitedBack
        self.hilitedText = hilitedText
    }
}

/// 单个按键的**值类型**描述（不含任何视图状态）。
public struct Key: Hashable, Sendable, Identifiable {

    /// 稳定的按键标识，同时用作 `accessibilityIdentifier`（如 `key.n`）。
    public let id: String
    /// 默认（中文模式）显示的主标签。字母键存小写，大写由 Shift 状态决定。
    public let label: String
    /// 英文模式下的主标签（仅与 `label` 不同时有值，如 `，` → `,`）。
    public let asciiLabel: String?
    /// 顶部副标签（来自长按动作的标签，如 `1`、`符号`、`""`）。
    public let symbolLabel: String?
    public let action: KeyAction
    /// 组字中点击时替换的主动作（如 `Shift` → `.escape`）。
    public let composingAction: KeyAction?
    /// 组字中替换的主标签（如 `Shift` → `取消`）。
    public let composingLabel: String?
    /// 键宽（百分比，整行基准 100；如普通字母 10，空格 38 或 28，数字键 16.6）。
    public let widthRatio: Double
    /// 附加手势（长按、四向滑动）映射。
    public let gestures: [KeyGesture: KeyAction]
    /// 键自带主字号（nil 时走全局默认）。
    public let textSize: Double?
    /// 键自带副字号（nil 时走全局默认）。
    public let symbolSize: Double?
    /// 自定义色名引用。
    public let colors: KeyColorRefs
    /// 是否支持按住连发（如退格键）。
    public let isRepeatable: Bool
    /// 是否支持横滑移动光标（如空格键）。
    public let slidesCursor: Bool

    public init(id: String,
                label: String,
                asciiLabel: String? = nil,
                symbolLabel: String? = nil,
                action: KeyAction,
                composingAction: KeyAction? = nil,
                composingLabel: String? = nil,
                widthRatio: Double = 10.0,
                gestures: [KeyGesture: KeyAction] = [:],
                textSize: Double? = nil,
                symbolSize: Double? = nil,
                colors: KeyColorRefs = .none,
                isRepeatable: Bool = false,
                slidesCursor: Bool = false) {
        self.id = id
        self.label = label
        self.asciiLabel = asciiLabel
        self.symbolLabel = symbolLabel
        self.action = action
        self.composingAction = composingAction
        self.composingLabel = composingLabel
        self.widthRatio = widthRatio
        self.gestures = gestures
        self.textSize = textSize
        self.symbolSize = symbolSize
        self.colors = colors
        self.isRepeatable = isRepeatable
        self.slidesCursor = slidesCursor
    }

    /// 是否是需要弹气泡的字符键（字母/数字/符号）。
    public var isCharacterKey: Bool {
        if case .character = action { return true }
        return false
    }

    /// 返回新宽度的副本（插入地球键时缩短空格宽）。
    func withWidthRatio(_ newWidthRatio: Double) -> Key {
        Key(id: id,
            label: label,
            asciiLabel: asciiLabel,
            symbolLabel: symbolLabel,
            action: action,
            composingAction: composingAction,
            composingLabel: composingLabel,
            widthRatio: newWidthRatio,
            gestures: gestures,
            textSize: textSize,
            symbolSize: symbolSize,
            colors: colors,
            isRepeatable: isRepeatable,
            slidesCursor: slidesCursor)
    }

    /// 返回叠加用户自定义内容后的副本。
    public func applying(_ override: KeyOverride) -> Key {
        var gestures = gestures
        var symbolLabel = symbolLabel
        if let longPress = override.longPress {
            let replacement = longPress.isEmpty ? nil : KeyboardSettings.longPressAction(for: longPress, keyId: id)
            // 上滑默认与长按相同的键一起改；上滑另有用途的（如 d 的时间）保持原样。
            if let original = gestures[.longPress], gestures[.swipeUp] == original {
                gestures[.swipeUp] = replacement
            }
            gestures[.longPress] = replacement
            symbolLabel = longPress.isEmpty ? nil : longPress
        }
        return Key(id: id,
                   label: override.tap ?? label,
                   asciiLabel: override.tap.map { InputController.halfWidthPunctuation[$0] } ?? asciiLabel,
                   symbolLabel: symbolLabel,
                   action: override.tap.map(KeyboardSettings.action(for:)) ?? action,
                   composingAction: composingAction,
                   composingLabel: composingLabel,
                   widthRatio: widthRatio,
                   gestures: gestures,
                   textSize: textSize,
                   symbolSize: symbolSize,
                   colors: colors,
                   isRepeatable: isRepeatable,
                   slidesCursor: slidesCursor)
    }

    /// 渲染用的文本。
    ///
    /// - Parameter uppercase: 是否按大写渲染。只有单字符字母键会受影响，
    ///   `key.space` 之类的功能键标签保持不变。
    public func displayLabel(uppercase: Bool) -> String {
        guard uppercase, label.count == 1, let character = label.first, character.isLetter else {
            return label
        }
        return label.uppercased()
    }
}

/// 一行中的元素：按键或留白占位。
public enum KeyboardRowItem: Hashable, Sendable {
    case key(Key)
    case spacer(Double)

    public var widthRatio: Double {
        switch self {
        case let .key(key): return key.widthRatio
        case let .spacer(width): return width
        }
    }
}

/// 一行按键（含留白占位）。
public struct KeyboardRow: Hashable, Sendable {
    public let items: [KeyboardRowItem]

    public init(items: [KeyboardRowItem]) {
        self.items = items
    }

    public init(_ keys: [Key]) {
        self.items = keys.map(KeyboardRowItem.key)
    }

    /// 行内所有按键（不含留白）。
    public var keys: [Key] {
        items.compactMap { item in
            if case let .key(key) = item { return key }
            return nil
        }
    }

    /// 行内总宽度百分比（含留白）。
    public var totalWidthRatio: Double {
        items.reduce(0) { $0 + $1.widthRatio }
    }
}

/// 一套完整的键盘布局。
///
/// 纯值类型、不依赖 UIKit：Linux 上可以直接断言行数、键数、地球键有无。
public struct KeyboardLayout: Hashable, Sendable {

    public let kind: LayoutKind
    public let rows: [KeyboardRow]

    public init(kind: LayoutKind, rows: [KeyboardRow]) {
        self.kind = kind
        self.rows = rows
    }

    /// 所有按键（按行优先顺序）。
    public var keys: [Key] {
        rows.flatMap(\.keys)
    }

    public func key(id: String) -> Key? {
        for row in rows {
            if let key = row.keys.first(where: { $0.id == id }) {
                return key
            }
        }
        return nil
    }

    /// 字母键个数（26 键 QWERTY 的校验点）。
    public var letterKeyCount: Int {
        keys.filter { key in
            guard case let .character(text) = key.action else { return false }
            return text.count == 1 && text.allSatisfy(\.isLetter)
        }.count
    }

    /// 是否带地球键（系统只提供一种输入模式时不需要）。
    public var hasGlobeKey: Bool {
        keys.contains { $0.action == .nextKeyboard }
    }

    /// 从内置兜底布局构造指定种类的布局。
    public static func layout(_ kind: LayoutKind,
                              needsInputModeSwitchKey: Bool) -> KeyboardLayout {
        KeyboardLayoutStore.builtin.layout(kind, needsInputModeSwitchKey: needsInputModeSwitchKey)
    }
}
