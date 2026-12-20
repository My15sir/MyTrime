// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 工具栏按钮触发的动作。
///
/// P6 精简：去掉 calculator / clipboard / settings，新增 switchSchema
/// （在 `schema_list` 的方案间循环切换）。
public enum ToolbarAction: String, Equatable, Sendable {
    case toggleMode
    case switchSchema
    case symbols
    case dismiss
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

/// 工具栏模型：按钮顺序固定，`中/En` 显示的是当前 rime `ascii_mode`，
/// 方案键显示当前方案短名（小鹤双拼→“鹤”、虎码→“虎”）。
public struct ToolbarModel: Equatable, Sendable {

    public static let modeIdentifier = "toolbar.mode"
    public static let schemaIdentifier = "toolbar.schema"
    public static let symbolsIdentifier = "toolbar.symbols"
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
            ToolbarItem(identifier: Self.modeIdentifier, title: modeTitle, action: .toggleMode),
            ToolbarItem(identifier: Self.schemaIdentifier,
                        title: schemaShortName,
                        action: .switchSchema),
            ToolbarItem(identifier: Self.symbolsIdentifier, title: "符", action: .symbols),
            ToolbarItem(identifier: Self.dismissIdentifier, title: "收起", action: .dismiss),
        ]
    }

    public init(isAsciiMode: Bool, schemaShortName: String) {
        self.isAsciiMode = isAsciiMode
        self.schemaShortName = schemaShortName
    }
}
