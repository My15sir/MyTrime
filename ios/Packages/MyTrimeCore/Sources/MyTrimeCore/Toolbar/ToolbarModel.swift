// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 工具栏按钮触发的动作。
public enum ToolbarAction: String, Hashable, Sendable {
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

/// 工具栏模型：顺序、显隐与文字来自 `KeyboardSettings.toolbar`；默认 8 键，高频在左（中/En、粘贴、剪贴板、常用、符、表情、鹤/虎、收起）。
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

    public let entries: [ToolbarEntry]

    /// `中/En` 按钮的当前状态文字。
    public var modeTitle: String {
        isAsciiMode ? "En" : "中"
    }

    /// 当前显示的按钮（已去掉隐藏项）。
    public var items: [ToolbarItem] {
        entries.filter { !$0.isHidden }.map(item(for:))
    }

    public func item(for entry: ToolbarEntry) -> ToolbarItem {
        let identifier: String
        var title: String
        var name: String?
        var systemImage: String?
        switch entry.action {
        case .toggleMode: (identifier, title) = (Self.modeIdentifier, modeTitle)
        case .paste: (identifier, title, name) = (Self.pasteIdentifier, "粘", "粘贴")
        case .clipboard: (identifier, title, name) = (Self.clipboardIdentifier, "剪", "剪贴板")
        case .phrases: (identifier, title) = (Self.phrasesIdentifier, "常用")
        case .symbols: (identifier, title) = (Self.symbolsIdentifier, "符")
        case .emoji: (identifier, title, systemImage) = (Self.emojiIdentifier, "表情", "face.smiling")
        case .switchSchema: (identifier, title) = (Self.schemaIdentifier, schemaShortName)
        case .dismiss: (identifier, title, systemImage) = (Self.dismissIdentifier, "收起", "keyboard.chevron.compact.down")
        }
        if let custom = entry.title {
            name = name ?? title
            title = custom
            systemImage = nil
        }
        return ToolbarItem(identifier: identifier,
                           title: title,
                           action: entry.action,
                           systemImage: systemImage,
                           accessibilityLabel: name)
    }

    /// 靠右排列的按钮数：默认 8 键为左 5 右 3，按钮变少时两侧保持均衡。
    public var trailingCount: Int { min(3, items.count / 2) }

    public init(isAsciiMode: Bool,
                schemaShortName: String,
                entries: [ToolbarEntry] = KeyboardSettings.defaultToolbar) {
        self.entries = entries
        self.isAsciiMode = isAsciiMode
        self.schemaShortName = schemaShortName
    }
}
