// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 符号面板类型（与 `gen-symbol-panels.py` 输出的 `type` 一致）。
public enum SymbolPanelType: String, Codable, Equatable, Sendable {
    case single = "SINGLE"
    case history = "HISTORY"
    case symbol = "SYMBOL"
    case variableLength = "VAR_LENGTH"
}

/// 符号面板中的一个条目。
///
/// - `label` 是按键显示文字；
/// - `text` 是点击后上屏的文字，或在 `SYMBOL` 面板中送给 rime 的 `/code`。
public struct SymbolItem: Codable, Equatable, Sendable {
    public let label: String
    public let text: String

    public init(label: String, text: String) {
        self.label = label
        self.text = text
    }
}

/// 一个符号面板（对应一个顶部 Tab）。
public struct SymbolPanel: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let type: SymbolPanelType
    public let items: [SymbolItem]

    public init(id: String, name: String, type: SymbolPanelType, items: [SymbolItem]) {
        self.id = id
        self.name = name
        self.type = type
        self.items = items
    }
}

private struct SymbolPanelFile: Codable {
    let schemaVersion: Int?
    let panels: [SymbolPanel]
}

/// 解析 `symbol_panels.json` 的只读存储。
public struct SymbolPanelStore: Equatable, Sendable {

    public let panels: [SymbolPanel]

    public init(panels: [SymbolPanel]) {
        self.panels = panels
    }

    public init(data: Data) throws {
        let file = try JSONDecoder().decode(SymbolPanelFile.self, from: data)
        self.panels = file.panels
    }

    public init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url)
        try self.init(data: data)
    }

    public var count: Int { panels.count }

    public func panel(at index: Int) -> SymbolPanel? {
        guard panels.indices.contains(index) else { return nil }
        return panels[index]
    }

    public func panel(withId id: String) -> SymbolPanel? {
        panels.first { $0.id == id }
    }
}
