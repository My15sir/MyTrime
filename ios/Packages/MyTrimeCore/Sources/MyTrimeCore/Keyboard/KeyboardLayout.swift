// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 键盘布局种类。
///
/// P3 只做三种字母/数字布局；符号与表情面板在 P4 加入（见
/// `ios/docs/DEVELOPMENT_PLAN.md` §3.3）。
public enum LayoutKind: String, CaseIterable, Hashable, Sendable {
    /// 26 键 QWERTY，字母以 ASCII 键码送入 rime（双拼/全拼/虎码共用）。
    case chinese
    /// 26 键 QWERTY，字母直接上屏，支持 Shift / CapsLock。
    case english
    /// 数字 + 常用符号，4 行。
    case number
    /// `#+=` 扩展符号页，4 行。
    case symbols
}

/// 按键语义。视图层只负责把 `Key` 画出来并把 `action` 交回 `InputController`。
public enum KeyAction: Hashable, Sendable {
    /// 普通字符键。字母一律存小写，大写由 Shift 状态在渲染时决定。
    case character(String)
    case backspace
    case space
    case `return`
    case shift
    /// 切换到另一种布局（数字布局的“ABC”键也走这里）。
    case switchLayout(LayoutKind)
    /// 地球键：切换系统输入法，由 `UIInputViewController.handleInputModeList` 处理。
    case nextKeyboard
}

/// 单个按键的**值类型**描述（不含任何视图状态）。
public struct Key: Hashable, Sendable, Identifiable {

    /// 稳定的按键标识，同时用作 `accessibilityIdentifier`（如 `key.n`）。
    public let id: String
    /// 显示的文本。字母键存小写；英文布局的渲染大小写由 Shift 决定。
    public let label: String
    public let action: KeyAction
    /// 行内宽度权重（相对于同一行其他键）。普通键为 1，空格 4，删除 1.5。
    public let widthRatio: Double
    /// 上滑副动作（例如第一排上滑出数字、z 上滑出 `` ` `` 反查前缀、b 上滑出 `/`）。
    public let swipeUp: KeyAction?

    public init(id: String,
                label: String,
                action: KeyAction,
                widthRatio: Double = 1.0,
                swipeUp: KeyAction? = nil) {
        self.id = id
        self.label = label
        self.action = action
        self.widthRatio = widthRatio
        self.swipeUp = swipeUp
    }

    /// 上滑副字符标签（仅 `.character(s)` 时返回 `s`，供按键右上角小字显示）。
    public var swipeUpLabel: String? {
        if case let .character(text) = swipeUp { return text }
        return nil
    }

