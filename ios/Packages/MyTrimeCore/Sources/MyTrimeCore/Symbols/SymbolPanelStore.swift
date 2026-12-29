// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 符号/表情面板分类：符号与表情各自独立入口与 Tab。
public enum SymbolPanelCategory: String, Sendable {
    case symbols
    case emoji
}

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

    public static let emojiHistoryPanelId = "emoji_history"

    private static let symbolPriorityOrder = [
        "history", "cn", "ascii", "math", "symbol", "list", "unit", "symbollist",
    ]
    private static let emojiPanelOrder = ["emoji", "emoji_full", "yanwenzi"]
    private static let emojiPanelIds = Set(emojiPanelOrder)
    private static let emojiDisplayNames: [String: String] = [
        "emoji": "表情",
        "emoji_full": "全部",
    ]

    /// 按分类返回面板列表：JSON 中每个面板恰好出现在一个分类中。
    ///
    /// - `.symbols`：优先顺序为 `history, cn, ascii, math, symbol, list, unit, symbollist`，
    ///   其余非表情面板保持 JSON 原顺序。
    /// - `.emoji`：顺序为 `emoji, emoji_full, yanwenzi`（显示名映射为「表情」「全部」「颜文字」），
    ///   末尾附运行时 `HISTORY` 面板（id `emoji_history`，名称「最近」）。
    public func panels(in category: SymbolPanelCategory) -> [SymbolPanel] {
        switch category {
        case .symbols:
            var result: [SymbolPanel] = []
            var seen: Set<String> = []
            for id in Self.symbolPriorityOrder {
                if let panel = panels.first(where: { $0.id == id }) {
                    result.append(panel)
                    seen.insert(id)
                }
            }
            for panel in panels where !Self.emojiPanelIds.contains(panel.id) && !seen.contains(panel.id) {
                result.append(panel)
                seen.insert(panel.id)
            }
            return result

        case .emoji:
            var result: [SymbolPanel] = []
            for id in Self.emojiPanelOrder {
                if let panel = panels.first(where: { $0.id == id }) {
                    let displayName = Self.emojiDisplayNames[panel.id] ?? panel.name
                    result.append(SymbolPanel(id: panel.id,
                                              name: displayName,
                                              type: panel.type,
                                              items: panel.items))
                }
            }
            if !result.isEmpty && !result.contains(where: { $0.id == Self.emojiHistoryPanelId }) {
                result.append(SymbolPanel(id: Self.emojiHistoryPanelId,
                                          name: "最近",
                                          type: .history,
                                          items: []))
            }
            return result
        }
    }

    /// 表情分类各静态面板（`emoji` / `emoji_full` / `yanwenzi`）的全部条目文本集合，
    /// 供旧符号历史迁移到表情历史时判定归属。
    public func emojiItemTexts() -> Set<String> {
        var result: Set<String> = []
        for panel in panels where Self.emojiPanelIds.contains(panel.id) {
            for item in panel.items {
                result.insert(item.text)
            }
        }
        return result
    }
}
