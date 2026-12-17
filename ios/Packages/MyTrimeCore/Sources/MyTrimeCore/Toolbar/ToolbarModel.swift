// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 工具栏按钮触发的动作。
public enum ToolbarAction: String, Equatable, Sendable {
    case toggleMode
    case calculator
    case symbols
    case clipboard
    case dismiss
    case settings
}

/// 工具栏上的一个按钮。
public struct ToolbarItem: Equatable, Sendable {
    public let identifier: String
    public let title: String
    public let action: ToolbarAction

    public init(identifier: String, title: String, action: ToolbarAction) {
        self.identifier = identifier
        self.title = title
        self.action = action
    }
}

/// 工具栏模型：按钮顺序固定，`中/En` 显示的是当前 rime `ascii_mode`。
public struct ToolbarModel: Equatable, Sendable {

    public static let modeIdentifier = "toolbar.mode"
    public static let calculatorIdentifier = "toolbar.calculator"
    public static let symbolsIdentifier = "toolbar.symbols"
    public static let clipboardIdentifier = "toolbar.clipboard"
    public static let dismissIdentifier = "toolbar.dismiss"
    public static let settingsIdentifier = "toolbar.settings"

    public let isAsciiMode: Bool

    /// `中/En` 按钮的当前状态文字。
    public var modeTitle: String {
        isAsciiMode ? "En" : "中"
    }

    public var items: [ToolbarItem] {
        [
            ToolbarItem(identifier: Self.modeIdentifier, title: modeTitle, action: .toggleMode),
            ToolbarItem(identifier: Self.calculatorIdentifier, title: "计", action: .calculator),
            ToolbarItem(identifier: Self.symbolsIdentifier, title: "符", action: .symbols),
            ToolbarItem(identifier: Self.clipboardIdentifier, title: "剪贴板", action: .clipboard),
            ToolbarItem(identifier: Self.dismissIdentifier, title: "收起键盘", action: .dismiss),
            ToolbarItem(identifier: Self.settingsIdentifier, title: "设置", action: .settings),
        ]
    }

    public init(isAsciiMode: Bool) {
        self.isAsciiMode = isAsciiMode
    }
}