    /// 是否是需要弹气泡的字符键（字母/数字/符号）。
    public var isCharacterKey: Bool {
        if case .character = action { return true }
        return false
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

/// 一行按键。
public struct KeyboardRow: Hashable, Sendable {
    public let keys: [Key]
    /// 左侧留白（宽度权重单位，用于错行对齐）。
    public let leadingInset: Double
    /// 右侧留白（宽度权重单位，用于错行对齐）。
    public let trailingInset: Double

    public init(_ keys: [Key], leadingInset: Double = 0, trailingInset: Double = 0) {
        self.keys = keys
        self.leadingInset = leadingInset
        self.trailingInset = trailingInset
    }

    /// 行内宽度权重之和，供视图层按比例分配宽度。
    public var totalWidthRatio: Double {
        keys.reduce(0) { $0 + $1.widthRatio }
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

    // MARK: - 构造

    /// 构造指定种类的布局（`asciiMode` 默认 `false`）。
    ///
    /// - Parameter needsInputModeSwitchKey: 对应
    ///   `UIInputViewController.needsInputModeSwitchKey`；为 false 时（系统里
    ///   只有这一个键盘）不插入地球键。
    public static func layout(_ kind: LayoutKind,
                              needsInputModeSwitchKey: Bool) -> KeyboardLayout {
        layout(kind, needsInputModeSwitchKey: needsInputModeSwitchKey, asciiMode: false)
    }

    /// 构造指定种类的布局。
    ///
    /// - Parameters:
    ///   - needsInputModeSwitchKey: 对应 `UIInputViewController.needsInputModeSwitchKey`。
    ///   - asciiMode: 为 true 且 `kind == .chinese` 时返回带 `key.shift` 的英文形状，
    ///     `kind` 仍为 `.chinese`（中英统一走工具栏 `中/En` / rime `ascii_mode`）。
    public static func layout(_ kind: LayoutKind,
                              needsInputModeSwitchKey: Bool,
                              asciiMode: Bool) -> KeyboardLayout {
        switch kind {
        case .chinese:
            return chinese(needsInputModeSwitchKey: needsInputModeSwitchKey, asciiMode: asciiMode)
        case .english:
            return english(needsInputModeSwitchKey: needsInputModeSwitchKey)
        case .number:
            return number(needsInputModeSwitchKey: needsInputModeSwitchKey)
        case .symbols:
            return symbols(needsInputModeSwitchKey: needsInputModeSwitchKey)
        }
    }

    /// 中文（rime）布局：三行字母等宽错行；`asciiMode` 为 true 时第三行左侧放 Shift，
    /// 否则左侧留白 1.5（与 Shift 同宽）。中英统一由工具栏 `中/En` 切换，无 `英` 键。
    private static func chinese(needsInputModeSwitchKey: Bool,
                                asciiMode: Bool) -> KeyboardLayout {
        let topRowSwipe: [String: KeyAction] = [
            "q": .character("1"), "w": .character("2"), "e": .character("3"),
            "r": .character("4"), "t": .character("5"), "y": .character("6"),
            "u": .character("7"), "i": .character("8"), "o": .character("9"),
            "p": .character("0"),
        ]
        let bottomRowSwipe: [String: KeyAction] = [
            "z": .character("`"),
            "b": .character("/"),
        ]
        var rows: [KeyboardRow] = [
            KeyboardRow(letters("qwertyuiop", swipeUp: topRowSwipe)),
            KeyboardRow(letters("asdfghjkl"), leadingInset: 0.5, trailingInset: 0.5),
        ]
        var thirdRow: [Key] = []
        if asciiMode {
            thirdRow.append(Key(id: "key.shift", label: "⇧", action: .shift, widthRatio: 1.5))
        }
        thirdRow.append(contentsOf: letters("zxcvbnm", swipeUp: bottomRowSwipe))
        thirdRow.append(Key(id: "key.backspace", label: "⌫", action: .backspace, widthRatio: 1.5))
        rows.append(KeyboardRow(thirdRow, leadingInset: asciiMode ? 0 : 1.5))

        var functionKeys = [
            Key(id: "key.layout.number", label: "123", action: .switchLayout(.number), widthRatio: 1.5),
        ]
        if needsInputModeSwitchKey {
            functionKeys.append(Key(id: "key.globe", label: "🌐", action: .nextKeyboard, widthRatio: 1.2))
        }
        // 逗号/句号把 ASCII 键码送给 rime，由 punctuator 决定上屏什么（组字中先上屏首选）。
        functionKeys.append(Key(id: "key.comma",
                                label: asciiMode ? "," : "，",
                                action: .character(","),
                                widthRatio: 1.1))
        functionKeys.append(Key(id: "key.space", label: "空格", action: .space, widthRatio: 3.6))
        functionKeys.append(Key(id: "key.period",
                                label: asciiMode ? "." : "。",
                                action: .character("."),
                                widthRatio: 1.1))
        functionKeys.append(Key(id: "key.return", label: "换行", action: .return, widthRatio: 1.5))
        rows.append(KeyboardRow(functionKeys))
        return KeyboardLayout(kind: .chinese, rows: rows)
    }

    /// 英文布局：字母直接上屏，第三行带 Shift。
    private static func english(needsInputModeSwitchKey: Bool) -> KeyboardLayout {
        var rows: [KeyboardRow] = [
            KeyboardRow(letters("qwertyuiop")),
            KeyboardRow(letters("asdfghjkl"), leadingInset: 0.5, trailingInset: 0.5),
        ]
        var thirdRow = [Key(id: "key.shift", label: "⇧", action: .shift, widthRatio: 1.5)]
        thirdRow.append(contentsOf: letters("zxcvbnm"))
        thirdRow.append(Key(id: "key.backspace", label: "⌫", action: .backspace, widthRatio: 1.5))
        rows.append(KeyboardRow(thirdRow))
        rows.append(KeyboardRow(functionRow(modeKey: Key(id: "key.layout.chinese",
                                                         label: "中",
                                                         action: .switchLayout(.chinese)),
                                            needsInputModeSwitchKey: needsInputModeSwitchKey)))
        return KeyboardLayout(kind: .english, rows: rows)
    }

    /// 数字布局：数字 + 常用符号，4 行。
    private static func number(needsInputModeSwitchKey: Bool) -> KeyboardLayout {
        let digits = "1234567890".map { character -> Key in
            let text = String(character)
            return Key(id: "key.\(text)", label: text, action: .character(text))
        }
        let row2 = symbolKeys(["-", "/", ":", ";", "(", ")", "¥", "&", "@", "\""])
        var row3: [Key] = [
            Key(id: "key.layout.symbols", label: "#+=", action: .switchLayout(.symbols), widthRatio: 1.5),
        ]
        row3.append(contentsOf: symbolKeys([".", ",", "?", "!", "'"], widthRatio: 1.4))
        row3.append(Key(id: "key.backspace", label: "⌫", action: .backspace, widthRatio: 1.5))

        return KeyboardLayout(kind: .number,
                              rows: [KeyboardRow(digits),
                                     KeyboardRow(row2),
                                     KeyboardRow(row3),
                                     KeyboardRow(numericFunctionRow(needsInputModeSwitchKey: needsInputModeSwitchKey))])
    }

    /// 符号布局（`#+=` 页），4 行。
    private static func symbols(needsInputModeSwitchKey: Bool) -> KeyboardLayout {
        let row1 = symbolKeys(["[", "]", "{", "}", "#", "%", "^", "*", "+", "="])
        let row2 = symbolKeys(["_", "\\", "|", "~", "<", ">", "€", "$", "£", "·"])
        var row3: [Key] = [
            Key(id: "key.layout.number", label: "123", action: .switchLayout(.number), widthRatio: 1.5),
        ]
        row3.append(contentsOf: symbolKeys([".", ",", "?", "!", "'"], widthRatio: 1.4))
        row3.append(Key(id: "key.backspace", label: "⌫", action: .backspace, widthRatio: 1.5))

        return KeyboardLayout(kind: .symbols,
                              rows: [KeyboardRow(row1),
                                     KeyboardRow(row2),
                                     KeyboardRow(row3),
                                     KeyboardRow(numericFunctionRow(needsInputModeSwitchKey: needsInputModeSwitchKey))])
    }

    /// 数字页 / 符号页共用的第四行（功能行）：中 + [地球] + 空格 + 回车。
    private static func numericFunctionRow(needsInputModeSwitchKey: Bool) -> [Key] {
        var keys = [
            Key(id: "key.layout.chinese", label: "中", action: .switchLayout(.chinese), widthRatio: 1.5),
        ]
        if needsInputModeSwitchKey {
            keys.append(Key(id: "key.globe", label: "🌐", action: .nextKeyboard, widthRatio: 1.2))
        }
        keys.append(Key(id: "key.space", label: "空格", action: .space, widthRatio: 4))
        keys.append(Key(id: "key.return", label: "换行", action: .return, widthRatio: 1.5))
        return keys
    }

    private static func symbolKeys(_ symbols: [String], widthRatio: Double = 1.0) -> [Key] {
        symbols.map { text in
            Key(id: "key.symbol.\(KeyboardLayout.identifierSuffix(for: text))",
                label: text,
                action: .character(text),
                widthRatio: widthRatio)
        }
    }

    /// 第四行（功能行）：模式切换 + 123 + [地球] + 空格 + 回车。
    private static func functionRow(modeKey: Key,
                                    needsInputModeSwitchKey: Bool) -> [Key] {
        var keys = [
            modeKey,
            Key(id: "key.layout.number", label: "123", action: .switchLayout(.number), widthRatio: 1.5),
        ]
        if needsInputModeSwitchKey {
            keys.append(Key(id: "key.globe", label: "🌐", action: .nextKeyboard, widthRatio: 1.2))
        }
        keys.append(Key(id: "key.space", label: "空格", action: .space, widthRatio: 4))
        keys.append(Key(id: "key.return", label: "换行", action: .return, widthRatio: 1.5))
        return keys
    }

    /// 把 `"qwerty"` 变成 `key.q`、`key.w` … 的字母键序列。
    private static func letters(_ characters: String,
                                swipeUp: [String: KeyAction] = [:]) -> [Key] {
        characters.map { character in
            let text = String(character)
            return Key(id: "key.\(text)",
                       label: text,
                       action: .character(text),
                       swipeUp: swipeUp[text])
        }
    }

    /// 符号键的 id 后缀：把不能出现在 accessibilityIdentifier 里的字符换掉。
    static func identifierSuffix(for symbol: String) -> String {
        switch symbol {
        case "-": return "hyphen"
        case "/": return "slash"
        case ":": return "colon"
        case ";": return "semicolon"
        case "(": return "lparen"
        case ")": return "rparen"
        case "¥": return "yen"
        case "&": return "ampersand"
        case "@": return "at"
        case "\"": return "quote"
        case ".": return "period"
        case ",": return "comma"
        case "?": return "question"
        case "!": return "exclam"
        case "'": return "apostrophe"
        case "[": return "lbracket"
        case "]": return "rbracket"
        case "{": return "lbrace"
        case "}": return "rbrace"
        case "#": return "hash"
        case "%": return "percent"
        case "^": return "caret"
        case "*": return "asterisk"
        case "+": return "plus"
        case "=": return "equal"
        case "_": return "underscore"
        case "\\": return "backslash"
        case "|": return "pipe"
        case "~": return "tilde"
        case "<": return "lt"
        case ">": return "gt"
        case "€": return "euro"
        case "$": return "dollar"
        case "£": return "pound"
        case "·": return "middot"
        default: return symbol
        }
    }
}
