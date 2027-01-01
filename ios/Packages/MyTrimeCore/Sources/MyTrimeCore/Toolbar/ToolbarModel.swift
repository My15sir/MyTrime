// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 工具栏按钮触发的动作。
public enum ToolbarAction: String, Equatable, Sendable {
    case toggleMode
    case paste
    case switchSchema
    case clipboard
    case phrases
    case symbols
    case emoji
    case dismiss
}

/// 工具栏上的一个按钮。
public struct ToolbarItem: Equatable, Sendable {
    public let identifier: String
    public let title: String
    /// 读屏用的完整名称；按钮只显示单字时与 `title` 不同。
    public let accessibilityLabel: String
    public let action: ToolbarAction
    /// SF Symbols 图标名；nil 表示直接显示 `title` 文字。
    public let systemImage: String?

    public init(identifier: String,
                title: String,
                action: ToolbarAction,
                systemImage: String? = nil,
                accessibilityLabel: String? = nil) {
        self.identifier = identifier
        self.title = title
        self.action = action
        self.systemImage = systemImage
        self.accessibilityLabel = accessibilityLabel ?? title
    }
}

/// 工具栏模型：按钮顺序固定 8 键，高频在左（中/En、粘贴、剪贴板、常用、符、表情、鹤/虎、收起）。
public struct ToolbarModel: Equatable, Sendable {

    public static let modeIdentifier = "toolbar.mode"
    public static let pasteIdentifier = "toolbar.paste"
    public static let schemaIdentifier = "toolbar.schema"
    public static let clipboardIdentifier = "toolbar.clipboard"
    public static let phrasesIdentifier = "toolbar.phrases"
    public static let symbolsIdentifier = "toolbar.symbols"
    public static let emojiIdentifier = "toolbar.emoji"
    public static let dismissIdentifier = "toolbar.dismiss"

    public let isAsciiMode: Bool
    /// 当前方案短名（见 ``SchemaCycle/shortName(for:displayName:)``）。
    public let schemaShortName: String

    /// `中/En` 按钮的当前状态文字。
    public var modeTitle: String {
        isAsciiMode ? "En" : "中"
    }

    public var items: [ToolbarItem] {
        [
            ToolbarItem(identifier: Self.modeIdentifier,
                        title: modeTitle,
                        action: .toggleMode),
            ToolbarItem(identifier: Self.pasteIdentifier,
                        title: "粘",
                        action: .paste,
                        accessibilityLabel: "粘贴"),
            ToolbarItem(identifier: Self.clipboardIdentifier,
                        title: "剪",
                        action: .clipboard,
                        accessibilityLabel: "剪贴板"),
            ToolbarItem(identifier: Self.phrasesIdentifier,
                        title: "常用",
                        action: .phrases),
            ToolbarItem(identifier: Self.symbolsIdentifier,
                        title: "符",
                        action: .symbols),
            ToolbarItem(identifier: Self.emojiIdentifier,
                        title: "表情",
                        action: .emoji,
                        systemImage: "face.smiling"),
            ToolbarItem(identifier: Self.schemaIdentifier,
                        title: schemaShortName,
                        action: .switchSchema),
            ToolbarItem(identifier: Self.dismissIdentifier,
                        title: "收起",
                        action: .dismiss,
                        systemImage: "keyboard.chevron.compact.down"),
        ]
    }

    public init(isAsciiMode: Bool, schemaShortName: String) {
        self.isAsciiMode = isAsciiMode
        self.schemaShortName = schemaShortName
    }
}
